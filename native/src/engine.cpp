#include "miora/engine.hpp"

#include <algorithm>
#include <array>
#include <bit>
#include <cmath>
#include <limits>
#include <numeric>
#include <stdexcept>

namespace miora {
namespace {

constexpr double pi = 3.141592653589793238462643383279502884;
constexpr double min_positive = std::numeric_limits<double>::min();

double normal_log_pdf(double value, double center, double sd) {
    const double variance = sd * sd;
    const double difference = value - center;
    return -0.5 * (std::log(2.0 * pi * variance) + difference * difference / variance);
}

std::uint64_t total_order_key(double value) noexcept {
    const auto bits = std::bit_cast<std::uint64_t>(value);
    constexpr std::uint64_t sign_bit = std::uint64_t{1} << 63U;
    return (bits & sign_bit) != 0U ? ~bits : (bits ^ sign_bit);
}

double rust_compatible_erf(double value) {
    // Keep the same approximation as src/engine/math.rs so the C++ port
    // retains the reference engine's floating-point behavior.
    const double sign = value < 0.0 ? -1.0 : 1.0;
    const double x = std::abs(value);
    const double t = 1.0 / (1.0 + 0.3275911 * x);
    const double polynomial =
        (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t
            - 0.284496736) * t + 0.254829592) * t;
    return sign * (1.0 - polynomial * std::exp(-x * x));
}

double normal_cdf(double value, double center, double sd) {
    if (sd <= 0.0) return value < center ? 0.0 : 1.0;
    const double z = (value - center) / (sd * std::sqrt(2.0));
    return 0.5 * (1.0 + rust_compatible_erf(z));
}

double log_gamma(double value) {
    constexpr std::array<double, 8> coefficients{
        676.5203681218851, -1259.1392167224028, 771.3234287776531,
        -176.6150291621406, 12.507343278686905, -0.13857109526572012,
        9.984369578019572e-6, 1.5056327351493116e-7
    };
    if (value <= 0.0 || !std::isfinite(value)) return std::numeric_limits<double>::quiet_NaN();
    if (value < 0.5) return std::log(pi) - std::log(std::sin(pi * value)) - log_gamma(1.0 - value);
    const double z = value - 1.0;
    double sum = 0.9999999999998099;
    for (std::size_t index = 0; index < coefficients.size(); ++index) {
        sum += coefficients[index] / (z + static_cast<double>(index) + 1.0);
    }
    const double t = z + 7.5;
    return 0.5 * std::log(2.0 * pi) + (z + 0.5) * std::log(t) - t + std::log(sum);
}

double regularized_gamma_q(double shape, double value) {
    constexpr std::size_t max_iterations = 256;
    constexpr double epsilon = 1e-12;
    constexpr double tiny = 1e-300;
    if (shape <= 0.0 || value < 0.0 || std::isnan(shape) || std::isnan(value)) {
        return std::numeric_limits<double>::quiet_NaN();
    }
    if (value == 0.0) return 1.0;
    if (std::isinf(value)) return 0.0;

    const double log_factor = -value + shape * std::log(value) - log_gamma(shape);
    if (value < shape + 1.0) {
        double denominator = shape;
        double term = 1.0 / shape;
        double sum = term;
        for (std::size_t iteration = 0; iteration < max_iterations; ++iteration) {
            denominator += 1.0;
            term *= value / denominator;
            sum += term;
            if (std::abs(term) <= std::abs(sum) * epsilon) break;
        }
        const double lower = sum * std::exp(log_factor);
        return std::clamp(1.0 - lower, 0.0, 1.0);
    }

    double b = value + 1.0 - shape;
    double c = 1.0 / tiny;
    double d = 1.0 / std::max(b, tiny);
    double fraction = d;
    for (std::size_t iteration = 1; iteration <= max_iterations; ++iteration) {
        const double index = static_cast<double>(iteration);
        const double coefficient = -index * (index - shape);
        b += 2.0;
        d = coefficient * d + b;
        if (std::abs(d) < tiny) d = tiny;
        c = b + coefficient / c;
        if (std::abs(c) < tiny) c = tiny;
        d = 1.0 / d;
        const double delta = d * c;
        fraction *= delta;
        if (std::abs(delta - 1.0) <= epsilon) break;
    }
    return std::clamp(std::exp(log_factor) * fraction, 0.0, 1.0);
}

struct RunState {
    std::size_t run_length{};
    double probability{};
    double count{};
    double sum{};
};

struct Weibull {
    double shape{};
    double scale{};
    [[nodiscard]] double cdf(double value) const {
        if (value <= 0.0) return 0.0;
        return 1.0 - std::exp(-std::pow(value / scale, shape));
    }
    [[nodiscard]] double log_pdf(double value) const {
        if (value <= 0.0 || shape <= 0.0 || scale <= 0.0) {
            return -std::numeric_limits<double>::infinity();
        }
        return std::log(shape) - std::log(scale) +
               (shape - 1.0) * (std::log(value) - std::log(scale)) -
               std::pow(value / scale, shape);
    }
    [[nodiscard]] double log_survival(double value) const {
        return value <= 0.0 ? 0.0 : -std::pow(value / scale, shape);
    }
};

struct Gamma {
    double shape{};
    double scale{};
    [[nodiscard]] double cdf(double value) const {
        if (value <= 0.0) return 0.0;
        return std::clamp(1.0 - regularized_gamma_q(shape, value / scale), 0.0, 1.0);
    }
    [[nodiscard]] double log_pdf(double value) const {
        if (value <= 0.0 || shape <= 0.0 || scale <= 0.0) {
            return -std::numeric_limits<double>::infinity();
        }
        return (shape - 1.0) * std::log(value) - value / scale -
               log_gamma(shape) - shape * std::log(scale);
    }
    [[nodiscard]] double log_survival(double value) const {
        if (value <= 0.0) return 0.0;
        return std::log(std::max(regularized_gamma_q(shape, value / scale), min_positive));
    }
};

template <typename Model>
std::optional<std::pair<Model, double>> fit_model(
    const std::vector<std::pair<double, double>>& events,
    std::optional<double> censor,
    bool gamma_model) {
    constexpr std::size_t grid_size = 48;
    std::optional<std::pair<Model, double>> best;
    for (std::size_t shape_index = 0; shape_index < grid_size; ++shape_index) {
        const double fraction = static_cast<double>(shape_index) / static_cast<double>(grid_size - 1);
        const double shape = 0.3 * std::pow(20.0 / 0.3, fraction);
        for (std::size_t scale_index = 0; scale_index < grid_size; ++scale_index) {
            const double scale_fraction = static_cast<double>(scale_index) / static_cast<double>(grid_size - 1);
            const double scale = gamma_model
                ? 0.2 * std::pow(120.0 / 0.2, scale_fraction)
                : 5.0 + 95.0 * scale_fraction;
            const Model model{shape, scale};
            double likelihood = 0.0;
            for (const auto& [length, weight] : events) {
                likelihood += weight * model.log_pdf(length);
            }
            if (censor.has_value()) likelihood += model.log_survival(*censor);
            if (std::isfinite(likelihood) && (!best.has_value() || likelihood > best->second)) {
                best = std::pair<Model, double>{model, likelihood};
            }
        }
    }
    return best;
}

template <typename Cdf>
std::optional<std::uint32_t> quantile_day(Cdf&& cdf, double censor_day, double probability) {
    if (!std::isfinite(censor_day) || !std::isfinite(probability) ||
        censor_day >= 240.0 || probability < 0.0 || probability > 1.0) {
        return std::nullopt;
    }
    const double first_day_value = std::floor(std::max(censor_day, 0.0)) + 1.0;
    if (first_day_value > 240.0) return std::nullopt;
    const auto first_day = static_cast<std::uint32_t>(first_day_value);
    for (std::uint32_t day = first_day; day <= 240U; ++day) {
        if (cdf(static_cast<double>(day)) >= probability) return day;
    }
    return std::nullopt;
}

PredictionConfidence confidence_for_count(std::size_t count) {
    if (count <= 2) return PredictionConfidence::Early;
    if (count <= 5) return PredictionConfidence::Developing;
    return PredictionConfidence::Established;
}

std::vector<Date> ordered_unique_dates(const std::vector<Date>& input) {
    auto dates = input;
    std::sort(dates.begin(), dates.end());
    dates.erase(std::unique(dates.begin(), dates.end()), dates.end());
    return dates;
}

std::optional<CyclePrediction> estimate_with_censoring(
    const std::vector<Date>& starts, std::optional<double> censored_age) {
    const auto ordered = ordered_unique_dates(starts);
    if (ordered.empty()) return std::nullopt;
    const Date latest_start = ordered.back();

    std::vector<double> lengths;
    for (std::size_t index = 1; index < ordered.size(); ++index) {
        const auto days = cycle_length_days(ordered[index - 1], ordered[index]);
        if (!days.has_value()) continue;
        const auto observation = CycleObservation::completed_interval(*days);
        if (observation.kind == CycleObservationKind::Completed) {
            lengths.push_back(static_cast<double>(*days));
        }
    }
    if (lengths.size() < 2) return std::nullopt;

    std::optional<double> censor_for_model;
    if (censored_age.has_value() && *censored_age > 0.0) {
        censor_for_model = *censored_age;
    }

    const auto changepoints = detect_cycle_regimes(lengths);
    const auto hierarchical = infer_cycle_length(lengths, changepoints.regime_weights);
    const auto forecast = predict_next_cycle(lengths, changepoints.regime_weights, censor_for_model, hierarchical);
    if (!forecast.has_value()) return std::nullopt;

    return CyclePrediction{
        latest_start.add_days(static_cast<std::int64_t>(forecast->median_days)),
        latest_start.add_days(static_cast<std::int64_t>(forecast->p10_days)),
        latest_start.add_days(static_cast<std::int64_t>(forecast->p90_days)),
        lengths.size(),
        confidence_for_count(lengths.size())
    };
}

void normalize_probabilities(PhaseProbabilities& probabilities) {
    const double total = probabilities.menstrual + probabilities.follicular +
        probabilities.ovulation_window + probabilities.luteal + probabilities.uncertain;
    if (total <= std::numeric_limits<double>::epsilon()) return;
    probabilities.menstrual /= total;
    probabilities.follicular /= total;
    probabilities.ovulation_window /= total;
    probabilities.luteal /= total;
    probabilities.uncertain /= total;
}

CyclePhaseEstimate fixed_menstrual_estimate(
    std::uint32_t cycle_day_value, std::uint32_t estimated_cycle_length,
    bool cycle_history_available, bool bleeding_history_available,
    std::size_t intervals_used, std::size_t bleeding_durations_used) {
    return CyclePhaseEstimate{
        CyclePhase::Menstrual, cycle_day_value, estimated_cycle_length,
        intervals_used, bleeding_durations_used, 1.0,
        PhaseProbabilities{1.0, 0.0, 0.0, 0.0, 0.0},
        cycle_history_available || bleeding_history_available,
        cycle_history_available, bleeding_history_available
    };
}

} // namespace

