#include "miora/application.hpp"

#include <algorithm>
#include <array>
#include <stdexcept>

namespace miora {
namespace {

std::optional<std::uint32_t> confirmed_duration_for_current_period(
    const std::optional<PeriodBleedingRecord>& record) {
    if (!record || !record->end_confirmed || !record->end_date) return std::nullopt;
    if (*record->end_date < record->start_date) return std::nullopt;
    return static_cast<std::uint32_t>(record->start_date.days_until(*record->end_date) + 1);
}

std::optional<std::uint32_t> observed_bleeding_through_cycle_day(
    const std::optional<PeriodBleedingRecord>& record, const Date& today) {
    if (!record || record->end_confirmed || !record->last_observation) return std::nullopt;
    if (*record->last_observation < record->start_date || *record->last_observation < today) {
        return std::nullopt;
    }
    return static_cast<std::uint32_t>(record->start_date.days_until(*record->last_observation) + 1);
}

void validate_daily_checkin(
    std::int32_t mood_score, std::int32_t energy_score,
    const std::vector<SymptomEntry>& symptoms) {
    if (mood_score < 1 || mood_score > 5 || energy_score < 1 || energy_score > 5) {
        throw std::invalid_argument("Mood and energy scores must be between 1 and 5.");
    }
    if (symptoms.size() > 5U) {
        throw std::invalid_argument("A check-in cannot contain more than five symptoms.");
    }

    std::array<bool, 5> seen{};
    for (const auto& symptom : symptoms) {
        const auto index = static_cast<std::size_t>(symptom.code);
        if (index >= seen.size() || symptom_key(symptom.code).empty()) {
            throw std::invalid_argument("A check-in contains an unknown symptom code.");
        }
        if (seen[index]) {
            throw std::invalid_argument("A check-in contains a duplicate symptom.");
        }
        seen[index] = true;

        const auto severity = static_cast<std::int32_t>(symptom.severity);
        if (severity < static_cast<std::int32_t>(Severity::Mild) ||
            severity > static_cast<std::int32_t>(Severity::Severe)) {
            throw std::invalid_argument("Symptom severity must be mild, moderate, or severe.");
        }
    }
}

} // namespace

DashboardSnapshot ApplicationService::dashboard_snapshot(const Date& today) const {
    DashboardSnapshot snapshot;
    snapshot.period_starts = repository_.period_start_dates();
    if (!snapshot.period_starts.empty()) snapshot.last_period_start = snapshot.period_starts.back();
    if (snapshot.last_period_start) snapshot.cycle_day = cycle_day(*snapshot.last_period_start, today);

    std::vector<double> intervals;
    intervals.reserve(snapshot.period_starts.size());
    for (std::size_t index = 1; index < snapshot.period_starts.size(); ++index) {
        const auto days = cycle_length_days(snapshot.period_starts[index - 1U], snapshot.period_starts[index]);
        if (days && *days >= min_cycle_length && *days <= max_cycle_length) {
            intervals.push_back(static_cast<double>(*days));
        }
    }
    snapshot.cycles_tracked = intervals.size();
    snapshot.average_cycle_length = mean(intervals);

    const auto prediction = estimate_next_period_at(snapshot.period_starts, today);
    if (prediction) {
        snapshot.expected_next_period_start = prediction->expected_start;
        snapshot.earliest_next_period_start = prediction->earliest_start;
        snapshot.latest_next_period_start = prediction->latest_start;
    }

    snapshot.checkin_dates = repository_.daily_checkin_dates();
    snapshot.checkins_tracked = snapshot.checkin_dates.size();
    const auto latest_record = repository_.latest_period_bleeding_record();
    const auto completed_durations = repository_.confirmed_bleeding_durations();
    snapshot.phase = estimate_cycle_phase(
        snapshot.period_starts, completed_durations, today,
        confirmed_duration_for_current_period(latest_record),
        observed_bleeding_through_cycle_day(latest_record, today));

    if (snapshot.phase) {
        snapshot.symptom_patterns = symptom_patterns_for_cycle_day(
            snapshot.period_starts, snapshot.phase->cycle_day);
    }
    snapshot.bleeding_prompt = bleeding_prompt_for_today(latest_record, completed_durations, today);
    return snapshot;
}

DashboardSnapshot ApplicationService::log_period_start(
    const Date& start, std::optional<Date> end, const Date& today) {
    if (start > today) throw std::invalid_argument("A period start date cannot be in the future.");
    if (end && *end < start) throw std::invalid_argument("The last bleeding day must be on or after the first day.");
    if (end && *end > today) throw std::invalid_argument("The last bleeding day cannot be in the future.");
    static_cast<void>(repository_.add_period_start_with_end(start, end));
    return dashboard_snapshot(today);
}

DashboardSnapshot ApplicationService::report_bleeding_status(
    const Date& period_start, const Date& observation_date,
    bool still_bleeding, std::optional<Date> last_bleeding_date,
    const Date& today) {
    if (observation_date != today) {
        throw std::invalid_argument("Refresh the dashboard before answering the bleeding check.");
    }
    if (!still_bleeding && !last_bleeding_date) {
        throw std::invalid_argument("Select the last day you were bleeding.");
    }
    const auto latest = repository_.latest_period_bleeding_record();
    if (!latest) throw std::invalid_argument("No period start is available.");
    if (latest->start_date != period_start) {
        throw std::invalid_argument("The current period changed. Refresh and try again.");
    }
    if (latest->end_confirmed) {
        throw std::invalid_argument("This period has already been marked as finished.");
    }
    repository_.report_bleeding_status(period_start, observation_date, still_bleeding, last_bleeding_date);
    return dashboard_snapshot(today);
}

std::optional<DailyCheckinRecord> ApplicationService::get_daily_checkin(
    const Date& date, const Date& today) const {
    if (date > today) throw std::invalid_argument("A check-in date cannot be in the future.");
    return repository_.daily_checkin(date);
}

DashboardSnapshot ApplicationService::save_daily_checkin(
    const Date& date, std::int32_t mood_score, std::int32_t energy_score,
    const std::vector<SymptomEntry>& symptoms, const Date& today) {
    if (date > today) throw std::invalid_argument("A check-in date cannot be in the future.");
    validate_daily_checkin(mood_score, energy_score, symptoms);
    repository_.save_daily_checkin(date, mood_score, energy_score, symptoms);
    return dashboard_snapshot(today);
}

std::vector<SymptomPatternSnapshot> ApplicationService::symptom_patterns_for_cycle_day(
    const std::vector<Date>& starts, std::uint32_t target_cycle_day) const {
    if (starts.empty()) return {};
    const auto checkins = repository_.daily_checkins_with_symptoms();
    constexpr std::array<SymptomCode, 5> codes{
        SymptomCode::Cramps, SymptomCode::Bloating, SymptomCode::Headache,
        SymptomCode::Fatigue, SymptomCode::MoodChanges
    };
    std::array<std::vector<SymptomObservation>, codes.size()> observations_by_code;
    for (auto& observations : observations_by_code) observations.reserve(checkins.size());

    std::size_t start_index = 0;
    for (const auto& [date, symptoms] : checkins) {
        while (start_index + 1U < starts.size() && starts[start_index + 1U] <= date) ++start_index;
        if (starts[start_index] > date) continue;
        const auto day_value = static_cast<std::uint32_t>(starts[start_index].days_until(date) + 1);
        for (std::size_t index = 0; index < codes.size(); ++index) {
            const bool occurred = std::find(symptoms.begin(), symptoms.end(), codes[index]) != symptoms.end();
            observations_by_code[index].push_back({day_value, occurred});
        }
    }

    std::vector<SymptomPatternSnapshot> result;
    for (std::size_t index = 0; index < codes.size(); ++index) {
        const auto matching = static_cast<std::size_t>(std::count_if(
            observations_by_code[index].begin(), observations_by_code[index].end(),
            [target_cycle_day](const SymptomObservation& observation) {
                return observation.cycle_day == target_cycle_day;
            }));
        if (matching == 0U) continue;
        const auto probability = probability_on_cycle_day(observations_by_code[index], target_cycle_day);
        if (probability) result.push_back({codes[index], *probability, matching});
    }
    return result;
}

std::optional<BleedingPrompt> ApplicationService::bleeding_prompt_for_today(
    const std::optional<PeriodBleedingRecord>& latest_record,
    const std::vector<std::uint32_t>& completed_durations,
    const Date& today) const {
    if (!latest_record || latest_record->end_confirmed || today < latest_record->start_date) {
        return std::nullopt;
    }
    if (latest_record->last_observation && *latest_record->last_observation >= today) {
        return std::nullopt;
    }
    const auto day = cycle_day(latest_record->start_date, today);
    if (!day) return std::nullopt;
    const auto posterior = estimate_bleeding_duration(completed_durations);
    const auto predicted_duration = posterior.median_duration();
    if (*day < predicted_duration) return std::nullopt;
    return BleedingPrompt{
        latest_record->start_date, today, predicted_duration, posterior.observations()
    };
}

} // namespace miora
