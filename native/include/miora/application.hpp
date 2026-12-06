#pragma once

#include "miora/engine.hpp"
#include "miora/storage.hpp"

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

namespace miora {

struct SymptomPatternSnapshot {
    SymptomCode code{};
    double probability{};
    std::size_t observations_used{};
};

struct BleedingPrompt {
    Date period_start{2000, 1, 1};
    Date check_date{2000, 1, 1};
    std::uint32_t predicted_bleeding_duration_days{};
    std::size_t completed_bleeding_durations_used{};
};

struct DashboardSnapshot {
    std::optional<Date> last_period_start;
    std::optional<std::uint32_t> cycle_day;
    std::optional<Date> expected_next_period_start;
    std::optional<Date> earliest_next_period_start;
    std::optional<Date> latest_next_period_start;
    std::size_t cycles_tracked{};
    std::optional<double> average_cycle_length;
    std::size_t checkins_tracked{};
    std::vector<Date> period_starts;
    std::vector<Date> checkin_dates;
    std::optional<CyclePhaseEstimate> phase;
    std::vector<SymptomPatternSnapshot> symptom_patterns;
    std::optional<BleedingPrompt> bleeding_prompt;
};

class ApplicationService final {
public:
    explicit ApplicationService(Repository& repository) noexcept : repository_(repository) {}

    [[nodiscard]] DashboardSnapshot dashboard_snapshot(const Date& today) const;
    [[nodiscard]] DashboardSnapshot log_period_start(
        const Date& start, std::optional<Date> end, const Date& today);
    [[nodiscard]] DashboardSnapshot report_bleeding_status(
        const Date& period_start, const Date& observation_date,
        bool still_bleeding, std::optional<Date> last_bleeding_date,
        const Date& today);

    [[nodiscard]] std::optional<DailyCheckinRecord> get_daily_checkin(
        const Date& date, const Date& today) const;
    [[nodiscard]] DashboardSnapshot save_daily_checkin(
        const Date& date, std::int32_t mood_score, std::int32_t energy_score,
        const std::vector<SymptomEntry>& symptoms, const Date& today);

private:
    [[nodiscard]] std::vector<SymptomPatternSnapshot> symptom_patterns_for_cycle_day(
        const std::vector<Date>& starts, std::uint32_t target_cycle_day) const;
    [[nodiscard]] std::optional<BleedingPrompt> bleeding_prompt_for_today(
        const std::optional<PeriodBleedingRecord>& latest_record,
        const std::vector<std::uint32_t>& completed_durations,
        const Date& today) const;

    Repository& repository_;
};

} // namespace miora
