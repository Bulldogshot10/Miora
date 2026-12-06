#pragma once

#include "miora/date.hpp"

#include <cstddef>
#include <cstdint>
#include <optional>
#include <string_view>

namespace miora {

enum class FlowIntensity : std::int32_t { Light = 1, Medium = 2, Heavy = 3 };
enum class Severity : std::int32_t { Mild = 1, Moderate = 2, Severe = 3 };

enum class SymptomCode {
    Cramps,
    Bloating,
    Headache,
    Fatigue,
    MoodChanges
};

[[nodiscard]] constexpr std::string_view symptom_key(SymptomCode code) noexcept {
    switch (code) {
    case SymptomCode::Cramps: return "cramps";
    case SymptomCode::Bloating: return "bloating";
    case SymptomCode::Headache: return "headache";
    case SymptomCode::Fatigue: return "fatigue";
    case SymptomCode::MoodChanges: return "mood_changes";
    }
    return {};
}

[[nodiscard]] constexpr std::string_view symptom_label(SymptomCode code) noexcept {
    switch (code) {
    case SymptomCode::Cramps: return "Cramps";
    case SymptomCode::Bloating: return "Bloating";
    case SymptomCode::Headache: return "Headache";
    case SymptomCode::Fatigue: return "Fatigue";
    case SymptomCode::MoodChanges: return "Mood changes";
    }
    return {};
}

[[nodiscard]] inline std::optional<SymptomCode> parse_symptom_code(std::string_view value) noexcept {
    if (value == "cramps") return SymptomCode::Cramps;
    if (value == "bloating") return SymptomCode::Bloating;
    if (value == "headache") return SymptomCode::Headache;
    if (value == "fatigue") return SymptomCode::Fatigue;
    if (value == "mood_changes") return SymptomCode::MoodChanges;
    return std::nullopt;
}

struct Period {
    std::int64_t id{};
    Date start_date{2000, 1, 1};
    std::optional<Date> end_date;
    std::optional<FlowIntensity> flow_intensity;
};

struct SymptomEntry {
    SymptomCode code{};
    Severity severity{};
};

enum class PredictionConfidence { Early, Developing, Established };

struct CyclePrediction {
    Date expected_start{2000, 1, 1};
    Date earliest_start{2000, 1, 1};
    Date latest_start{2000, 1, 1};
    std::size_t cycle_intervals_used{};
    PredictionConfidence confidence{PredictionConfidence::Early};
};

} // namespace miora
