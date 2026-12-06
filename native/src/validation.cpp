#include "miora/engine.hpp"

#include <algorithm>
#include <array>
#include <limits>
#include <vector>

namespace miora {
namespace {

constexpr double survival_interval_level = 0.80;
constexpr double baseline_interval_level = 0.682689492;
constexpr std::array<double, 3> pinball_quantiles{0.10, 0.50, 0.90};

struct ForecastSample {
    double actual_day{};
    double lower_day{};
    double median_day{};
    double upper_day{};
};

std::optional<ForecastSample> sample_from_prediction(
    const CyclePrediction& prediction, const Date& cycle_start, const Date& actual_start) {
    const double lower_day = static_cast<double>(cycle_start.days_until(prediction.earliest_start));
    const double median_day = static_cast<double>(cycle_start.days_until(prediction.expected_start));
    const double upper_day = static_cast<double>(cycle_start.days_until(prediction.latest_start));
    const double actual_day = static_cast<double>(cycle_start.days_until(actual_start));

    if (lower_day > median_day || median_day > upper_day) return std::nullopt;
    return ForecastSample{actual_day, lower_day, median_day, upper_day};
}

std::optional<ForecastMetrics> summarize(
    const std::vector<ForecastSample>& samples, double nominal_level) {
    if (samples.empty() || !(nominal_level > 0.0 && nominal_level < 1.0)) {
        return std::nullopt;
    }

    const double alpha = 1.0 - nominal_level;
    const double count = static_cast<double>(samples.size());
    std::size_t covered = 0;
    double total_width = 0.0;
    double total_median_error = 0.0;
    double total_interval_score = 0.0;

    for (const auto& sample : samples) {
        const double width = sample.upper_day - sample.lower_day;
        if (sample.actual_day >= sample.lower_day && sample.actual_day <= sample.upper_day) {
            ++covered;
        }

        double interval_score = width;
        if (sample.actual_day < sample.lower_day) {
            interval_score += (2.0 / alpha) * (sample.lower_day - sample.actual_day);
        } else if (sample.actual_day > sample.upper_day) {
            interval_score += (2.0 / alpha) * (sample.actual_day - sample.upper_day);
        }

        total_width += width;
        total_median_error += std::abs(sample.actual_day - sample.median_day);
        total_interval_score += interval_score;
    }

    return ForecastMetrics{
        samples.size(),
        static_cast<double>(covered) / count,
        nominal_level,
        total_width / count,
        total_median_error / count,
        total_interval_score / count
    };
}

std::optional<double> mean_pinball_loss(const std::vector<ForecastSample>& samples) {
    if (samples.empty()) return std::nullopt;

    double total = 0.0;
    for (const auto& sample : samples) {
        const std::array<double, 3> forecasts{
            sample.lower_day, sample.median_day, sample.upper_day
        };
        for (std::size_t index = 0; index < pinball_quantiles.size(); ++index) {
            const double error = sample.actual_day - forecasts[index];
            const double quantile = pinball_quantiles[index];
            total += error >= 0.0 ? quantile * error : (quantile - 1.0) * error;
        }
    }
    return total / (static_cast<double>(samples.size()) *
                    static_cast<double>(pinball_quantiles.size()));
}

std::vector<Date> ordered_unique(const std::vector<Date>& starts) {
    auto ordered = starts;
    std::sort(ordered.begin(), ordered.end());
    ordered.erase(std::unique(ordered.begin(), ordered.end()), ordered.end());
    return ordered;
}

} // namespace

std::optional<RollingOriginEvaluation> evaluate_rolling_origin(
    const std::vector<Date>& starts) {
    return evaluate_rolling_origin_with(starts, 2U, 14U);
}

std::optional<RollingOriginEvaluation> evaluate_rolling_origin_with(
    const std::vector<Date>& starts,
    std::size_t minimum_history_intervals,
    std::uint32_t censor_age_days) {
    if (minimum_history_intervals < 2U || censor_age_days == 0U ||
        minimum_history_intervals > std::numeric_limits<std::size_t>::max() - 2U) {
        return std::nullopt;
    }

    const auto ordered = ordered_unique(starts);
    const auto minimum_start_count = minimum_history_intervals + 2U;
    if (ordered.size() < minimum_start_count) return std::nullopt;

    std::vector<ForecastSample> survival_samples;
    std::vector<ForecastSample> baseline_samples;

    for (std::size_t current_index = minimum_history_intervals;
         current_index + 1U < ordered.size(); ++current_index) {
        const Date cycle_start = ordered[current_index];
        const Date actual_start = ordered[current_index + 1U];

        Date forecast_date = cycle_start;
        try {
            forecast_date = cycle_start.add_days(static_cast<std::int64_t>(censor_age_days));
        } catch (...) {
            return std::nullopt;
        }

        if (actual_start <= forecast_date) continue;

        const std::vector<Date> history(
            ordered.begin(), ordered.begin() + static_cast<std::ptrdiff_t>(current_index + 1U));

        const auto survival_prediction = estimate_next_period_at(history, forecast_date);
        if (survival_prediction) {
            const auto sample = sample_from_prediction(*survival_prediction, cycle_start, actual_start);
            if (sample) survival_samples.push_back(*sample);
        }

        const auto baseline_prediction = estimate_next_period_baseline(history);
        if (baseline_prediction) {
            const auto sample = sample_from_prediction(*baseline_prediction, cycle_start, actual_start);
            if (sample) baseline_samples.push_back(*sample);
        }
    }

    const auto survival = summarize(survival_samples, survival_interval_level);
    const auto baseline = summarize(baseline_samples, baseline_interval_level);
    const auto pinball = mean_pinball_loss(survival_samples);
    if (!survival || !baseline || !pinball) return std::nullopt;

    return RollingOriginEvaluation{
        censor_age_days, *survival, *baseline, *pinball
    };
}

} // namespace miora
