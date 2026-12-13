#include "miora/date.hpp"
#include "miora/engine.hpp"

#include <cassert>
#include <cmath>
#include <cstdint>
#include <iostream>
#include <limits>
#include <numeric>
#include <stdexcept>
#include <vector>

using miora::Date;

namespace {

void test_date_arithmetic() {
    const auto start = Date::parse("2026-01-01");
    const auto end = Date::parse("2026-01-29");
    assert(start.days_until(end) == 28);
    assert(start.add_days(28) == end);
    assert(miora::cycle_day(start, end) == 29U);
    assert(miora::cycle_length_days(start, end) == 28U);
}

void test_date_range_boundaries() {
    const Date first{1, 1, 1};
    const Date last{9999, 12, 31};
    assert(first.to_string() == "0001-01-01");
    assert(last.to_string() == "9999-12-31");

    const auto must_reject = [](auto&& operation) {
        bool rejected = false;
        try {
            operation();
        } catch (const std::exception&) {
            rejected = true;
        }
        assert(rejected);
    };

    must_reject([] { static_cast<void>(Date{0, 1, 1}); });
    must_reject([] { static_cast<void>(Date{10000, 1, 1}); });
    must_reject([&] { static_cast<void>(first.add_days(-1)); });
    must_reject([&] { static_cast<void>(last.add_days(1)); });
    must_reject([&] { static_cast<void>(first.add_days(std::numeric_limits<std::int64_t>::min())); });
    must_reject([&] { static_cast<void>(last.add_days(std::numeric_limits<std::int64_t>::max())); });
}

void test_cycle_posterior() {
    miora::CycleLengthPosterior posterior;
    assert(posterior.observe(28));
    assert(posterior.observe(28));
    assert(!posterior.observe(90));
    assert(posterior.observations() == 2U);
    assert(posterior.probability(28).value() > posterior.probability(29).value());
    const auto distribution = posterior.distribution();
    const auto total = std::accumulate(
        distribution.begin(), distribution.end(), 0.0,
        [](double sum, const auto& item) { return sum + item.second; });
    assert(std::abs(total - 1.0) < 1e-10);
}

void test_changepoint_weights() {
    const auto result = miora::detect_cycle_regimes({28.0, 29.0, 28.0, 45.0, 46.0, 45.0});
    assert(result.regime_weights.size() == 6U);
    for (const auto weight : result.regime_weights) assert(weight >= 0.0 && weight <= 1.0);
    assert(result.current_changepoint_probability >= 0.0);
}

void test_prediction_and_phase() {
    const std::vector<Date> starts{
        Date::parse("2026-01-01"),
        Date::parse("2026-01-29"),
        Date::parse("2026-02-26"),
        Date::parse("2026-03-26")
    };
    const auto prediction = miora::estimate_next_period(starts);
    assert(prediction.has_value());
    assert(prediction->expected_start >= prediction->earliest_start);
    assert(prediction->latest_start >= prediction->expected_start);
    assert(prediction->cycle_intervals_used == 3U);

    const auto phase = miora::estimate_cycle_phase(
        starts, {5U, 5U}, Date::parse("2026-04-02"), 5U, std::nullopt);
    assert(phase.has_value());
    assert(phase->cycle_day == 8U);
    const auto active_bleeding = miora::estimate_cycle_phase(
        starts, {5U, 5U}, Date::parse("2026-04-02"), std::nullopt, 8U);
    assert(active_bleeding.has_value());
    assert(active_bleeding->phase == miora::CyclePhase::Menstrual);
    assert(active_bleeding->confidence == 1.0);
}

void test_rolling_origin_validation() {
    const std::vector<Date> starts{
        Date::parse("2026-01-01"),
        Date::parse("2026-01-29"),
        Date::parse("2026-02-26"),
        Date::parse("2026-03-26"),
        Date::parse("2026-04-23"),
        Date::parse("2026-05-21")
    };
    const auto evaluation = miora::evaluate_rolling_origin(starts);
    assert(evaluation.has_value());
    assert(evaluation->censor_age_days == 14U);
    assert(evaluation->survival.predictions > 0U);
    assert(evaluation->median_mad_baseline.predictions > 0U);
    assert(evaluation->survival.interval_coverage >= 0.0);
    assert(evaluation->survival.interval_coverage <= 1.0);
    assert(evaluation->median_mad_baseline.interval_coverage >= 0.0);
    assert(evaluation->median_mad_baseline.interval_coverage <= 1.0);
    assert(std::isfinite(evaluation->survival.mean_interval_width_days));
    assert(std::isfinite(evaluation->survival.mean_absolute_median_error_days));
    assert(std::isfinite(evaluation->survival.mean_interval_score));
    assert(std::isfinite(evaluation->median_mad_baseline.mean_interval_width_days));
    assert(std::isfinite(evaluation->median_mad_baseline.mean_absolute_median_error_days));
    assert(std::isfinite(evaluation->median_mad_baseline.mean_interval_score));
    assert(evaluation->survival_mean_pinball_loss >= 0.0);
    assert(std::isfinite(evaluation->survival_mean_pinball_loss));
    assert(!miora::evaluate_rolling_origin_with(starts, 1U, 14U).has_value());
    assert(!miora::evaluate_rolling_origin_with(starts, 2U, 0U).has_value());
}

void test_rejects_nonfinite_engine_inputs() {
    const double nan = std::numeric_limits<double>::quiet_NaN();

    bool rejected = false;
    try {
        static_cast<void>(miora::CycleLengthPosterior{15U, 60U, nan});
    } catch (const std::invalid_argument&) {
        rejected = true;
    }
    assert(rejected);

    rejected = false;
    try {
        static_cast<void>(miora::detect_cycle_regimes({28.0, nan}));
    } catch (const std::invalid_argument&) {
        rejected = true;
    }
    assert(rejected);

    const std::vector<double> lengths{28.0, 30.0};
    miora::PopulationPrior invalid_prior;
    invalid_prior.within_person_sd = nan;
    rejected = false;
    try {
        static_cast<void>(miora::infer_cycle_length(lengths, {1.0, 1.0}, invalid_prior));
    } catch (const std::invalid_argument&) {
        rejected = true;
    }
    assert(rejected);

    invalid_prior = miora::PopulationPrior{};
    invalid_prior.mean_cycle_days = 0.0;
    rejected = false;
    try {
        static_cast<void>(miora::infer_cycle_length(lengths, {1.0, 1.0}, invalid_prior));
    } catch (const std::invalid_argument&) {
        rejected = true;
    }
    assert(rejected);

    const auto posterior = miora::infer_cycle_length(lengths, {1.0, 1.0});
    rejected = false;
    try {
        static_cast<void>(miora::predict_next_cycle(lengths, {nan, 1.0}, std::nullopt, posterior));
    } catch (const std::invalid_argument&) {
        rejected = true;
    }
    assert(rejected);

    assert(!miora::hierarchical_binary_probability(1U, 1U, 0U, 0U, nan).has_value());
}

void test_symptom_model_hides_unreported_days() {
    const std::vector<miora::SymptomObservation> observations{
        {12U, false}, {12U, false}, {13U, true}, {13U, false}
    };
    assert(!miora::probability_on_cycle_day(observations, 12U).has_value());
    assert(miora::probability_on_cycle_day(observations, 13U).has_value());
}


void test_statistics_and_cycle_observations() {
    const std::vector<double> sample{1.0, 2.0, 3.0, 8.0};
    assert(miora::mean(sample).has_value());
    assert(std::abs(*miora::mean(sample) - 3.5) < 1e-12);
    assert(std::abs(*miora::median(sample) - 2.5) < 1e-12);
    assert(std::abs(*miora::median_absolute_deviation(sample) - 1.0) < 1e-12);
    assert(!miora::mean({}).has_value());
    assert(!miora::median({}).has_value());
    assert(!miora::median_absolute_deviation({}).has_value());

    const double nan = std::numeric_limits<double>::quiet_NaN();
    const std::vector<double> unordered_values{nan, 1.0};
    const auto nan_median = miora::median(unordered_values);
    assert(nan_median.has_value());
    assert(std::isnan(*nan_median));

    const auto completed = miora::CycleObservation::completed_interval(28U);
    const auto missed = miora::CycleObservation::completed_interval(61U);
    const auto too_short = miora::CycleObservation::completed_interval(14U);
    const auto censored = miora::CycleObservation::right_censored(21U);
    assert(completed.kind == miora::CycleObservationKind::Completed);
    assert(missed.kind == miora::CycleObservationKind::PotentiallyMissedPeriodLog);
    assert(too_short.kind == miora::CycleObservationKind::OutsideSupportedRange);
    assert(censored.kind == miora::CycleObservationKind::RightCensored);
    assert(censored.elapsed_days == 21U);
}

void test_changepoint_distribution_invariants() {
    const auto result = miora::detect_cycle_regimes(
        {28.0, 29.0, 28.0, 45.0, 46.0, 45.0});
    assert(result.regime_weights.size() == 6U);
    assert(!result.run_length_probabilities.empty());

    double probability_sum = 0.0;
    for (const auto& [run_length, probability] : result.run_length_probabilities) {
        assert(run_length > 0U);
        assert(probability >= 0.0 && probability <= 1.0);
        probability_sum += probability;
    }
    assert(std::abs(probability_sum - 1.0) < 1e-10);

    for (std::size_t index = 0; index < result.regime_weights.size(); ++index) {
        const auto weight = result.regime_weights[index];
        assert(weight >= 0.0 && weight <= 1.0);
        if (index > 0U) {
            assert(result.regime_weights[index - 1U] <= weight + 1e-12);
        }
    }
}

void test_bleeding_duration_posterior() {
    miora::BleedingDurationPosterior posterior;
    assert(posterior.median_duration() == 5U);
    assert(!posterior.observe(0U));
    assert(!posterior.observe(15U));
    for (int index = 0; index < 5; ++index) {
        assert(posterior.observe(4U));
    }
    assert(posterior.median_duration() == 4U);
    assert(posterior.observations() == 5U);
    assert(!posterior.probability(0U).has_value());

    double total = 0.0;
    for (const auto& [days, probability] : posterior.distribution()) {
        assert(days >= 1U && days <= 14U);
        assert(probability >= 0.0 && probability <= 1.0);
        total += probability;
    }
    assert(std::abs(total - 1.0) < 1e-10);
    assert(miora::estimate_bleeding_duration({5U, 5U, 5U}).observations() == 3U);
}

void test_hierarchical_and_survival_models() {
    const std::vector<double> lengths{27.0, 28.0, 29.0, 30.0};
    const std::vector<double> weights{1.0, 1.0, 1.0, 1.0};
    const auto posterior = miora::infer_cycle_length(lengths, weights);
    assert(std::isfinite(posterior.mean_cycle_days));
    assert(posterior.mean_cycle_days > 27.0 && posterior.mean_cycle_days < 30.0);
    assert(posterior.posterior_sd > 0.0);
    assert(posterior.predictive_sd > posterior.posterior_sd);
    assert(posterior.effective_observations == 4.0);
    assert(posterior.predictive_cdf(posterior.mean_cycle_days) > 0.49);
    assert(posterior.predictive_cdf(posterior.mean_cycle_days) < 0.51);

    const auto binary = miora::hierarchical_binary_probability(2U, 3U, 1U, 4U, 4.0);
    assert(binary.has_value() && *binary > 0.0 && *binary < 1.0);
    assert(!miora::hierarchical_binary_probability(2U, 1U, 0U, 0U, 4.0).has_value());

    const auto forecast = miora::predict_next_cycle(lengths, weights, 14.0, posterior);
    assert(forecast.has_value());
    assert(forecast->p10_days > 14U);
    assert(forecast->p10_days <= forecast->median_days);
    assert(forecast->median_days <= forecast->p90_days);
    assert(forecast->p90_days <= 240U);
    assert(std::abs(forecast->weibull_weight + forecast->gamma_weight - 1.0) < 1e-10);
    assert(forecast->hierarchical_weight >= 0.0 && forecast->hierarchical_weight <= 1.0);

    // No forecast can be found beyond the model's explicit 240-day search range.
    assert(!miora::predict_next_cycle(
        lengths, weights, 1.0e100, posterior).has_value());
}

void test_cycle_estimators_and_future_date_filtering() {
    const std::vector<Date> starts{
        Date::parse("2026-01-01"),
        Date::parse("2026-01-29"),
        Date::parse("2026-02-26"),
        Date::parse("2026-03-26")
    };
    const Date today = Date::parse("2026-04-01");
    auto with_future_date = starts;
    with_future_date.push_back(Date::parse("2026-05-21"));

    const auto censored = miora::estimate_next_period_at(starts, today);
    const auto censored_with_future = miora::estimate_next_period_at(with_future_date, today);
    assert(censored.has_value() && censored_with_future.has_value());
    assert(censored->expected_start == censored_with_future->expected_start);
    assert(censored->earliest_start == censored_with_future->earliest_start);
    assert(censored->latest_start == censored_with_future->latest_start);

    const auto baseline = miora::estimate_next_period_baseline(starts);
    assert(baseline.has_value());
    assert(baseline->expected_start == Date::parse("2026-04-23"));
    assert(baseline->earliest_start == Date::parse("2026-04-22"));
    assert(baseline->latest_start == Date::parse("2026-04-24"));
    assert(!miora::estimate_next_period_at(starts, Date::parse("2025-12-31")).has_value());
}

void test_phase_probabilities_across_cycle_days() {
    const std::vector<Date> starts{
        Date::parse("2026-01-01"),
        Date::parse("2026-01-29"),
        Date::parse("2026-02-26")
    };
    for (std::uint32_t day = 1U; day <= 70U; ++day) {
        const auto date = Date::parse("2026-02-26").add_days(
            static_cast<std::int64_t>(day - 1U));
        const auto estimate = miora::estimate_cycle_phase(starts, {5U, 5U}, date);
        assert(estimate.has_value());
        assert(estimate->cycle_day == day);
        const auto& probabilities = estimate->probabilities;
        const double total = probabilities.menstrual + probabilities.follicular
            + probabilities.ovulation_window + probabilities.luteal + probabilities.uncertain;
        assert(std::abs(total - 1.0) < 1e-9);
        assert(estimate->confidence >= 0.0 && estimate->confidence <= 1.0);
    }
}

void test_symptom_probability_positive_only() {
    const std::vector<miora::SymptomObservation> observations{
        {12U, false}, {12U, false}, {13U, true}, {13U, false}, {14U, true}
    };
    const auto probability = miora::probability_on_cycle_day(observations, 13U);
    assert(probability.has_value());
    assert(*probability > 0.0 && *probability < 1.0);
    assert(!miora::probability_on_cycle_day(observations, 12U).has_value());
    assert(!miora::probability_on_cycle_day({}, 13U).has_value());
}

} // namespace

int main() {
    test_date_arithmetic();
    test_date_range_boundaries();
    test_cycle_posterior();
    test_changepoint_weights();
    test_prediction_and_phase();
    test_rolling_origin_validation();
    test_rejects_nonfinite_engine_inputs();
    test_symptom_model_hides_unreported_days();
    test_statistics_and_cycle_observations();
    test_changepoint_distribution_invariants();
    test_bleeding_duration_posterior();
    test_hierarchical_and_survival_models();
    test_cycle_estimators_and_future_date_filtering();
    test_phase_probabilities_across_cycle_days();
    test_symptom_probability_positive_only();
    std::cout << "Miora native core tests passed.\n";
}
