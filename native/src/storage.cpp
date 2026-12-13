#include "miora/storage.hpp"

#include <sqlite3.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <filesystem>
#include <fstream>
#include <limits>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <system_error>

namespace miora {
namespace {

std::mutex database_open_mutex;

class WipeString final {
public:
    explicit WipeString(std::string value) : value_(std::move(value)) {}
    WipeString(const WipeString&) = delete;
    WipeString& operator=(const WipeString&) = delete;
    ~WipeString() {
        volatile char* data = value_.data();
        for (std::size_t index = 0; index < value_.size(); ++index) data[index] = 0;
    }
    [[nodiscard]] const std::string& get() const noexcept { return value_; }
private:
    std::string value_;
};

constexpr std::array<unsigned char, 16> sqlite_header{
    'S','Q','L','i','t','e',' ','f','o','r','m','a','t',' ','3',0
};

[[noreturn]] void throw_sqlite(sqlite3* db, const std::string& operation) {
    throw std::runtime_error(operation + ": " + (db ? sqlite3_errmsg(db) : "SQLite error"));
}

void exec(sqlite3* db, const char* sql) {
    char* message = nullptr;
    const int result = sqlite3_exec(db, sql, nullptr, nullptr, &message);
    if (result != SQLITE_OK) {
        const std::string detail = message ? message : sqlite3_errmsg(db);
        sqlite3_free(message);
        throw std::runtime_error(detail);
    }
}

class Statement final {
public:
    Statement(sqlite3* db, const char* sql) : db_(db) {
        if (sqlite3_prepare_v2(db_, sql, -1, &statement_, nullptr) != SQLITE_OK) {
            throw_sqlite(db_, "Preparing SQL statement");
        }
    }
    Statement(const Statement&) = delete;
    Statement& operator=(const Statement&) = delete;
    ~Statement() { if (statement_) sqlite3_finalize(statement_); }

