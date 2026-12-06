#pragma once

#include "miora/domain.hpp"

#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <utility>
#include <vector>

struct sqlite3;

namespace miora {

struct PeriodBleedingRecord {
    Date start_date{2000, 1, 1};
    std::optional<Date> end_date;
    std::optional<Date> last_observation;
    bool end_confirmed{};
};

struct DailyCheckinRecord {
    std::int32_t mood_score{};
    std::int32_t energy_score{};
    std::vector<SymptomEntry> symptoms;
};

struct PeriodBackupRecord {
    Date start_date{2000, 1, 1};
    std::optional<Date> end_date;
    std::optional<std::int32_t> flow_intensity;
    std::optional<Date> last_observation;
    bool end_confirmed{};
};

struct DailyCheckinBackupRecord {
    Date date{2000, 1, 1};
    std::int32_t mood_score{};
    std::int32_t energy_score{};
    std::vector<SymptomEntry> symptoms;
};

using DailySymptomHistory = std::vector<std::pair<Date, std::vector<SymptomCode>>>;

class Database final {
public:
    Database() = default;
    Database(const Database&) = delete;
    Database& operator=(const Database&) = delete;
    Database(Database&& other) noexcept;
    Database& operator=(Database&& other) noexcept;
    ~Database();

    [[nodiscard]] static Database open(const std::string& path, std::span<const std::uint8_t> key);
    [[nodiscard]] sqlite3* handle() const noexcept { return connection_; }

private:
    explicit Database(sqlite3* connection) noexcept : connection_(connection) {}
    sqlite3* connection_{};
};

class Repository final {
public:
    Repository(std::string path, std::span<const std::uint8_t> key);

    [[nodiscard]] bool add_period_start(const Date& date);
    [[nodiscard]] bool add_period_start_with_end(const Date& start, std::optional<Date> end);
    void set_period_end(const Date& start, const Date& end);
    void report_bleeding_status(
        const Date& start, const Date& observation_date, bool still_bleeding,
        std::optional<Date> last_bleeding_date);

    [[nodiscard]] std::optional<PeriodBleedingRecord> latest_period_bleeding_record() const;
    [[nodiscard]] std::vector<std::uint32_t> confirmed_bleeding_durations() const;
    [[nodiscard]] std::vector<Date> period_start_dates() const;
    [[nodiscard]] std::optional<Date> latest_period_start() const;

    void save_daily_checkin(
        const Date& date, std::int32_t mood_score, std::int32_t energy_score,
        const std::vector<SymptomEntry>& symptoms);
    [[nodiscard]] std::vector<Date> daily_checkin_dates() const;
    [[nodiscard]] std::optional<DailyCheckinRecord> daily_checkin(const Date& date) const;
    [[nodiscard]] DailySymptomHistory daily_checkins_with_symptoms() const;

    [[nodiscard]] std::pair<std::vector<PeriodBackupRecord>, std::vector<DailyCheckinBackupRecord>>
    export_backup_snapshot() const;
    void restore_backup_snapshot(
        const std::vector<PeriodBackupRecord>& periods,
        const std::vector<DailyCheckinBackupRecord>& checkins);
    [[nodiscard]] std::size_t daily_checkin_count() const;

private:
    Database database_;
};

} // namespace miora