std::optional<double> mean(const std::vector<double>& values) {
    if (values.empty()) return std::nullopt;
    return std::accumulate(values.begin(), values.end(), 0.0) / static_cast<double>(values.size());
}

std::optional<double> median(const std::vector<double>& values) {
    if (values.empty()) return std::nullopt;
    auto sorted = values;
    std::sort(sorted.begin(), sorted.end(), [](double left, double right) {
        return total_order_key(left) < total_order_key(right);
    });
    const auto middle = sorted.size() / 2U;
    if (sorted.size() % 2U == 0U) return (sorted[middle - 1U] + sorted[middle]) / 2.0;
    return sorted[middle];
}

std::optional<double> median_absolute_deviation(const std::vector<double>& values) {
    const auto center = median(values);
    if (!center.has_value()) return std::nullopt;
    std::vector<double> deviations;
    deviations.reserve(values.size());
    for (const double value : values) deviations.push_back(std::abs(value - *center));
    return median(deviations);
}

CycleLengthPosterior::CycleLengthPosterior(std::uint32_t min_days, std::uint32_t max_days, double prior_per_day)
    : min_days_(min_days), max_days_(max_days), counts_(), prior_per_day_(prior_per_day) {
    if (min_days > max_days) throw std::invalid_argument("minimum must not exceed maximum");
    if (!std::isfinite(prior_per_day) || prior_per_day <= 0.0) {
        throw std::invalid_argument("prior weight must be finite and positive");
    }
    const auto count = static_cast<std::uint64_t>(max_days) -
        static_cast<std::uint64_t>(min_days) + 1U;
    if (count > counts_.max_size()) {
        throw std::length_error("cycle-length posterior range is too large");
    }
    counts_.resize(static_cast<std::size_t>(count), 0U);
}

