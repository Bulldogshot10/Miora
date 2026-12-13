#include "miora/application.hpp"
#include "miora/domain.hpp"
#include "miora/storage.hpp"

#include <jni.h>

#include <algorithm>
#include <charconv>
#include <cstdint>
#include <stdexcept>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace {
class JavaString final {
public:
    JavaString(JNIEnv* env, jstring value) : env_(env), value_(value) {
        if (!value_) throw std::invalid_argument("A required widget string is missing.");
        chars_ = env_->GetStringUTFChars(value_, nullptr);
        if (!chars_) throw std::runtime_error("Could not read a widget string.");
    }
    JavaString(const JavaString&) = delete;
    JavaString& operator=(const JavaString&) = delete;
    ~JavaString() { if (chars_) env_->ReleaseStringUTFChars(value_, chars_); }
    [[nodiscard]] std::string str() const { return std::string(chars_); }
private:
    JNIEnv* env_{};
    jstring value_{};
    const char* chars_{};
};

class KeyBuffer final {
public:
    explicit KeyBuffer(std::vector<std::uint8_t> bytes) : bytes_(std::move(bytes)) {}
    KeyBuffer(const KeyBuffer&) = delete;
    KeyBuffer& operator=(const KeyBuffer&) = delete;
    ~KeyBuffer() { std::fill(bytes_.begin(), bytes_.end(), 0U); }
    [[nodiscard]] std::span<const std::uint8_t> bytes() const noexcept { return bytes_; }
private:
    std::vector<std::uint8_t> bytes_;
};

KeyBuffer read_database_key(JNIEnv* env, jbyteArray java_key) {
    if (!java_key) throw std::invalid_argument("The widget database key is missing.");
    const jsize length = env->GetArrayLength(java_key);
    if (length != 32) throw std::invalid_argument("The widget database key must contain 32 bytes.");
    std::vector<std::uint8_t> bytes(32U);
    env->GetByteArrayRegion(java_key, 0, length, reinterpret_cast<jbyte*>(bytes.data()));
    if (env->ExceptionCheck()) {
        std::fill(bytes.begin(), bytes.end(), 0U);
        throw std::runtime_error("Could not read the widget database key.");
    }
    return KeyBuffer(std::move(bytes));
}

std::vector<miora::SymptomEntry> parse_symptoms(std::string_view encoded) {
    std::vector<miora::SymptomEntry> result;
    if (encoded.empty()) return result;
    std::size_t start = 0;
    while (start < encoded.size()) {
        const auto comma = encoded.find(',', start);
        const auto item = encoded.substr(
            start, comma == std::string_view::npos ? encoded.size() - start : comma - start);
        const auto colon = item.find(':');
        if (colon == std::string_view::npos || colon == 0U || colon + 1U >= item.size())
            throw std::invalid_argument("The widget symptom list is malformed.");
        const auto code = miora::parse_symptom_code(item.substr(0, colon));
        if (!code) throw std::invalid_argument("The widget contains an unknown symptom.");
        const auto severity_text = item.substr(colon + 1U);
        int severity = 0;
        const auto [end, error] = std::from_chars(
            severity_text.data(), severity_text.data() + severity_text.size(), severity);
        if (error != std::errc{} || end != severity_text.data() + severity_text.size() ||
            severity < 1 || severity > 3)
            throw std::invalid_argument("Widget symptom severity must be between 1 and 3.");
        if (std::find_if(result.begin(), result.end(),
                [code](const auto& entry) { return entry.code == *code; }) != result.end())
            throw std::invalid_argument("The widget contains a duplicate symptom.");
        result.push_back({*code, static_cast<miora::Severity>(severity)});
        if (comma == std::string_view::npos) break;
        start = comma + 1U;
        if (start >= encoded.size())
            throw std::invalid_argument("The widget symptom list has a trailing separator.");
    }
    return result;
}

std::string encode_symptoms(const std::vector<miora::SymptomEntry>& symptoms) {
    std::vector<std::pair<std::string_view, int>> ordered;
    ordered.reserve(symptoms.size());
    for (const auto& entry : symptoms)
        ordered.emplace_back(miora::symptom_key(entry.code), static_cast<int>(entry.severity));
    std::sort(ordered.begin(), ordered.end(), [](const auto& left, const auto& right) {
        return left.first < right.first;
    });
    std::string result;
    for (const auto& [code, severity] : ordered) {
        if (!result.empty()) result.push_back(',');
        result.append(code);
        result.push_back(':');
        result.append(std::to_string(severity));
    }
    return result;
}

jstring make_java_string(JNIEnv* env, const std::string& value) {
    return env->NewStringUTF(value.c_str());
}

void throw_java_exception(JNIEnv* env, const char* message) noexcept {
    if (env->ExceptionCheck()) return;
    jclass exception = env->FindClass("java/lang/IllegalStateException");
    if (exception) env->ThrowNew(exception, message);
}
} // namespace

extern "C" JNIEXPORT jstring JNICALL
Java_com_bulldogshot10_miora_MioraWidgetNative_getDailyCheckin(
    JNIEnv* env, jclass, jstring database_path, jbyteArray database_key,
    jstring iso_date, jstring today_iso_date) {
    try {
        const auto path = JavaString(env, database_path).str();
        const auto date = miora::Date::parse(JavaString(env, iso_date).str());
        const auto today = miora::Date::parse(JavaString(env, today_iso_date).str());
        const auto key = read_database_key(env, database_key);
        if (date != today) throw std::invalid_argument("The widget can only read today's check-in.");
        miora::Repository repository(path, key.bytes());
        miora::ApplicationService service(repository);
        const auto record = service.get_daily_checkin(date, today);
        if (!record) return nullptr;
        const std::string encoded = std::to_string(record->mood_score) + "|" +
            std::to_string(record->energy_score) + "|" + encode_symptoms(record->symptoms);
        return make_java_string(env, encoded);
    } catch (const std::exception& error) {
        throw_java_exception(env, error.what());
        return nullptr;
    } catch (...) {
        throw_java_exception(env, "Unknown native widget database error.");
        return nullptr;
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_bulldogshot10_miora_MioraWidgetNative_saveDailyCheckin(
    JNIEnv* env, jclass, jstring database_path, jbyteArray database_key,
    jstring iso_date, jstring today_iso_date, jint mood, jint energy,
    jstring encoded_symptoms) {
    try {
        const auto path = JavaString(env, database_path).str();
        const auto date = miora::Date::parse(JavaString(env, iso_date).str());
        const auto today = miora::Date::parse(JavaString(env, today_iso_date).str());
        const auto symptoms = parse_symptoms(JavaString(env, encoded_symptoms).str());
        const auto key = read_database_key(env, database_key);
        if (date != today) throw std::invalid_argument("The widget can only save today's check-in.");
        miora::Repository repository(path, key.bytes());
        miora::ApplicationService service(repository);
        static_cast<void>(service.save_daily_checkin(date, mood, energy, symptoms, today));
    } catch (const std::exception& error) {
        throw_java_exception(env, error.what());
    } catch (...) {
        throw_java_exception(env, "Unknown native widget database error.");
    }
}
