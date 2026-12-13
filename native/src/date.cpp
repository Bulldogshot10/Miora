#include "miora/date.hpp"

#include <charconv>
#include <cstdio>
#include <stdexcept>

namespace miora {
namespace {

bool valid_date(const std::chrono::year_month_day& value) noexcept {
    return value.ok();
}

std::chrono::year_month_day make_date(int year, unsigned month, unsigned day) {
    if (year < 1 || year > 9999) {
        throw std::invalid_argument("Year is outside the supported range.");
    }
    return {
        std::chrono::year{year},
        std::chrono::month{month},
        std::chrono::day{day}
    };
}

int parse_integer(std::string_view text, const char* field) {
    int value = 0;
    const auto [end, error] = std::from_chars(text.data(), text.data() + text.size(), value);
    if (error != std::errc{} || end != text.data() + text.size()) {
        throw std::invalid_argument(std::string("Invalid ISO date ") + field + ".");
    }
    return value;
}

} // namespace

Date::Date(int year, unsigned month, unsigned day)
    : value_(make_date(year, month, day)) {
    if (!valid_date(value_)) {
        throw std::invalid_argument("Invalid calendar date.");
    }
}

Date Date::parse(std::string_view iso_date) {
    if (iso_date.size() != 10 || iso_date[4] != '-' || iso_date[7] != '-') {
        throw std::invalid_argument("Date must use YYYY-MM-DD format.");
    }
    const int parsed_year = parse_integer(iso_date.substr(0, 4), "year");
    const int parsed_month = parse_integer(iso_date.substr(5, 2), "month");
    const int parsed_day = parse_integer(iso_date.substr(8, 2), "day");
    if (parsed_year < 1 || parsed_year > 9999 || parsed_month < 1 || parsed_month > 12 ||
        parsed_day < 1 || parsed_day > 31) {
        throw std::invalid_argument("Date is outside the supported range.");
    }
    return Date(parsed_year, static_cast<unsigned>(parsed_month), static_cast<unsigned>(parsed_day));
}

std::string Date::to_string() const {
    char buffer[11]{};
    const int written = std::snprintf(
        buffer, sizeof(buffer), "%04d-%02u-%02u",
        year(), month(), day());
    if (written != 10) {
        throw std::runtime_error("Could not format calendar date.");
    }
    return std::string(buffer, 10);
}

Date Date::add_days(std::int64_t days) const {
    using namespace std::chrono;
    const auto current = sys_days{value_};
    const auto minimum = sys_days{std::chrono::year{1}/std::chrono::month{1}/std::chrono::day{1}};
    const auto maximum = sys_days{std::chrono::year{9999}/std::chrono::month{12}/std::chrono::day{31}};
    const auto current_count = current.time_since_epoch().count();
    const auto minimum_count = minimum.time_since_epoch().count();
    const auto maximum_count = maximum.time_since_epoch().count();

    // Check bounds before adding so an extreme int64_t offset cannot overflow
    // the chrono duration representation.
    if (days < minimum_count - current_count || days > maximum_count - current_count) {
        throw std::out_of_range("Date arithmetic exceeded the supported calendar range.");
    }

    const auto updated = current + std::chrono::days{days};
    const year_month_day result{updated};
    if (!result.ok()) {
        throw std::out_of_range("Date arithmetic exceeded the supported calendar range.");
    }
    return Date{static_cast<int>(result.year()), static_cast<unsigned>(result.month()),
                static_cast<unsigned>(result.day())};
}

std::int64_t Date::days_until(const Date& other) const noexcept {
    const auto left = std::chrono::sys_days{value_};
    const auto right = std::chrono::sys_days{other.value_};
    return (right - left).count();
}

int Date::year() const noexcept { return static_cast<int>(value_.year()); }
unsigned Date::month() const noexcept { return static_cast<unsigned>(value_.month()); }
unsigned Date::day() const noexcept { return static_cast<unsigned>(value_.day()); }

std::strong_ordering operator<=>(const Date& left, const Date& right) noexcept {
    const auto left_days = std::chrono::sys_days{left.value_};
    const auto right_days = std::chrono::sys_days{right.value_};
    if (left_days < right_days) return std::strong_ordering::less;
    if (left_days > right_days) return std::strong_ordering::greater;
    return std::strong_ordering::equal;
}

} // namespace miora
