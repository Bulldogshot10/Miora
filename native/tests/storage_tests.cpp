#include "miora/application.hpp"
#include "miora/storage.hpp"

#include <sqlite3.h>

#include <array>
#include <cassert>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>

namespace {

class TemporaryDatabase final {
public:
    TemporaryDatabase() {
        const auto ticks = std::chrono::steady_clock::now().time_since_epoch().count();
        path_ = std::filesystem::temp_directory_path() /
            ("miora-native-" + std::to_string(ticks) + ".sqlite3");
    }

    TemporaryDatabase(const TemporaryDatabase&) = delete;
    TemporaryDatabase& operator=(const TemporaryDatabase&) = delete;

    ~TemporaryDatabase() {
        std::error_code ignored;
        std::filesystem::remove(path_, ignored);
        auto wal = path_;
        wal += "-wal";
        std::filesystem::remove(wal, ignored);
        auto shm = path_;
        shm += "-shm";
        std::filesystem::remove(shm, ignored);
    }

    [[nodiscard]] const std::filesystem::path& path() const noexcept { return path_; }

private:
    std::filesystem::path path_;
};

std::array<std::uint8_t, 32> test_key() {
    std::array<std::uint8_t, 32> key{};
    for (std::size_t index = 0; index < key.size(); ++index) {
        key[index] = static_cast<std::uint8_t>(index + 1U);
    }
    return key;
}

template <typename Operation>
void expect_rejection(Operation&& operation) {
    bool rejected = false;
    try {
        operation();
    } catch (const std::exception&) {
        rejected = true;
    }
    assert(rejected);
}

void test_encrypted_database_reopen_and_checkin_validation() {
    TemporaryDatabase file;
    const auto key = test_key();
    const auto period_start = miora::Date::parse("2026-12-01");
    const auto checkin_date = miora::Date::parse("2026-12-13");

    {
        miora::Repository repository(file.path().string(), key);
        assert(repository.add_period_start(period_start));

        miora::ApplicationService service(repository);
        expect_rejection([&] {
            static_cast<void>(service.save_daily_checkin(
                checkin_date, 3, 4,
                {{static_cast<miora::SymptomCode>(99), miora::Severity::Mild}},
                checkin_date));
        });
        expect_rejection([&] {
            static_cast<void>(service.save_daily_checkin(
                checkin_date, 3, 4,
                {{miora::SymptomCode::Cramps, static_cast<miora::Severity>(99)}},
                checkin_date));
        });
        expect_rejection([&] {
            static_cast<void>(service.save_daily_checkin(
                checkin_date, 6, 4, {}, checkin_date));
        });
        expect_rejection([&] {
            repository.save_daily_checkin(
                checkin_date, 3, 4,
                {{static_cast<miora::SymptomCode>(99), miora::Severity::Mild}});
        });
        expect_rejection([&] {
            repository.save_daily_checkin(
                checkin_date, 3, 4,
                {{miora::SymptomCode::Cramps, static_cast<miora::Severity>(99)}});
        });
        expect_rejection([&] {
            repository.restore_backup_snapshot({}, {{
                checkin_date, 3, 4,
                {{static_cast<miora::SymptomCode>(99), miora::Severity::Mild}}
            }});
        });
        assert(repository.daily_checkin_count() == 0U);

        const auto snapshot = service.save_daily_checkin(
            checkin_date, 3, 4,
            {{miora::SymptomCode::Cramps, miora::Severity::Moderate}},
            checkin_date);
        assert(snapshot.checkins_tracked == 1U);
    }

    {
        miora::Repository reopened(file.path().string(), key);
        assert(reopened.latest_period_start() == period_start);
        const auto record = reopened.daily_checkin(checkin_date);
        assert(record.has_value());
        assert(record->mood_score == 3);
        assert(record->energy_score == 4);
        assert(record->symptoms.size() == 1U);
        assert(record->symptoms.front().code == miora::SymptomCode::Cramps);
    }

    auto wrong_key = key;
    wrong_key[0] ^= 0xffU;
    expect_rejection([&] {
        miora::Repository wrong_key_repository(file.path().string(), wrong_key);
        static_cast<void>(wrong_key_repository.daily_checkin_count());
    });
}

void test_plaintext_legacy_database_migration() {
    TemporaryDatabase file;
    sqlite3* raw = nullptr;
    const int open_result = sqlite3_open(file.path().string().c_str(), &raw);
    if (open_result != SQLITE_OK || raw == nullptr) {
        if (raw) sqlite3_close_v2(raw);
        throw std::runtime_error("Could not create plaintext migration fixture.");
    }

    char* error_message = nullptr;
    const int exec_result = sqlite3_exec(raw, R"SQL(
CREATE TABLE period_starts (start_date TEXT NOT NULL);
INSERT INTO period_starts (start_date) VALUES ('2026-11-01');
PRAGMA user_version = 0;
)SQL", nullptr, nullptr, &error_message);
    if (exec_result != SQLITE_OK) {
        const std::string detail = error_message ? error_message : "SQLite fixture setup failed.";
        sqlite3_free(error_message);
        sqlite3_close_v2(raw);
        throw std::runtime_error(detail);
    }
    sqlite3_close_v2(raw);

    const auto key = test_key();
    {
        miora::Repository migrated(file.path().string(), key);
        const auto starts = migrated.period_start_dates();
        assert(starts.size() == 1U);
        assert(starts.front() == miora::Date::parse("2026-11-01"));
    }

    std::ifstream encrypted_file(file.path(), std::ios::binary);
    std::array<char, 16> header{};
    encrypted_file.read(header.data(), static_cast<std::streamsize>(header.size()));
    assert(encrypted_file.gcount() == static_cast<std::streamsize>(header.size()));
    constexpr std::array<char, 16> plaintext_header{
        'S','Q','L','i','t','e',' ','f','o','r','m','a','t',' ','3','\0'
    };
    assert(header != plaintext_header);
}

} // namespace

int main() {
    test_encrypted_database_reopen_and_checkin_validation();
    test_plaintext_legacy_database_migration();
    std::cout << "Miora SQLCipher storage integration tests passed.\n";
}