bool CycleLengthPosterior::observe(std::uint32_t days) {
    if (days < min_days_ || days > max_days_) return false;
    ++counts_[static_cast<std::size_t>(days - min_days_)];
    return true;
}

std::optional<double> CycleLengthPosterior::probability(std::uint32_t days) const {
    if (days < min_days_ || days > max_days_) return std::nullopt;
    const auto total_observations = observations();
    const double denominator = static_cast<double>(total_observations) +
        prior_per_day_ * static_cast<double>(counts_.size());
    const double observed = static_cast<double>(counts_[static_cast<std::size_t>(days - min_days_)]);
    return (observed + prior_per_day_) / denominator;
}

std::vector<std::pair<std::uint32_t, double>> CycleLengthPosterior::distribution() const {
    std::vector<std::pair<std::uint32_t, double>> result;
    result.reserve(counts_.size());
    for (std::uint64_t day = min_days_; day <= static_cast<std::uint64_t>(max_days_); ++day) {
        const auto cycle_day_value = static_cast<std::uint32_t>(day);
        result.emplace_back(cycle_day_value, *probability(cycle_day_value));
    }
    return result;
}

double CycleLengthPosterior::expected_length() const {
    double result = 0.0;
    for (const auto& [day, probability_value] : distribution()) {
        result += static_cast<double>(day) * probability_value;
    }
    return result;
}

