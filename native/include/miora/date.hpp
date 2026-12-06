#pragma once

#include <chrono>
#include <compare>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

namespace miora {

class Date final {
public:
    Date(int year, unsigned month, unsigned day);

    [[nodiscard]] static Date parse(std::string_view iso_date);
    [[nodiscard]] std::string to_string() const;
    [[nodiscard]] Date add_days(std::int64_t days) const;
    [[nodiscard]] std::int64_t days_until(const Date& other) const noexcept;

    [[nodiscard]] int year() const noexcept;
    [[nodiscard]] unsigned month() const noexcept;
    [[nodiscard]] unsigned day() const noexcept;

    friend bool operator==(const Date&, const Date&) = default;
    friend std::strong_ordering operator<=>(const Date& left, const Date& right) noexcept;

private:
    std::chrono::year_month_day value_;
};

[[nodiscard]] inline std::optional<std::uint32_t> cycle_day(const Date& period_start, const Date& date) {
    const auto days = period_start.days_until(date);
    if (days < 0) return std::nullopt;
    return static_cast<std::uint32_t>(days + 1);
}

[[nodiscard]] inline std::optional<std::uint32_t> cycle_length_days(const Date& previous_start, const Date& next_start) {
    const auto days = previous_start.days_until(next_start);
    if (days <= 0) return std::nullopt;
    return static_cast<std::uint32_t>(days);
}

} // namespace miora
