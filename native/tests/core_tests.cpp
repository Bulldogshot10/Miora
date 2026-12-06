#include "miora/date.hpp"
#include "miora/engine.hpp"

#include <cassert>
#include <cmath>
#include <iostream>
#include <numeric>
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
    test_cycle_posterior();
    test_changepoint_weights();
    test_prediction_and_phase();
    test_symptom_model_hides_unreported_days();
    std::cout << "Miora native core tests passed.\n";
}