std::uint32_t CycleLengthPosterior::most_likely_length() const {
    const auto values = distribution();
    return std::max_element(values.begin(), values.end(),
        [](const auto& left, const auto& right) { return left.second < right.second; })->first;
}

std::uint32_t CycleLengthPosterior::observations() const {
    return std::accumulate(counts_.begin(), counts_.end(), 0U);
}

CycleObservation CycleObservation::completed_interval(std::uint32_t days) {
    if (days >= min_cycle_length && days <= max_cycle_length) return {days, CycleObservationKind::Completed};
    if (days > max_cycle_length) return {days, CycleObservationKind::PotentiallyMissedPeriodLog};
    return {days, CycleObservationKind::OutsideSupportedRange};
}

CycleObservation CycleObservation::right_censored(std::uint32_t days) {
    return {days, CycleObservationKind::RightCensored};
}

ChangepointResult detect_cycle_regimes(const std::vector<double>& values) {
    constexpr double hazard = 0.08;
    constexpr double prior_mean_days = 28.0;
    constexpr double prior_variance = 25.0;
    constexpr double observation_variance = 16.0;

    if (values.empty()) return {};
    for (const double value : values) {
        if (!std::isfinite(value)) {
            throw std::invalid_argument("Changepoint observations must be finite.");
        }
    }
    std::vector<RunState> states{{1U, 1.0, 1.0, values.front()}};
    for (std::size_t value_index = 1; value_index < values.size(); ++value_index) {
        const double value = values[value_index];
        const double prior_sd = std::sqrt(prior_variance + observation_variance);
        const double prior_log_probability = normal_log_pdf(value, prior_mean_days, prior_sd);
        double changepoint_mass = 0.0;
        std::vector<RunState> next_states;
        next_states.reserve(states.size() + 1U);
        for (const auto& state : states) {
            const double posterior_precision = 1.0 / prior_variance + state.count / observation_variance;
            const double posterior_variance = 1.0 / posterior_precision;
            const double posterior_mean = (prior_mean_days / prior_variance + state.sum / observation_variance) /
                posterior_precision;
            const double predictive_variance = observation_variance + posterior_variance;
            const double predictive_probability = std::exp(normal_log_pdf(
                value, posterior_mean, std::sqrt(predictive_variance)));
            changepoint_mass += state.probability * std::exp(prior_log_probability) * hazard;
            next_states.push_back({
                state.run_length + 1U,
                state.probability * predictive_probability * (1.0 - hazard),
                state.count + 1.0,
                state.sum + value
            });
        }
        next_states.push_back({1U, changepoint_mass, 1.0, value});
        const double total = std::accumulate(next_states.begin(), next_states.end(), 0.0,
            [](double sum, const RunState& state) { return sum + state.probability; });
        if (total <= std::numeric_limits<double>::min() || !std::isfinite(total)) {
            states = {{1U, 1.0, 1.0, value}};
            continue;
        }
        for (auto& state : next_states) state.probability /= total;
        std::erase_if(next_states, [](const RunState& state) { return state.probability <= 1e-14; });
        states = std::move(next_states);
    }

    ChangepointResult result;
    result.regime_weights.reserve(values.size());
    for (std::size_t lag = values.size(); lag > 0; --lag) {
        double probability_value = 0.0;
        for (const auto& state : states) {
            if (state.run_length >= lag) probability_value += state.probability;
        }
        result.regime_weights.push_back(std::clamp(probability_value, 0.0, 1.0));
    }
    const auto current = std::find_if(states.begin(), states.end(),
        [](const RunState& state) { return state.run_length == 1U; });
    result.current_changepoint_probability = current == states.end() ? 0.0 : current->probability;
    for (const auto& state : states) result.run_length_probabilities.emplace_back(state.run_length, state.probability);
    std::sort(result.run_length_probabilities.begin(), result.run_length_probabilities.end());
    return result;
}

double HierarchicalPosterior::predictive_cdf(double value) const {
    return normal_cdf(value, mean_cycle_days, predictive_sd);
}

