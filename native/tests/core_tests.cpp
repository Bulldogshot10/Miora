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
    assert(evaluation->survival_mean_pinball_loss >= 0.0);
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
    std::cout << "Miora native core tests passed.\n";
}