    void bind_text(int index, const std::string& value) {
        if (sqlite3_bind_text(statement_, index, value.c_str(), static_cast<int>(value.size()), SQLITE_TRANSIENT) != SQLITE_OK) {
            throw_sqlite(db_, "Binding text");
        }
    }
    void bind_int(int index, std::int32_t value) {
        if (sqlite3_bind_int(statement_, index, value) != SQLITE_OK) throw_sqlite(db_, "Binding integer");
    }
    void bind_int64(int index, std::int64_t value) {
        if (sqlite3_bind_int64(statement_, index, value) != SQLITE_OK) throw_sqlite(db_, "Binding integer");
    }
    void bind_bool(int index, bool value) { bind_int(index, value ? 1 : 0); }
    void bind_null(int index) {
        if (sqlite3_bind_null(statement_, index) != SQLITE_OK) throw_sqlite(db_, "Binding NULL");
    }
    [[nodiscard]] bool step_row() {
        const int result = sqlite3_step(statement_);
        if (result == SQLITE_ROW) return true;
        if (result == SQLITE_DONE) return false;
        throw_sqlite(db_, "Executing query");
    }
    void step_done() {
        const int result = sqlite3_step(statement_);
        if (result != SQLITE_DONE) throw_sqlite(db_, "Executing statement");
    }
    [[nodiscard]] std::string text(int column) const {
        const auto* value = sqlite3_column_text(statement_, column);
        if (!value) return {};
        return reinterpret_cast<const char*>(value);
    }
    [[nodiscard]] std::optional<std::string> optional_text(int column) const {
        if (sqlite3_column_type(statement_, column) == SQLITE_NULL) return std::nullopt;
        return text(column);
    }
    [[nodiscard]] std::int32_t integer(int column) const { return sqlite3_column_int(statement_, column); }
    [[nodiscard]] std::int64_t integer64(int column) const { return sqlite3_column_int64(statement_, column); }
    [[nodiscard]] bool boolean(int column) const { return integer(column) != 0; }
    [[nodiscard]] std::optional<std::int32_t> optional_integer(int column) const {
        if (sqlite3_column_type(statement_, column) == SQLITE_NULL) return std::nullopt;
        return integer(column);
    }
    void finish() { if (statement_) { sqlite3_finalize(statement_); statement_ = nullptr; } }
    [[nodiscard]] sqlite3_stmt* get() const noexcept { return statement_; }

private:
    sqlite3* db_{};
    sqlite3_stmt* statement_{};
};

class Transaction final {
public:
    explicit Transaction(sqlite3* db) : db_(db) { exec(db_, "BEGIN IMMEDIATE;"); }
    Transaction(const Transaction&) = delete;
    Transaction& operator=(const Transaction&) = delete;
    ~Transaction() { if (!committed_) sqlite3_exec(db_, "ROLLBACK;", nullptr, nullptr, nullptr); }
    void commit() { exec(db_, "COMMIT;"); committed_ = true; }
private:
    sqlite3* db_{};
    bool committed_{};
};

void bind_optional_date(Statement& statement, int index, const std::optional<Date>& value) {
    if (value) statement.bind_text(index, value->to_string());
    else statement.bind_null(index);
}

std::optional<Date> optional_date(const Statement& statement, int column) {
    const auto value = statement.optional_text(column);
    return value ? std::optional<Date>{Date::parse(*value)} : std::nullopt;
}

std::string hex_key(std::span<const std::uint8_t> key) {
    constexpr char digits[] = "0123456789abcdef";
    std::string result;
    result.reserve(key.size() * 2U);
    for (const auto byte : key) {
        result.push_back(digits[(byte >> 4U) & 0x0fU]);
        result.push_back(digits[byte & 0x0fU]);
    }
    return result;
}

void validate_key(std::span<const std::uint8_t> key) {
    if (key.size() != 32U) throw std::invalid_argument("The database encryption key must contain exactly 32 bytes.");
}

void apply_key(sqlite3* db, const std::string& key_hex) {
    const WipeString pragma("PRAGMA key = \"x'" + key_hex + "'\";");
    exec(db, pragma.get().c_str());
    exec(db, "PRAGMA cipher_memory_security = ON;");
    Statement cipher_version(db, "PRAGMA cipher_version;");
    if (!cipher_version.step_row() || cipher_version.text(0).empty()) {
        throw std::runtime_error("Miora requires a SQLCipher-enabled SQLite library; plain SQLite is unsupported.");
    }
    cipher_version.finish();
    Statement verify(db, "SELECT count(*) FROM sqlite_master;");
    if (!verify.step_row()) throw std::runtime_error("Could not verify the SQLCipher database key.");
}

bool is_plaintext_sqlite(const std::filesystem::path& path) {
    if (!std::filesystem::is_regular_file(path)) return false;
    std::ifstream file(path, std::ios::binary);
    std::array<unsigned char, 16> header{};
    file.read(reinterpret_cast<char*>(header.data()), static_cast<std::streamsize>(header.size()));
    return file.gcount() == static_cast<std::streamsize>(header.size()) && header == sqlite_header;
}

void remove_sidecars(const std::filesystem::path& path) {
    for (const auto* suffix : {"-wal", "-shm"}) {
        auto sidecar = path;
        sidecar += suffix;
        std::error_code error;
        std::filesystem::remove(sidecar, error);
        if (error) throw std::system_error(error, "Removing SQLite sidecar");
    }
}

void migrate_plaintext_database(const std::filesystem::path& path, const std::string& key_hex) {
    const auto parent = path.has_parent_path() ? path.parent_path() : std::filesystem::current_path();
    const auto temporary = parent / ("." + path.filename().string() + ".sqlcipher-migration.tmp");
    std::error_code cleanup_error;
    std::filesystem::remove(temporary, cleanup_error);
    if (cleanup_error) {
        throw std::system_error(cleanup_error, "Removing an incomplete SQLCipher migration output");
    }

    // Create the destination explicitly before ATTACH. Some SQLite/SQLCipher
    // builds cannot create an attached database through a read-only source
    // connection even though they can open and populate an existing empty file.
    sqlite3* raw_destination = nullptr;
    const int destination_result = sqlite3_open_v2(
        temporary.string().c_str(), &raw_destination,
        SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nullptr);
    if (destination_result != SQLITE_OK) {
        const std::string detail = raw_destination
            ? sqlite3_errmsg(raw_destination) : "Could not allocate the migration output connection.";
        if (raw_destination) sqlite3_close_v2(raw_destination);
        throw std::runtime_error("Could not create the SQLCipher migration output: " + detail);
    }
    if (sqlite3_close_v2(raw_destination) != SQLITE_OK) {
        throw std::runtime_error("Could not close the empty SQLCipher migration output.");
    }

    sqlite3* raw_source = nullptr;
    if (sqlite3_open_v2(path.string().c_str(), &raw_source, SQLITE_OPEN_READWRITE, nullptr) != SQLITE_OK) {
        if (raw_source) sqlite3_close_v2(raw_source);
        throw std::runtime_error("Could not open the existing plaintext SQLite database.");
    }
    std::unique_ptr<sqlite3, decltype(&sqlite3_close_v2)> source(raw_source, sqlite3_close_v2);
    sqlite3_busy_timeout(source.get(), 5000);

    try {
        Statement checkpoint(source.get(), "PRAGMA wal_checkpoint(TRUNCATE);");
        if (checkpoint.step_row()) {
            const auto busy = checkpoint.integer(0);
            const auto log_frames = checkpoint.integer(1);
            const auto checkpointed = checkpoint.integer(2);
            if (busy != 0 || (log_frames >= 0 && checkpointed < log_frames)) {
                throw std::runtime_error("Could not fully checkpoint the plaintext database WAL before encryption.");
            }
        }
        checkpoint.finish();
        Statement journal(source.get(), "PRAGMA journal_mode = DELETE;");
        if (!journal.step_row() || journal.text(0) != "delete") {
            throw std::runtime_error("Could not switch the plaintext database to DELETE journaling.");
        }
        journal.finish();
        Statement version_query(source.get(), "PRAGMA user_version;");
        if (!version_query.step_row()) throw std::runtime_error("Could not read the plaintext schema version.");
        const auto source_version = version_query.integer(0);
        version_query.finish();

        const WipeString attach_sql("ATTACH DATABASE ?1 AS encrypted KEY \"x'" + key_hex + "'\";");
        Statement attach(source.get(), attach_sql.get().c_str());
        attach.bind_text(1, temporary.string());
        attach.step_done();
        attach.finish();
        exec(source.get(), "SELECT sqlcipher_export('encrypted');");
        exec(source.get(), ("PRAGMA encrypted.user_version = " + std::to_string(source_version) + ";").c_str());
        exec(source.get(), "DETACH DATABASE encrypted;");
        source.reset();

        sqlite3* raw_encrypted = nullptr;
        if (sqlite3_open_v2(temporary.string().c_str(), &raw_encrypted, SQLITE_OPEN_READWRITE, nullptr) != SQLITE_OK) {
            if (raw_encrypted) sqlite3_close_v2(raw_encrypted);
            throw std::runtime_error("Could not reopen the encrypted migration output.");
        }
        std::unique_ptr<sqlite3, decltype(&sqlite3_close_v2)> encrypted(raw_encrypted, sqlite3_close_v2);
        apply_key(encrypted.get(), key_hex);
        Statement cipher_check(encrypted.get(), "PRAGMA cipher_integrity_check;");
        if (cipher_check.step_row()) {
            throw std::runtime_error("SQLCipher migration failed page-integrity verification.");
        }
        Statement integrity(encrypted.get(), "PRAGMA integrity_check;");
        if (!integrity.step_row() || integrity.text(0) != "ok") {
            throw std::runtime_error("SQLCipher migration failed SQLite integrity verification.");
        }
        Statement migrated_version(encrypted.get(), "PRAGMA user_version;");
        if (!migrated_version.step_row() || migrated_version.integer(0) != source_version) {
            throw std::runtime_error("SQLCipher migration did not preserve the schema version.");
        }
        cipher_check.finish();
        integrity.finish();
        migrated_version.finish();
        encrypted.reset();

        remove_sidecars(path);
        std::filesystem::rename(temporary, path);
    } catch (...) {
        source.reset();
        std::error_code ignored;
        std::filesystem::remove(temporary, ignored);
        remove_sidecars(temporary);
        throw;
    }
}

void migrate_schema(sqlite3* db) {
    constexpr int latest_schema_version = 2;
    Statement version_query(db, "PRAGMA user_version;");
    if (!version_query.step_row()) throw std::runtime_error("Could not read database schema version.");
    const int version = version_query.integer(0);
    version_query.finish();
    if (version > latest_schema_version) {
        throw std::runtime_error("Database schema is newer than this version of Miora supports.");
    }

    if (version < 1) {
        Statement legacy(db,
            "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type='table' AND name='period_starts');");
        if (!legacy.step_row()) throw std::runtime_error("Could not inspect legacy period table.");
        const bool has_legacy_period_table = legacy.integer(0) != 0;
        legacy.finish();

        Transaction transaction(db);
        exec(db, R"SQL(
CREATE TABLE periods (
    id INTEGER PRIMARY KEY,
    start_date TEXT NOT NULL UNIQUE,
    end_date TEXT,
    flow_intensity INTEGER CHECK (flow_intensity BETWEEN 1 AND 3),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX idx_periods_start_date ON periods(start_date);
CREATE TABLE daily_checkins (
    id INTEGER PRIMARY KEY,
    checkin_date TEXT NOT NULL UNIQUE,
    mood_score INTEGER NOT NULL CHECK (mood_score BETWEEN 1 AND 5),
    energy_score INTEGER NOT NULL CHECK (energy_score BETWEEN 1 AND 5),
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE symptoms (
    checkin_id INTEGER NOT NULL REFERENCES daily_checkins(id) ON DELETE CASCADE,
    symptom_code TEXT NOT NULL,
    severity INTEGER NOT NULL CHECK (severity BETWEEN 1 AND 3),
    PRIMARY KEY (checkin_id, symptom_code)
);
)SQL");
        if (has_legacy_period_table) {
            exec(db, "INSERT OR IGNORE INTO periods (start_date) SELECT start_date FROM period_starts; DROP TABLE period_starts;");
        }
        exec(db, "PRAGMA user_version = 1;");
        transaction.commit();
    }

    if (version < 2) {
        Transaction transaction(db);
        exec(db, R"SQL(
ALTER TABLE periods ADD COLUMN last_bleeding_observation TEXT;
ALTER TABLE periods ADD COLUMN bleeding_end_confirmed INTEGER NOT NULL DEFAULT 0 CHECK (bleeding_end_confirmed IN (0, 1));
UPDATE periods SET last_bleeding_observation = end_date, bleeding_end_confirmed = 1 WHERE end_date IS NOT NULL;
PRAGMA user_version = 2;
)SQL");
        transaction.commit();
    }
}

void ensure_period_start_allowed(sqlite3* db, const Date& start) {
    Statement query(db, R"SQL(
SELECT EXISTS(
    SELECT 1 FROM periods
    WHERE start_date < ?1
      AND ((end_date IS NOT NULL AND end_date >= ?1)
        OR (last_bleeding_observation IS NOT NULL AND last_bleeding_observation >= ?1))
);)SQL");
    query.bind_text(1, start.to_string());
    if (!query.step_row()) throw std::runtime_error("Could not validate overlapping periods.");
    if (query.integer(0) != 0) throw std::runtime_error("The new period start overlaps a previously recorded bleeding interval.");
}

void set_period_end_in_transaction(sqlite3* db, const Date& start, const Date& end) {
    if (end < start) throw std::runtime_error("The last bleeding day must be on or after the first day.");
    Statement previous(db, "SELECT last_bleeding_observation FROM periods WHERE start_date = ?1;");
    previous.bind_text(1, start.to_string());
    if (!previous.step_row()) throw std::runtime_error("The period start date could not be found.");
    const auto previous_observation = optional_date(previous, 0);
    previous.finish();
    if (previous_observation && end < *previous_observation) {
        throw std::runtime_error("The last bleeding day cannot be earlier than a previously recorded bleeding observation.");
    }

    Statement next(db, "SELECT MIN(start_date) FROM periods WHERE start_date > ?1;");
    next.bind_text(1, start.to_string());
    std::optional<Date> next_start;
    if (next.step_row()) next_start = optional_date(next, 0);
    next.finish();
    if (next_start && end >= *next_start) {
        throw std::runtime_error("The last bleeding day must be before the next recorded period start.");
    }

    Statement update(db, R"SQL(
UPDATE periods
SET end_date = ?1, last_bleeding_observation = ?1, bleeding_end_confirmed = 1
WHERE start_date = ?2;
)SQL");
    update.bind_text(1, end.to_string());
    update.bind_text(2, start.to_string());
    update.step_done();
    if (sqlite3_changes(db) == 0) throw std::runtime_error("The period start date could not be found.");
}

} // namespace

Database::Database(Database&& other) noexcept : connection_(std::exchange(other.connection_, nullptr)) {}

Database& Database::operator=(Database&& other) noexcept {
    if (this != &other) {
        if (connection_) sqlite3_close_v2(connection_);
        connection_ = std::exchange(other.connection_, nullptr);
    }
    return *this;
}

Database::~Database() {
    if (connection_) sqlite3_close_v2(connection_);
}

Database Database::open(const std::string& database_path, std::span<const std::uint8_t> key) {
    std::lock_guard lock(database_open_mutex);
    validate_key(key);
    if (database_path.empty()) {
        throw std::invalid_argument("The database path cannot be empty.");
    }
    const std::filesystem::path path(database_path);
    if (path.has_parent_path()) std::filesystem::create_directories(path.parent_path());
    const WipeString key_encoded(hex_key(key));

    if (is_plaintext_sqlite(path)) migrate_plaintext_database(path, key_encoded.get());

    sqlite3* db = nullptr;
    const int open_result = sqlite3_open_v2(path.string().c_str(), &db,
        SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nullptr);
    if (open_result != SQLITE_OK) {
        const std::string detail = db ? sqlite3_errmsg(db) : "Could not allocate SQLite connection.";
        if (db) sqlite3_close_v2(db);
        throw std::runtime_error("Opening SQLCipher database: " + detail);
    }
    sqlite3_busy_timeout(db, 5000);
    try {
        apply_key(db, key_encoded.get());
        exec(db, "PRAGMA cipher_memory_security = ON; PRAGMA foreign_keys = ON; PRAGMA journal_mode = WAL; PRAGMA synchronous = FULL;");
        migrate_schema(db);
        return Database(db);
    } catch (...) {
        sqlite3_close_v2(db);
        throw;
    }
}

Repository::Repository(std::string path, std::span<const std::uint8_t> key)
    : database_(Database::open(path, key)) {}

bool Repository::add_period_start(const Date& date) {
    return add_period_start_with_end(date, std::nullopt);
}

bool Repository::add_period_start_with_end(const Date& start, std::optional<Date> end) {
    if (end && *end < start) throw std::runtime_error("The last bleeding day must be on or after the first day.");
    auto* db = database_.handle();
    Transaction transaction(db);
    ensure_period_start_allowed(db, start);
    Statement insert(db, "INSERT OR IGNORE INTO periods (start_date) VALUES (?1);");
    insert.bind_text(1, start.to_string());
    insert.step_done();
    const bool inserted = sqlite3_changes(db) == 1;
    if (end) set_period_end_in_transaction(db, start, *end);
    transaction.commit();
    return inserted;
}

void Repository::set_period_end(const Date& start, const Date& end) {
    auto* db = database_.handle();
    Transaction transaction(db);
    set_period_end_in_transaction(db, start, end);
    transaction.commit();
}

void Repository::report_bleeding_status(
    const Date& start, const Date& observation_date, bool still_bleeding,
    std::optional<Date> last_bleeding_date) {
    if (observation_date < start) throw std::runtime_error("The observation date cannot be before the period start.");
    auto* db = database_.handle();
    Transaction transaction(db);

    Statement previous(db, "SELECT last_bleeding_observation, bleeding_end_confirmed FROM periods WHERE start_date = ?1;");
    previous.bind_text(1, start.to_string());
    if (!previous.step_row()) throw std::runtime_error("The period start date could not be found.");
    const auto previous_observation = optional_date(previous, 0);
    const bool end_confirmed = previous.boolean(1);
    previous.finish();
    if (end_confirmed) throw std::runtime_error("This period has already been marked as finished.");
    if (previous_observation && observation_date < *previous_observation) {
        throw std::runtime_error("The bleeding observation date cannot move backwards.");
    }

    Statement next(db, "SELECT MIN(start_date) FROM periods WHERE start_date > ?1;");
    next.bind_text(1, start.to_string());
    std::optional<Date> next_start;
    if (next.step_row()) next_start = optional_date(next, 0);
    next.finish();
    if (next_start && observation_date >= *next_start) {
        throw std::runtime_error("The bleeding observation must be before the next recorded period start.");
    }

    Date last_date = observation_date;
    bool confirmed = false;
    if (!still_bleeding) {
        if (!last_bleeding_date) throw std::runtime_error("Select the last day you were bleeding.");
        if (*last_bleeding_date < start || *last_bleeding_date > observation_date) {
            throw std::runtime_error("The last bleeding day must be between the period start and today's check.");
        }
        if (previous_observation && *last_bleeding_date < *previous_observation) {
            throw std::runtime_error("The last bleeding day cannot be earlier than a previously recorded bleeding observation.");
        }
        last_date = *last_bleeding_date;
        confirmed = true;
    }

    Statement update(db, R"SQL(
UPDATE periods
SET end_date = ?1, last_bleeding_observation = ?2, bleeding_end_confirmed = ?3
WHERE start_date = ?4;
)SQL");
    update.bind_text(1, last_date.to_string());
    update.bind_text(2, observation_date.to_string());
    update.bind_bool(3, confirmed);
    update.bind_text(4, start.to_string());
    update.step_done();
    if (sqlite3_changes(db) == 0) throw std::runtime_error("The period start date could not be found.");
    transaction.commit();
}

std::optional<PeriodBleedingRecord> Repository::latest_period_bleeding_record() const {
    Statement query(database_.handle(), R"SQL(
SELECT start_date, end_date, last_bleeding_observation, bleeding_end_confirmed
FROM periods ORDER BY start_date DESC LIMIT 1;
)SQL");
    if (!query.step_row()) return std::nullopt;
    return PeriodBleedingRecord{
        Date::parse(query.text(0)), optional_date(query, 1), optional_date(query, 2), query.boolean(3)
    };
}

std::vector<std::uint32_t> Repository::confirmed_bleeding_durations() const {
    Statement query(database_.handle(), R"SQL(
SELECT start_date, end_date FROM periods
WHERE end_date IS NOT NULL AND bleeding_end_confirmed = 1
ORDER BY start_date ASC;
)SQL");
    std::vector<std::uint32_t> result;
    while (query.step_row()) {
        const auto start = Date::parse(query.text(0));
        const auto end = Date::parse(query.text(1));
        const auto days = start.days_until(end);
        if (days >= 0 && days < 14) result.push_back(static_cast<std::uint32_t>(days + 1));
    }
    return result;
}

std::vector<Date> Repository::period_start_dates() const {
    Statement query(database_.handle(), "SELECT start_date FROM periods ORDER BY start_date ASC;");
    std::vector<Date> result;
    while (query.step_row()) result.push_back(Date::parse(query.text(0)));
    return result;
}

std::optional<Date> Repository::latest_period_start() const {
    Statement query(database_.handle(), "SELECT start_date FROM periods ORDER BY start_date DESC LIMIT 1;");
    if (!query.step_row()) return std::nullopt;
    return Date::parse(query.text(0));
}

void Repository::save_daily_checkin(
    const Date& date, std::int32_t mood_score, std::int32_t energy_score,
    const std::vector<SymptomEntry>& symptoms) {
    if (mood_score < 1 || mood_score > 5 || energy_score < 1 || energy_score > 5) {
        throw std::runtime_error("Mood and energy scores must be between 1 and 5.");
    }
    if (symptoms.size() > 5U) throw std::runtime_error("A check-in cannot contain more than five symptoms.");
    std::set<SymptomCode> seen;
    for (const auto& symptom : symptoms) {
        if (symptom_key(symptom.code).empty()) {
            throw std::runtime_error("A check-in contains an unknown symptom code.");
        }
        const auto severity = static_cast<std::int32_t>(symptom.severity);
        if (severity < 1 || severity > 3) {
            throw std::runtime_error("A check-in contains an invalid symptom severity.");
        }
        if (!seen.insert(symptom.code).second) {
            throw std::runtime_error("A check-in contains a duplicate symptom.");
        }
    }

    auto* db = database_.handle();
    Transaction transaction(db);
    Statement upsert(db, R"SQL(
INSERT INTO daily_checkins (checkin_date, mood_score, energy_score)
VALUES (?1, ?2, ?3)
ON CONFLICT(checkin_date) DO UPDATE SET mood_score = excluded.mood_score, energy_score = excluded.energy_score;
)SQL");
    upsert.bind_text(1, date.to_string());
    upsert.bind_int(2, mood_score);
    upsert.bind_int(3, energy_score);
    upsert.step_done();

    Statement id_query(db, "SELECT id FROM daily_checkins WHERE checkin_date = ?1;");
    id_query.bind_text(1, date.to_string());
    if (!id_query.step_row()) throw std::runtime_error("Could not retrieve the saved check-in.");
    const auto checkin_id = id_query.integer64(0);
    id_query.finish();

    Statement remove(db, "DELETE FROM symptoms WHERE checkin_id = ?1;");
    remove.bind_int64(1, checkin_id);
    remove.step_done();
    for (const auto& symptom : symptoms) {
        Statement insert(db, "INSERT INTO symptoms (checkin_id, symptom_code, severity) VALUES (?1, ?2, ?3);");
        insert.bind_int64(1, checkin_id);
        insert.bind_text(2, std::string(symptom_key(symptom.code)));
        insert.bind_int(3, static_cast<std::int32_t>(symptom.severity));
        insert.step_done();
    }
    transaction.commit();
}

std::vector<Date> Repository::daily_checkin_dates() const {
    Statement query(database_.handle(), "SELECT checkin_date FROM daily_checkins ORDER BY checkin_date ASC;");
    std::vector<Date> result;
    while (query.step_row()) result.push_back(Date::parse(query.text(0)));
    return result;
}

std::optional<DailyCheckinRecord> Repository::daily_checkin(const Date& date) const {
    Statement checkin(database_.handle(), "SELECT id, mood_score, energy_score FROM daily_checkins WHERE checkin_date = ?1;");
    checkin.bind_text(1, date.to_string());
    if (!checkin.step_row()) return std::nullopt;
    DailyCheckinRecord result{checkin.integer(1), checkin.integer(2), {}};
    const auto checkin_id = checkin.integer64(0);

    Statement symptoms(database_.handle(), "SELECT symptom_code, severity FROM symptoms WHERE checkin_id = ?1;");
    symptoms.bind_int64(1, checkin_id);
    while (symptoms.step_row()) {
        const auto code = parse_symptom_code(symptoms.text(0));
        const auto severity = symptoms.integer(1);
        if (!code) throw std::runtime_error("Unknown symptom code in database.");
        if (severity < 1 || severity > 3) throw std::runtime_error("Invalid symptom severity in database.");
        result.symptoms.push_back({*code, static_cast<Severity>(severity)});
    }
    return result;
}

DailySymptomHistory Repository::daily_checkins_with_symptoms() const {
    Statement query(database_.handle(), R"SQL(
SELECT c.checkin_date, s.symptom_code
FROM daily_checkins AS c
LEFT JOIN symptoms AS s ON s.checkin_id = c.id
ORDER BY c.checkin_date ASC;
)SQL");
    std::map<Date, std::vector<SymptomCode>> grouped;
    while (query.step_row()) {
        const auto date = Date::parse(query.text(0));
        auto& entries = grouped[date];
        if (sqlite3_column_type(query.get(), 1) != SQLITE_NULL) {
            const auto code = parse_symptom_code(query.text(1));
            if (!code) throw std::runtime_error("Unknown symptom code in database.");
            entries.push_back(*code);
        }
    }
    DailySymptomHistory result;
    result.reserve(grouped.size());
    for (auto& [date, symptoms] : grouped) result.emplace_back(date, std::move(symptoms));
    return result;
}

std::pair<std::vector<PeriodBackupRecord>, std::vector<DailyCheckinBackupRecord>>
Repository::export_backup_snapshot() const {
    auto* db = database_.handle();
    Transaction transaction(db);
    std::vector<PeriodBackupRecord> periods;
    {
        Statement query(db, R"SQL(
SELECT start_date, end_date, flow_intensity, last_bleeding_observation, bleeding_end_confirmed
FROM periods ORDER BY start_date ASC;
)SQL");
        while (query.step_row()) {
            periods.push_back({
                Date::parse(query.text(0)), optional_date(query, 1), query.optional_integer(2),
                optional_date(query, 3), query.boolean(4)
            });
        }
    }

    std::vector<DailyCheckinBackupRecord> checkins;
    for (const auto& date : daily_checkin_dates()) {
        const auto record = daily_checkin(date);
        if (!record) throw std::runtime_error("A daily check-in disappeared during backup export.");
        checkins.push_back({date, record->mood_score, record->energy_score, record->symptoms});
    }
    transaction.commit();
    return {std::move(periods), std::move(checkins)};
}

void Repository::restore_backup_snapshot(
    const std::vector<PeriodBackupRecord>& periods,
    const std::vector<DailyCheckinBackupRecord>& checkins) {
    if (periods.size() > 10000U || checkins.size() > 100000U) {
        throw std::runtime_error("The backup contains more records than Miora supports.");
    }
    auto ordered = periods;
    std::sort(ordered.begin(), ordered.end(), [](const auto& a, const auto& b) { return a.start_date < b.start_date; });
    std::set<Date> period_dates;
    for (const auto& record : ordered) {
        if (!period_dates.insert(record.start_date).second) throw std::runtime_error("The backup contains duplicate period start dates.");
        if (record.end_date && *record.end_date < record.start_date) throw std::runtime_error("A backup period ends before it starts.");
        if (record.last_observation && *record.last_observation < record.start_date) throw std::runtime_error("A backup bleeding observation precedes its period start.");
        if (record.end_date && record.last_observation && *record.last_observation < *record.end_date) throw std::runtime_error("A backup bleeding observation precedes its recorded end date.");
        if (record.flow_intensity && (*record.flow_intensity < 1 || *record.flow_intensity > 3)) throw std::runtime_error("A backup period has an invalid flow intensity.");
        if (record.end_confirmed && (!record.end_date || !record.last_observation)) throw std::runtime_error("A confirmed backup period is missing its end or observation date.");
    }
    for (std::size_t index = 1; index < ordered.size(); ++index) {
        const auto& previous = ordered[index - 1U];
        const auto& next = ordered[index];
        if ((previous.end_date && *previous.end_date >= next.start_date) ||
            (previous.last_observation && *previous.last_observation >= next.start_date)) {
            throw std::runtime_error("The backup contains overlapping period or bleeding records.");
        }
    }

    std::set<Date> checkin_dates;
    for (const auto& record : checkins) {
        if (!checkin_dates.insert(record.date).second) throw std::runtime_error("The backup contains duplicate daily check-in dates.");
        if (record.mood_score < 1 || record.mood_score > 5 || record.energy_score < 1 || record.energy_score > 5) {
            throw std::runtime_error("A backup check-in has an invalid mood or energy score.");
        }
        if (record.symptoms.size() > 5U) throw std::runtime_error("A backup check-in contains too many symptoms.");
        std::set<SymptomCode> symptom_codes;
        for (const auto& symptom : record.symptoms) {
            if (symptom_key(symptom.code).empty()) {
                throw std::runtime_error("A backup check-in contains an unknown symptom code.");
            }
            const auto severity = static_cast<std::int32_t>(symptom.severity);
            if (severity < 1 || severity > 3) {
                throw std::runtime_error("A backup check-in contains an invalid symptom severity.");
            }
            if (!symptom_codes.insert(symptom.code).second) {
                throw std::runtime_error("A backup check-in contains a duplicate symptom.");
            }
        }
    }

    auto* db = database_.handle();
    Transaction transaction(db);
    exec(db, "DELETE FROM symptoms; DELETE FROM daily_checkins; DELETE FROM periods;");
    for (const auto& record : ordered) {
        Statement insert(db, R"SQL(
INSERT INTO periods (start_date, end_date, flow_intensity, last_bleeding_observation, bleeding_end_confirmed)
VALUES (?1, ?2, ?3, ?4, ?5);
)SQL");
        insert.bind_text(1, record.start_date.to_string());
        bind_optional_date(insert, 2, record.end_date);
        if (record.flow_intensity) insert.bind_int(3, *record.flow_intensity); else insert.bind_null(3);
        bind_optional_date(insert, 4, record.last_observation);
        insert.bind_bool(5, record.end_confirmed);
        insert.step_done();
    }
    for (const auto& record : checkins) {
        Statement insert(db, "INSERT INTO daily_checkins (checkin_date, mood_score, energy_score) VALUES (?1, ?2, ?3);");
        insert.bind_text(1, record.date.to_string());
        insert.bind_int(2, record.mood_score);
        insert.bind_int(3, record.energy_score);
        insert.step_done();
        const auto checkin_id = sqlite3_last_insert_rowid(db);
        for (const auto& symptom : record.symptoms) {
            Statement symptom_insert(db, "INSERT INTO symptoms (checkin_id, symptom_code, severity) VALUES (?1, ?2, ?3);");
            symptom_insert.bind_int64(1, checkin_id);
            symptom_insert.bind_text(2, std::string(symptom_key(symptom.code)));
            symptom_insert.bind_int(3, static_cast<std::int32_t>(symptom.severity));
            symptom_insert.step_done();
        }
    }
    transaction.commit();
}

std::size_t Repository::daily_checkin_count() const {
    Statement query(database_.handle(), "SELECT COUNT(*) FROM daily_checkins;");
    if (!query.step_row()) throw std::runtime_error("Could not count daily check-ins.");
    return static_cast<std::size_t>(query.integer64(0));
}

} // namespace miora