HierarchicalPosterior infer_cycle_length(
    const std::vector<double>& lengths, const std::vector<double>& regime_weights, PopulationPrior prior) {
    if (!std::isfinite(prior.mean_cycle_days) ||
        prior.mean_cycle_days <= 0.0 ||
        !std::isfinite(prior.between_person_sd) ||
        !std::isfinite(prior.within_person_sd) ||
        !std::isfinite(prior.prior_strength) ||
        prior.between_person_sd <= 0.0 ||
        prior.within_person_sd <= 0.0 ||
        prior.prior_strength < 0.0) {
        throw std::invalid_argument("Population prior parameters must be finite and valid.");
    }
    const double between_variance = prior.between_person_sd * prior.between_person_sd;
    const double within_variance = prior.within_person_sd * prior.within_person_sd;
    const double prior_precision = 1.0 / between_variance;
    double precision = prior_precision;
    double weighted_sum = prior.mean_cycle_days * prior_precision;
    double effective = 0.0;
    for (std::size_t index = 0; index < lengths.size(); ++index) {
        const double raw_weight = index < regime_weights.size() ? regime_weights[index] : 1.0;
        if (!std::isfinite(raw_weight)) {
            throw std::invalid_argument("Cycle regime weights must be finite.");
        }
        const double weight = std::clamp(raw_weight, 0.0, 1.0);
        const double length = lengths[index];
        if (!std::isfinite(length)) continue;
        if (length <= 0.0) {
            throw std::invalid_argument("Completed cycle lengths must be positive.");
        }
        if (weight <= 0.0) continue;
        const double observation_precision = weight / within_variance;
        precision += observation_precision;
        weighted_sum += length * observation_precision;
        effective += weight;
    }
    const double posterior_variance = 1.0 / precision;
    return {
        weighted_sum / precision,
        std::sqrt(posterior_variance),
        std::sqrt(within_variance + posterior_variance),
        effective,
        prior.mean_cycle_days,
        prior.prior_strength
    };
}

std::optional<double> hierarchical_binary_probability(
    std::size_t matching_successes, std::size_t matching_trials,
    std::size_t other_successes, std::size_t other_trials, double prior_strength) {
    if (matching_trials == 0 || matching_successes > matching_trials || other_successes > other_trials ||
        !std::isfinite(prior_strength) || prior_strength < 0.0) {
        return std::nullopt;
    }
    const double other_rate = (static_cast<double>(other_successes) + 1.0) /
        (static_cast<double>(other_trials) + 2.0);
    const double strength = std::max(prior_strength, 0.0);
    const double alpha = 1.0 + other_rate * strength;
    const double beta = 1.0 + (1.0 - other_rate) * strength;
    return (static_cast<double>(matching_successes) + alpha) /
        (static_cast<double>(matching_trials) + alpha + beta);
}

std::optional<SurvivalForecast> predict_next_cycle(
    const std::vector<double>& completed_lengths,
    const std::vector<double>& regime_weights,
    std::optional<double> censored_age,
    const HierarchicalPosterior& hierarchical) {
    if (completed_lengths.size() < 2U) return std::nullopt;
    if (!std::isfinite(hierarchical.mean_cycle_days) ||
        !std::isfinite(hierarchical.predictive_sd) ||
        hierarchical.predictive_sd <= 0.0 ||
        !std::isfinite(hierarchical.prior_strength) ||
        hierarchical.prior_strength < 0.0) {
        throw std::invalid_argument("Hierarchical forecast parameters must be finite and valid.");
    }
    std::vector<std::pair<double, double>> events;
    for (std::size_t index = 0; index < completed_lengths.size(); ++index) {
        const double length = completed_lengths[index];
        const double raw_weight = index < regime_weights.size() ? regime_weights[index] : 1.0;
        if (!std::isfinite(raw_weight)) {
            throw std::invalid_argument("Cycle regime weights must be finite.");
        }
        const double weight = std::clamp(raw_weight, 0.02, 1.0);
        if (!std::isfinite(length)) continue;
        if (length <= 0.0) {
            throw std::invalid_argument("Completed cycle lengths must be positive.");
        }
        events.emplace_back(length, weight);
    }
    const double effective_events = std::accumulate(events.begin(), events.end(), 0.0,
        [](double sum, const auto& event) { return sum + event.second; });
    if (events.size() < 2U || effective_events <= 0.0) return std::nullopt;

    const auto censor = censored_age.has_value() && std::isfinite(*censored_age) && *censored_age > 0.0
        ? censored_age : std::nullopt;
    const auto weibull_fit = fit_model<Weibull>(events, censor, false);
    const auto gamma_fit = fit_model<Gamma>(events, censor, true);
    if (!weibull_fit.has_value() || !gamma_fit.has_value()) return std::nullopt;

    const double total_information = effective_events + (censor.has_value() ? 1.0 : 0.0);
    double weibull_weight = 0.5;
    double gamma_weight = 0.5;
    if (total_information >= 5.0) {
        const double maximum = std::max(weibull_fit->second, gamma_fit->second);
        const double weibull_mass = std::exp(weibull_fit->second - maximum);
        const double gamma_mass = std::exp(gamma_fit->second - maximum);
        const double denominator = std::max(weibull_mass + gamma_mass, min_positive);
        weibull_weight = weibull_mass / denominator;
        gamma_weight = gamma_mass / denominator;
    }
    const double hierarchical_weight = std::clamp(
        effective_events / (effective_events + std::max(hierarchical.prior_strength, 0.0)), 0.0, 1.0);
    const double censor_day = censor.value_or(0.0);
    const auto mixture_cdf = [&](double day) {
        const double personal = weibull_weight * weibull_fit->first.cdf(day) +
            gamma_weight * gamma_fit->first.cdf(day);
        return hierarchical_weight * personal + (1.0 - hierarchical_weight) * hierarchical.predictive_cdf(day);
    };
    const double cdf_at_censor = mixture_cdf(censor_day);
    const double survival_at_censor = std::max(1.0 - cdf_at_censor, 1e-12);
    const auto conditional_cdf = [&](double day) {
        if (day <= censor_day) return 0.0;
        return std::clamp((mixture_cdf(day) - cdf_at_censor) / survival_at_censor, 0.0, 1.0);
    };
    const auto p10 = quantile_day(conditional_cdf, censor_day, 0.10);
    const auto p50 = quantile_day(conditional_cdf, censor_day, 0.50);
    const auto p90 = quantile_day(conditional_cdf, censor_day, 0.90);
    if (!p10.has_value() || !p50.has_value() || !p90.has_value()) return std::nullopt;
    return SurvivalForecast{*p10, *p50, *p90, weibull_weight, gamma_weight, hierarchical_weight};
}

