#pragma once

#include "miora/date.hpp"
#include "miora/domain.hpp"

#include <cstddef>
#include <cstdint>
#include <optional>
#include <utility>
#include <vector>

namespace miora {

inline constexpr std::uint32_t min_cycle_length = 15;
inline constexpr std::uint32_t max_cycle_length = 60;

[[nodiscard]] std::optional<double> mean(const std::vector<double>& values);
[[nodiscard]] std::optional<double> median(const std::vector<double>& values);
[[nodiscard]] std::optional<double> median_absolute_deviation(const std::vector<double>& values);

class CycleLengthPosterior final {
public:
    CycleLengthPosterior(std::uint32_t min_days = min_cycle_length,
                         std::uint32_t max_days = max_cycle_length,
                         double prior_per_day = 0.02);
    [[nodiscard]] bool observe(std::uint32_t cycle_length_days);
    [[nodiscard]] std::optional<double> probability(std::uint32_t cycle_length_days) const;
    [[nodiscard]] std::vector<std::pair<std::uint32_t, double>> distribution() const;
    [[nodiscard]] double expected_length() const;
    [[nodiscard]] std::uint32_t most_likely_length() const;
    [[nodiscard]] std::uint32_t observations() const;

private:
    std::uint32_t min_days_;
    std::uint32_t max_days_;
    std::vector<std::uint32_t> counts_;
    double prior_per_day_;
};

enum class CycleObservationKind { Completed, RightCensored, PotentiallyMissedPeriodLog, OutsideSupportedRange };

struct CycleObservation {
    std::uint32_t elapsed_days{};
    CycleObservationKind kind{CycleObservationKind::OutsideSupportedRange};
    [[nodiscard]] static CycleObservation completed_interval(std::uint32_t days);
    [[nodiscard]] static CycleObservation right_censored(std::uint32_t elapsed_days);
};

struct ChangepointResult {
    std::vector<double> regime_weights;
    std::vector<std::pair<std::size_t, double>> run_length_probabilities;
    double current_changepoint_probability{};
};
[[nodiscard]] ChangepointResult detect_cycle_regimes(const std::vector<double>& values);

struct PopulationPrior {
    double mean_cycle_days{28.0};
    double between_person_sd{5.0};
    double within_person_sd{4.0};
    double prior_strength{2.0};
};

struct HierarchicalPosterior {
    double mean_cycle_days{};
    double posterior_sd{};
    double predictive_sd{};
    double effective_observations{};
    double population_mean_days{};
    double prior_strength{};
    [[nodiscard]] double predictive_cdf(double value) const;
};
[[nodiscard]] HierarchicalPosterior infer_cycle_length(
    const std::vector<double>& lengths,
    const std::vector<double>& regime_weights,
    PopulationPrior prior = {});
[[nodiscard]] std::optional<double> hierarchical_binary_probability(
    std::size_t matching_successes, std::size_t matching_trials,
    std::size_t other_successes, std::size_t other_trials, double prior_strength);

struct SurvivalForecast {
    std::uint32_t p10_days{};
    std::uint32_t median_days{};
    std::uint32_t p90_days{};
    double weibull_weight{};
    double gamma_weight{};
    double hierarchical_weight{};
};
[[nodiscard]] std::optional<SurvivalForecast> predict_next_cycle(
    const std::vector<double>& completed_lengths,
    const std::vector<double>& regime_weights,
    std::optional<double> censored_age,
    const HierarchicalPosterior& hierarchical);

[[nodiscard]] std::optional<CyclePrediction> estimate_next_period(const std::vector<Date>& starts);
[[nodiscard]] std::optional<CyclePrediction> estimate_next_period_at(
    const std::vector<Date>& starts, const Date& today);
[[nodiscard]] std::optional<CyclePrediction> estimate_next_period_baseline(
    const std::vector<Date>& starts);

enum class CyclePhase { Menstrual, Follicular, OvulationWindow, Luteal, Uncertain, Learning };

[[nodiscard]] const char* cycle_phase_key(CyclePhase phase) noexcept;
[[nodiscard]] const char* cycle_phase_label(CyclePhase phase) noexcept;
[[nodiscard]] const char* cycle_phase_description(CyclePhase phase) noexcept;

struct PhaseProbabilities {
    double menstrual{};
    double follicular{};
    double ovulation_window{};
    double luteal{};
    double uncertain{};
};

struct CyclePhaseEstimate {
    CyclePhase phase{CyclePhase::Learning};
    std::uint32_t cycle_day{};
    std::uint32_t estimated_cycle_length{};
    std::size_t completed_intervals_used{};
    std::size_t completed_bleeding_durations_used{};
    double confidence{};
    PhaseProbabilities probabilities;
    bool is_personalized{};
    bool cycle_history_available{};
    bool bleeding_history_available{};
};

class BleedingDurationPosterior final {
public:
    BleedingDurationPosterior();
    [[nodiscard]] bool observe(std::uint32_t duration_days);
    [[nodiscard]] std::optional<double> probability(std::uint32_t duration_days) const;
    [[nodiscard]] std::vector<std::pair<std::uint32_t, double>> distribution() const;
    [[nodiscard]] double expected_duration() const;
    [[nodiscard]] std::uint32_t median_duration() const;
    [[nodiscard]] std::size_t observations() const;

private:
    std::vector<std::uint32_t> counts_;
    std::vector<double> prior_weights_;
};

[[nodiscard]] BleedingDurationPosterior estimate_bleeding_duration(
    const std::vector<std::uint32_t>& completed_durations);
[[nodiscard]] std::optional<CyclePhaseEstimate> estimate_cycle_phase(
    const std::vector<Date>& period_starts,
    const std::vector<std::uint32_t>& completed_bleeding_durations,
    const Date& date,
    std::optional<std::uint32_t> confirmed_current_bleeding_days = std::nullopt,
    std::optional<std::uint32_t> observed_bleeding_through_day = std::nullopt);

struct ForecastMetrics {
    std::size_t predictions{};
    double interval_coverage{};
    double nominal_interval_level{};
    double mean_interval_width_days{};
    double mean_absolute_median_error_days{};
    double mean_interval_score{};
};

struct RollingOriginEvaluation {
    std::uint32_t censor_age_days{};
    ForecastMetrics survival;
    ForecastMetrics median_mad_baseline;
    double survival_mean_pinball_loss{};
};

[[nodiscard]] std::optional<RollingOriginEvaluation> evaluate_rolling_origin(
    const std::vector<Date>& starts);
[[nodiscard]] std::optional<RollingOriginEvaluation> evaluate_rolling_origin_with(
    const std::vector<Date>& starts,
    std::size_t minimum_history_intervals,
    std::uint32_t censor_age_days);

struct SymptomObservation {
    std::uint32_t cycle_day{};
    bool occurred{};
};
[[nodiscard]] std::optional<double> probability_on_cycle_day(
    const std::vector<SymptomObservation>& observations,
    std::uint32_t target_cycle_day);

} // namespace miora