std::optional<CyclePrediction> estimate_next_period(const std::vector<Date>& starts) {
    return estimate_with_censoring(starts, std::nullopt);
}

std::optional<CyclePrediction> estimate_next_period_at(const std::vector<Date>& starts, const Date& today) {
    std::vector<Date> available;
    std::optional<Date> latest;
    for (const auto& date : starts) {
        if (date <= today) {
            available.push_back(date);
            if (!latest.has_value() || date > *latest) latest = date;
        }
    }
    if (!latest.has_value()) return std::nullopt;
    const auto elapsed = latest->days_until(today);
    return estimate_with_censoring(available, elapsed > 0 ? std::optional<double>{static_cast<double>(elapsed)} : std::nullopt);
}

std::optional<CyclePrediction> estimate_next_period_baseline(const std::vector<Date>& starts) {
    const auto ordered = ordered_unique_dates(starts);
    std::vector<double> lengths;
    for (std::size_t index = 1; index < ordered.size(); ++index) {
        const auto days = cycle_length_days(ordered[index - 1], ordered[index]);
        if (days.has_value() && *days >= min_cycle_length && *days <= max_cycle_length) {
            lengths.push_back(static_cast<double>(*days));
        }
    }
    if (lengths.size() < 2U) return std::nullopt;
    const auto center = median(lengths);
    const auto mad = median_absolute_deviation(lengths);
    if (!center.has_value() || !mad.has_value()) return std::nullopt;
    const auto radius = static_cast<std::uint64_t>(std::max(std::ceil(*mad * 1.4826), 1.0));
    const auto expected_days = static_cast<std::uint64_t>(std::max(std::round(*center), 1.0));
    const auto latest = ordered.back();
    return CyclePrediction{
        latest.add_days(static_cast<std::int64_t>(expected_days)),
        latest.add_days(static_cast<std::int64_t>(expected_days > radius ? expected_days - radius : 0U)),
        latest.add_days(static_cast<std::int64_t>(expected_days + radius)),
        lengths.size(),
        confidence_for_count(lengths.size())
    };
}

const char* cycle_phase_key(CyclePhase phase) noexcept {
    switch (phase) {
    case CyclePhase::Menstrual: return "menstrual";
    case CyclePhase::Follicular: return "follicular";
    case CyclePhase::OvulationWindow: return "ovulation_window";
    case CyclePhase::Luteal: return "luteal";
    case CyclePhase::Uncertain: return "uncertain";
    case CyclePhase::Learning: return "learning";
    }
    return "learning";
}

const char* cycle_phase_label(CyclePhase phase) noexcept {
    switch (phase) {
    case CyclePhase::Menstrual: return "Menstrual phase";
    case CyclePhase::Follicular: return "Follicular phase";
    case CyclePhase::OvulationWindow: return "Estimated ovulation window";
    case CyclePhase::Luteal: return "Luteal phase";
    case CyclePhase::Uncertain: return "Cycle timing uncertain";
    case CyclePhase::Learning: return "Still learning your cycle";
    }
    return "Still learning your cycle";
}

const char* cycle_phase_description(CyclePhase phase) noexcept {
    switch (phase) {
    case CyclePhase::Menstrual: return "Bleeding observations and recorded period dates place this day in the menstrual phase.";
    case CyclePhase::Follicular: return "The model estimates that this day is most likely in the follicular phase, before ovulation.";
    case CyclePhase::OvulationWindow: return "The model estimates that this day is most likely near ovulation. Calendar history cannot confirm ovulation itself.";
    case CyclePhase::Luteal: return "The model estimates that this day is most likely in the luteal phase, after ovulation.";
    case CyclePhase::Uncertain: return "The current cycle day is beyond the lengths represented by the model. More recent period observations are needed to estimate the phase.";
    case CyclePhase::Learning: return "The phase probabilities are still spread across multiple possibilities. More confirmed period dates and bleeding observations will improve the estimate.";
    }
    return "The phase probabilities are still spread across multiple possibilities.";
}

BleedingDurationPosterior::BleedingDurationPosterior()
    : counts_(14U, 0U),
      prior_weights_{0.05, 0.25, 0.75, 1.5, 2.0, 1.8, 1.2, 0.6, 0.3, 0.1, 0.05, 0.02, 0.01, 0.01} {}

bool BleedingDurationPosterior::observe(std::uint32_t days) {
    if (days < 1U || days > 14U) return false;
    ++counts_[static_cast<std::size_t>(days - 1U)];
    return true;
}

std::optional<double> BleedingDurationPosterior::probability(std::uint32_t days) const {
    if (days < 1U || days > 14U) return std::nullopt;
    const double observed = static_cast<double>(std::accumulate(counts_.begin(), counts_.end(), 0U));
    const double prior_total = std::accumulate(prior_weights_.begin(), prior_weights_.end(), 0.0);
    const auto index = static_cast<std::size_t>(days - 1U);
    return (static_cast<double>(counts_[index]) + prior_weights_[index]) / (observed + prior_total);
}

std::vector<std::pair<std::uint32_t, double>> BleedingDurationPosterior::distribution() const {
    std::vector<std::pair<std::uint32_t, double>> result;
    for (std::uint32_t day = 1; day <= 14U; ++day) result.emplace_back(day, *probability(day));
    return result;
}

double BleedingDurationPosterior::expected_duration() const {
    double result = 0.0;
    for (const auto& [days, probability_value] : distribution()) result += static_cast<double>(days) * probability_value;
    return result;
}

std::uint32_t BleedingDurationPosterior::median_duration() const {
    double cumulative = 0.0;
    for (const auto& [days, probability_value] : distribution()) {
        cumulative += probability_value;
        if (cumulative >= 0.5) return days;
    }
    return 14U;
}

std::size_t BleedingDurationPosterior::observations() const {
    return static_cast<std::size_t>(std::accumulate(counts_.begin(), counts_.end(), 0U));
}

BleedingDurationPosterior estimate_bleeding_duration(const std::vector<std::uint32_t>& durations) {
    BleedingDurationPosterior posterior;
    for (const auto duration : durations) static_cast<void>(posterior.observe(duration));
    return posterior;
}

std::optional<CyclePhaseEstimate> estimate_cycle_phase(
    const std::vector<Date>& period_starts,
    const std::vector<std::uint32_t>& completed_bleeding_durations,
    const Date& date,
    std::optional<std::uint32_t> confirmed_current_bleeding_days,
    std::optional<std::uint32_t> observed_bleeding_through_day) {
    constexpr std::uint32_t min_luteal = 12U;
    constexpr std::uint32_t max_luteal = 16U;

    const auto starts = ordered_unique_dates(period_starts);
    const auto current = std::upper_bound(starts.begin(), starts.end(), date);
    if (current == starts.begin()) return std::nullopt;
    const auto current_index = static_cast<std::size_t>(std::distance(starts.begin(), current) - 1);
    const Date current_start = starts[current_index];
    const auto current_day_delta = current_start.days_until(date);
    if (current_day_delta < 0) return std::nullopt;
    const auto cycle_day_value = static_cast<std::uint32_t>(current_day_delta + 1);

    std::vector<std::uint32_t> observed_lengths;
    for (std::size_t index = 1; index < starts.size(); ++index) {
        const auto days = cycle_length_days(starts[index - 1], starts[index]);
        if (days.has_value() && *days >= min_cycle_length && *days <= max_cycle_length) observed_lengths.push_back(*days);
    }
    const bool cycle_history_available = !observed_lengths.empty();
    const bool bleeding_history_available = confirmed_current_bleeding_days.has_value() || !completed_bleeding_durations.empty();

    CycleLengthPosterior cycle_posterior;
    for (const auto length : observed_lengths) static_cast<void>(cycle_posterior.observe(length));
    const auto expected_cycle_length = observed_lengths.empty()
        ? 0U : static_cast<std::uint32_t>(std::llround(cycle_posterior.expected_length()));

    if (observed_bleeding_through_day.has_value() && cycle_day_value <= *observed_bleeding_through_day) {
        return fixed_menstrual_estimate(cycle_day_value, expected_cycle_length,
            cycle_history_available, bleeding_history_available,
            observed_lengths.size(), completed_bleeding_durations.size());
    }

    const auto bleeding_posterior = estimate_bleeding_duration(completed_bleeding_durations);
    std::vector<std::pair<std::uint32_t, double>> bleeding_distribution;
    if (confirmed_current_bleeding_days.has_value()) {
        bleeding_distribution.emplace_back(std::max(*confirmed_current_bleeding_days, 1U), 1.0);
    } else {
        bleeding_distribution = bleeding_posterior.distribution();
    }
    const auto cycle_distribution = cycle_posterior.distribution();
    const double luteal_weight = 1.0 / static_cast<double>(max_luteal - min_luteal + 1U);

    PhaseProbabilities probabilities{};
    for (const auto& [cycle_length, cycle_weight] : cycle_distribution) {
        for (const auto& [bleeding_days, bleeding_weight] : bleeding_distribution) {
            for (std::uint32_t luteal_days = min_luteal; luteal_days <= max_luteal; ++luteal_days) {
                const double weight = cycle_weight * bleeding_weight * luteal_weight;
                const auto ovulation_day = std::max(cycle_length > luteal_days ? cycle_length - luteal_days : 0U, 1U);
                CyclePhase phase;
                if (cycle_day_value <= bleeding_days) phase = CyclePhase::Menstrual;
                else if (cycle_day_value > cycle_length) phase = CyclePhase::Uncertain;
                else if (cycle_day_value + 1U < ovulation_day) phase = CyclePhase::Follicular;
                else if (cycle_day_value <= ovulation_day + 1U) phase = CyclePhase::OvulationWindow;
                else phase = CyclePhase::Luteal;

                switch (phase) {
                case CyclePhase::Menstrual: probabilities.menstrual += weight; break;
                case CyclePhase::Follicular: probabilities.follicular += weight; break;
                case CyclePhase::OvulationWindow: probabilities.ovulation_window += weight; break;
                case CyclePhase::Luteal: probabilities.luteal += weight; break;
                case CyclePhase::Uncertain: probabilities.uncertain += weight; break;
                case CyclePhase::Learning: break;
                }
            }
        }
    }
    normalize_probabilities(probabilities);

    const std::array<std::pair<CyclePhase, double>, 5> candidates{{
        {CyclePhase::Menstrual, probabilities.menstrual},
        {CyclePhase::Follicular, probabilities.follicular},
        {CyclePhase::OvulationWindow, probabilities.ovulation_window},
        {CyclePhase::Luteal, probabilities.luteal},
        {CyclePhase::Uncertain, probabilities.uncertain}
    }};
    const auto most_likely = std::max_element(candidates.begin(), candidates.end(),
        [](const auto& left, const auto& right) { return left.second < right.second; });
    const double confidence = most_likely->second;
    const CyclePhase phase = confidence < 0.55 ? CyclePhase::Learning : most_likely->first;
    return CyclePhaseEstimate{
        phase, cycle_day_value, expected_cycle_length,
        observed_lengths.size(), completed_bleeding_durations.size(), confidence,
        probabilities, cycle_history_available || bleeding_history_available,
        cycle_history_available, bleeding_history_available
    };
}

std::optional<double> probability_on_cycle_day(
    const std::vector<SymptomObservation>& observations, std::uint32_t target_cycle_day) {
    std::size_t matching_trials = 0;
    std::size_t matching_successes = 0;
    std::size_t other_trials = 0;
    std::size_t other_successes = 0;
    for (const auto& entry : observations) {
        if (entry.cycle_day == target_cycle_day) {
            ++matching_trials;
            if (entry.occurred) ++matching_successes;
        } else {
            ++other_trials;
            if (entry.occurred) ++other_successes;
        }
    }
    if (matching_trials == 0U || matching_successes == 0U) return std::nullopt;
    return hierarchical_binary_probability(matching_successes, matching_trials,
        other_successes, other_trials, 4.0);
}

} // namespace miora
