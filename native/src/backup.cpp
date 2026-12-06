#include "miora/backup.hpp"

#include <QByteArray>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QJsonValue>

#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/rand.h>

#include <algorithm>
#include <array>
#include <memory>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

namespace miora {
namespace {

constexpr int kdf_iterations = 600000;
constexpr qsizetype maximum_backup_characters = 32000000;
constexpr auto envelope_format = "miora.encrypted-backup";
constexpr auto document_format = "miora-backup-data";
constexpr auto aad = "miora-encrypted-backup:v1";
constexpr int key_size = 32;
constexpr int salt_size = 16;
constexpr int iv_size = 12;
constexpr int tag_size = 16;

[[noreturn]] void invalid_backup(const char* message) {
    throw std::invalid_argument(message);
}

QByteArray strict_base64(const QString& value, const char* message) {
    const QByteArray encoded = value.toLatin1();
    const QByteArray decoded = QByteArray::fromBase64(encoded);
    if (decoded.toBase64() != encoded) invalid_backup(message);
    return decoded;
}

Date json_date(const QJsonValue& value, const char* message) {
    if (!value.isString()) invalid_backup(message);
    try {
        return Date::parse(value.toString().toStdString());
    } catch (...) {
        invalid_backup(message);
    }
}

std::optional<Date> json_optional_date(const QJsonValue& value, const char* message) {
    if (value.isNull()) return std::nullopt;
    return json_date(value, message);
}

void validate_backup_document(const QJsonObject& document) {
    if (document.value(QStringLiteral("format")).toString() != QString::fromLatin1(document_format) ||
        document.value(QStringLiteral("version")).toInt(-1) != 1 ||
        !document.value(QStringLiteral("periods")).isArray() ||
        !document.value(QStringLiteral("checkins")).isArray()) {
        invalid_backup("The decrypted data is not a supported Miora backup.");
    }

    const auto periods = document.value(QStringLiteral("periods")).toArray();
    const auto checkins = document.value(QStringLiteral("checkins")).toArray();
    if (periods.size() > 10000 || checkins.size() > 100000) {
        invalid_backup("The backup contains more records than Miora supports.");
    }

    for (const auto& value : periods) {
        if (!value.isObject()) invalid_backup("The decrypted backup contains an invalid period record.");
        const auto record = value.toObject();
        static_cast<void>(json_date(record.value(QStringLiteral("startDate")), "The decrypted backup contains an invalid period record."));
        static_cast<void>(json_optional_date(record.value(QStringLiteral("endDate")), "The decrypted backup contains an invalid period record."));
        static_cast<void>(json_optional_date(record.value(QStringLiteral("lastObservation")), "The decrypted backup contains an invalid period record."));
        const auto flow = record.value(QStringLiteral("flowIntensity"));
        if (!flow.isNull() && (!flow.isDouble() || flow.toInt(0) < 1 || flow.toInt(0) > 3 ||
                               static_cast<double>(flow.toInt()) != flow.toDouble())) {
            invalid_backup("The decrypted backup contains an invalid period record.");
        }
        if (!record.value(QStringLiteral("endConfirmed")).isBool()) {
            invalid_backup("The decrypted backup contains an invalid period record.");
        }
    }

    const std::set<QString> valid_symptoms{
        "cramps", "bloating", "headache", "fatigue", "mood_changes"
    };
    for (const auto& value : checkins) {
        if (!value.isObject()) invalid_backup("The decrypted backup contains an invalid daily check-in.");
        const auto record = value.toObject();
        static_cast<void>(json_date(record.value(QStringLiteral("date")), "The decrypted backup contains an invalid daily check-in."));
        const auto mood = record.value(QStringLiteral("moodScore"));
        const auto energy = record.value(QStringLiteral("energyScore"));
        if (!mood.isDouble() || mood.toInt(0) < 1 || mood.toInt(0) > 5 ||
            static_cast<double>(mood.toInt()) != mood.toDouble() ||
            !energy.isDouble() || energy.toInt(0) < 1 || energy.toInt(0) > 5 ||
            static_cast<double>(energy.toInt()) != energy.toDouble() ||
            !record.value(QStringLiteral("symptoms")).isArray()) {
            invalid_backup("The decrypted backup contains an invalid daily check-in.");
        }
        const auto symptoms = record.value(QStringLiteral("symptoms")).toArray();
        if (symptoms.size() > 5) invalid_backup("The decrypted backup contains an invalid daily check-in.");
        std::set<QString> seen;
        for (const auto& symptom_value : symptoms) {
            if (!symptom_value.isObject()) invalid_backup("The decrypted backup contains an invalid symptom entry.");
            const auto symptom = symptom_value.toObject();
            const auto code = symptom.value(QStringLiteral("code")).toString();
            const auto severity = symptom.value(QStringLiteral("severity"));
            if (!valid_symptoms.contains(code) || !severity.isDouble() ||
                severity.toInt(0) < 1 || severity.toInt(0) > 3 ||
                static_cast<double>(severity.toInt()) != severity.toDouble() ||
                !seen.insert(code).second) {
                invalid_backup("The decrypted backup contains an invalid symptom entry.");
            }
        }
    }
}

QByteArray derive_key(const QString& passphrase, const QByteArray& salt) {
    QByteArray password = passphrase.toUtf8();
    QByteArray key(key_size, Qt::Uninitialized);
    const int result = PKCS5_PBKDF2_HMAC(
        password.constData(), static_cast<int>(password.size()),
        reinterpret_cast<const unsigned char*>(salt.constData()), static_cast<int>(salt.size()),
        kdf_iterations, EVP_sha256(), static_cast<int>(key.size()),
        reinterpret_cast<unsigned char*>(key.data()));
    OPENSSL_cleanse(password.data(), static_cast<std::size_t>(password.size()));
    if (result != 1) {
        OPENSSL_cleanse(key.data(), static_cast<std::size_t>(key.size()));
        throw std::runtime_error("Could not derive the backup encryption key.");
    }
    return key;
}

void require_passphrase(const QString& passphrase) {
    if (passphrase.size() < 12 || passphrase.size() > 1048576) {
        throw std::invalid_argument("Use a backup passphrase with at least 12 characters.");
    }
}

QByteArray encrypt_gcm(
    const QByteArray& plaintext, const QByteArray& key,
    const QByteArray& iv, const QByteArray& additional_data) {
    using Context = std::unique_ptr<EVP_CIPHER_CTX, decltype(&EVP_CIPHER_CTX_free)>;
    Context context(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
    if (!context) throw std::runtime_error("Could not allocate AES-GCM context.");

    if (EVP_EncryptInit_ex(context.get(), EVP_aes_256_gcm(), nullptr, nullptr, nullptr) != 1 ||
        EVP_CIPHER_CTX_ctrl(context.get(), EVP_CTRL_GCM_SET_IVLEN, static_cast<int>(iv.size()), nullptr) != 1 ||
        EVP_EncryptInit_ex(context.get(), nullptr, nullptr,
            reinterpret_cast<const unsigned char*>(key.constData()),
            reinterpret_cast<const unsigned char*>(iv.constData())) != 1) {
        throw std::runtime_error("Could not initialize AES-256-GCM encryption.");
    }

    int output_length = 0;
    if (EVP_EncryptUpdate(context.get(), nullptr, &output_length,
            reinterpret_cast<const unsigned char*>(additional_data.constData()),
            static_cast<int>(additional_data.size())) != 1) {
        throw std::runtime_error("Could not authenticate the backup header.");
    }

    QByteArray ciphertext(plaintext.size() + EVP_MAX_BLOCK_LENGTH, Qt::Uninitialized);
    int written = 0;
    if (EVP_EncryptUpdate(context.get(),
            reinterpret_cast<unsigned char*>(ciphertext.data()), &written,
            reinterpret_cast<const unsigned char*>(plaintext.constData()),
            static_cast<int>(plaintext.size())) != 1) {
        throw std::runtime_error("Could not encrypt the backup document.");
    }
    int final_written = 0;
    if (EVP_EncryptFinal_ex(context.get(),
            reinterpret_cast<unsigned char*>(ciphertext.data()) + written,
            &final_written) != 1) {
        throw std::runtime_error("Could not finalize backup encryption.");
    }
    ciphertext.resize(written + final_written);

    QByteArray tag(tag_size, Qt::Uninitialized);
    if (EVP_CIPHER_CTX_ctrl(context.get(), EVP_CTRL_GCM_GET_TAG, static_cast<int>(tag.size()), tag.data()) != 1) {
        throw std::runtime_error("Could not finalize the backup authentication tag.");
    }
    ciphertext.append(tag);
    OPENSSL_cleanse(tag.data(), static_cast<std::size_t>(tag.size()));
    return ciphertext;
}

QByteArray decrypt_gcm(
    const QByteArray& ciphertext_and_tag, const QByteArray& key,
    const QByteArray& iv, const QByteArray& additional_data) {
    if (ciphertext_and_tag.size() < tag_size) {
        invalid_backup("The encrypted backup is incomplete or corrupted.");
    }
    using Context = std::unique_ptr<EVP_CIPHER_CTX, decltype(&EVP_CIPHER_CTX_free)>;
    Context context(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
    if (!context) throw std::runtime_error("Could not allocate AES-GCM context.");

    if (EVP_DecryptInit_ex(context.get(), EVP_aes_256_gcm(), nullptr, nullptr, nullptr) != 1 ||
        EVP_CIPHER_CTX_ctrl(context.get(), EVP_CTRL_GCM_SET_IVLEN, static_cast<int>(iv.size()), nullptr) != 1 ||
        EVP_DecryptInit_ex(context.get(), nullptr, nullptr,
            reinterpret_cast<const unsigned char*>(key.constData()),
            reinterpret_cast<const unsigned char*>(iv.constData())) != 1) {
        throw std::runtime_error("Could not initialize AES-256-GCM decryption.");
    }

    int output_length = 0;
    if (EVP_DecryptUpdate(context.get(), nullptr, &output_length,
            reinterpret_cast<const unsigned char*>(additional_data.constData()),
            static_cast<int>(additional_data.size())) != 1) {
        invalid_backup("The encrypted backup header is invalid.");
    }

    const auto encrypted_size = ciphertext_and_tag.size() - tag_size;
    QByteArray plaintext(encrypted_size + EVP_MAX_BLOCK_LENGTH, Qt::Uninitialized);
    int written = 0;
    if (EVP_DecryptUpdate(context.get(),
            reinterpret_cast<unsigned char*>(plaintext.data()), &written,
            reinterpret_cast<const unsigned char*>(ciphertext_and_tag.constData()),
            static_cast<int>(encrypted_size)) != 1) {
        invalid_backup("The passphrase is incorrect or the backup has been modified.");
    }

    const auto* tag = reinterpret_cast<const unsigned char*>(
        ciphertext_and_tag.constData() + encrypted_size);
    if (EVP_CIPHER_CTX_ctrl(context.get(), EVP_CTRL_GCM_SET_TAG, tag_size,
            const_cast<unsigned char*>(tag)) != 1) {
        invalid_backup("The encrypted backup authentication tag is invalid.");
    }

    int final_written = 0;
    if (EVP_DecryptFinal_ex(context.get(),
            reinterpret_cast<unsigned char*>(plaintext.data()) + written,
            &final_written) != 1) {
        OPENSSL_cleanse(plaintext.data(), static_cast<std::size_t>(plaintext.size()));
        invalid_backup("The passphrase is incorrect or the backup has been modified.");
    }
    plaintext.resize(written + final_written);
    return plaintext;
}

} // namespace

QJsonObject BackupService::export_document(const Repository& repository) {
    const auto [periods, checkins] = repository.export_backup_snapshot();
    QJsonArray period_array;
    for (const auto& record : periods) {
        QJsonObject value;
        value.insert(QStringLiteral("startDate"), QString::fromStdString(record.start_date.to_string()));
        value.insert(QStringLiteral("endDate"), record.end_date
            ? QJsonValue(QString::fromStdString(record.end_date->to_string())) : QJsonValue(QJsonValue::Null));
        value.insert(QStringLiteral("flowIntensity"), record.flow_intensity
            ? QJsonValue(*record.flow_intensity) : QJsonValue(QJsonValue::Null));
        value.insert(QStringLiteral("lastObservation"), record.last_observation
            ? QJsonValue(QString::fromStdString(record.last_observation->to_string())) : QJsonValue(QJsonValue::Null));
        value.insert(QStringLiteral("endConfirmed"), record.end_confirmed);
        period_array.append(value);
    }

    QJsonArray checkin_array;
    for (const auto& record : checkins) {
        QJsonArray symptom_array;
        for (const auto& symptom : record.symptoms) {
            symptom_array.append(QJsonObject{
                {QStringLiteral("code"), QString::fromLatin1(
                    symptom_key(symptom.code).data(),
                    static_cast<qsizetype>(symptom_key(symptom.code).size()))},
                {QStringLiteral("severity"), static_cast<int>(symptom.severity)}
            });
        }
        checkin_array.append(QJsonObject{
            {QStringLiteral("date"), QString::fromStdString(record.date.to_string())},
            {QStringLiteral("moodScore"), record.mood_score},
            {QStringLiteral("energyScore"), record.energy_score},
            {QStringLiteral("symptoms"), symptom_array}
        });
    }

    return QJsonObject{
        {QStringLiteral("format"), QString::fromLatin1(document_format)},
        {QStringLiteral("version"), 1},
        {QStringLiteral("periods"), period_array},
        {QStringLiteral("checkins"), checkin_array}
    };
}

void BackupService::restore_document(
    Repository& repository, const QJsonObject& document, const Date& today) {
    validate_backup_document(document);
    const auto period_values = document.value(QStringLiteral("periods")).toArray();
    const auto checkin_values = document.value(QStringLiteral("checkins")).toArray();

    std::vector<PeriodBackupRecord> periods;
    periods.reserve(static_cast<std::size_t>(period_values.size()));
    for (const auto& value : period_values) {
        const auto record = value.toObject();
        auto start = json_date(record.value(QStringLiteral("startDate")), "A backup period has an invalid start date.");
        auto end = json_optional_date(record.value(QStringLiteral("endDate")), "A backup period has an invalid end date.");
        auto observation = json_optional_date(record.value(QStringLiteral("lastObservation")),
            "A backup period has an invalid bleeding observation date.");
        if (start > today || (end && *end > today) || (observation && *observation > today)) {
            invalid_backup("The backup contains a period or bleeding date in the future.");
        }
        const auto flow_value = record.value(QStringLiteral("flowIntensity"));
        std::optional<std::int32_t> flow;
        if (!flow_value.isNull()) flow = flow_value.toInt();
        periods.push_back({
            start, end, flow, observation, record.value(QStringLiteral("endConfirmed")).toBool()
        });
    }

    std::vector<DailyCheckinBackupRecord> checkins;
    checkins.reserve(static_cast<std::size_t>(checkin_values.size()));
    for (const auto& value : checkin_values) {
        const auto record = value.toObject();
        const auto date = json_date(record.value(QStringLiteral("date")), "A backup check-in has an invalid date.");
        if (date > today) invalid_backup("The backup contains a check-in date in the future.");
        std::vector<SymptomEntry> symptoms;
        for (const auto& symptom_value : record.value(QStringLiteral("symptoms")).toArray()) {
            const auto symptom = symptom_value.toObject();
            const auto code = parse_symptom_code(symptom.value(QStringLiteral("code")).toString().toStdString());
            if (!code) invalid_backup("Unknown backup symptom code.");
            symptoms.push_back({*code, static_cast<Severity>(symptom.value(QStringLiteral("severity")).toInt())});
        }
        checkins.push_back({
            date,
            record.value(QStringLiteral("moodScore")).toInt(),
            record.value(QStringLiteral("energyScore")).toInt(),
            std::move(symptoms)
        });
    }
    repository.restore_backup_snapshot(periods, checkins);
}

QString BackupService::encrypt(const QJsonObject& document, const QString& passphrase) {
    require_passphrase(passphrase);
    validate_backup_document(document);

    QByteArray salt(salt_size, Qt::Uninitialized);
    QByteArray iv(iv_size, Qt::Uninitialized);
    if (RAND_bytes(reinterpret_cast<unsigned char*>(salt.data()), salt.size()) != 1 ||
        RAND_bytes(reinterpret_cast<unsigned char*>(iv.data()), iv.size()) != 1) {
        throw std::runtime_error("Could not generate secure backup randomness.");
    }

    QByteArray plaintext = QJsonDocument(document).toJson(QJsonDocument::Compact);
    if (plaintext.size() > maximum_backup_characters) {
        OPENSSL_cleanse(plaintext.data(), static_cast<std::size_t>(plaintext.size()));
        OPENSSL_cleanse(salt.data(), static_cast<std::size_t>(salt.size()));
        OPENSSL_cleanse(iv.data(), static_cast<std::size_t>(iv.size()));
        invalid_backup("The unencrypted backup document is too large.");
    }
    QByteArray key = derive_key(passphrase, salt);
    QByteArray ciphertext;
    try {
        ciphertext = encrypt_gcm(plaintext, key, iv, QByteArray(aad));
    } catch (...) {
        OPENSSL_cleanse(key.data(), static_cast<std::size_t>(key.size()));
        OPENSSL_cleanse(plaintext.data(), static_cast<std::size_t>(plaintext.size()));
        OPENSSL_cleanse(salt.data(), static_cast<std::size_t>(salt.size()));
        OPENSSL_cleanse(iv.data(), static_cast<std::size_t>(iv.size()));
        throw;
    }

    const QJsonObject envelope{
        {QStringLiteral("format"), QString::fromLatin1(envelope_format)},
        {QStringLiteral("version"), 1},
        {QStringLiteral("kdf"), QJsonObject{
            {QStringLiteral("algorithm"), QStringLiteral("PBKDF2-SHA-256")},
            {QStringLiteral("iterations"), kdf_iterations},
            {QStringLiteral("salt"), QString::fromLatin1(salt.toBase64())}
        }},
        {QStringLiteral("cipher"), QJsonObject{
            {QStringLiteral("algorithm"), QStringLiteral("AES-256-GCM")},
            {QStringLiteral("iv"), QString::fromLatin1(iv.toBase64())}
        }},
        {QStringLiteral("ciphertext"), QString::fromLatin1(ciphertext.toBase64())}
    };

    OPENSSL_cleanse(key.data(), static_cast<std::size_t>(key.size()));
    OPENSSL_cleanse(plaintext.data(), static_cast<std::size_t>(plaintext.size()));
    OPENSSL_cleanse(salt.data(), static_cast<std::size_t>(salt.size()));
    OPENSSL_cleanse(iv.data(), static_cast<std::size_t>(iv.size()));
    OPENSSL_cleanse(ciphertext.data(), static_cast<std::size_t>(ciphertext.size()));
    return QString::fromUtf8(QJsonDocument(envelope).toJson(QJsonDocument::Compact));
}

QJsonObject BackupService::decrypt(const QString& encrypted_text, const QString& passphrase) {
    require_passphrase(passphrase);
    if (encrypted_text.trimmed().isEmpty() || encrypted_text.size() > maximum_backup_characters) {
        invalid_backup("The encrypted backup is empty or too large.");
    }

    QJsonParseError parse_error{};
    const auto parsed = QJsonDocument::fromJson(encrypted_text.toUtf8(), &parse_error);
    if (parse_error.error != QJsonParseError::NoError || !parsed.isObject()) {
        invalid_backup("The pasted text is not a valid encrypted backup.");
    }
    const auto envelope = parsed.object();
    if (envelope.value(QStringLiteral("format")).toString() != QString::fromLatin1(envelope_format) || envelope.value(QStringLiteral("version")).toInt(-1) != 1) {
        invalid_backup("This encrypted backup format or version is not supported.");
    }

    const auto kdf = envelope.value(QStringLiteral("kdf")).toObject();
    const auto cipher = envelope.value(QStringLiteral("cipher")).toObject();
    if (kdf.value(QStringLiteral("algorithm")).toString() != QStringLiteral("PBKDF2-SHA-256") ||
        kdf.value(QStringLiteral("iterations")).toInt(-1) != kdf_iterations ||
        !kdf.value(QStringLiteral("salt")).isString() ||
        cipher.value(QStringLiteral("algorithm")).toString() != QStringLiteral("AES-256-GCM") ||
        !cipher.value(QStringLiteral("iv")).isString() ||
        !envelope.value(QStringLiteral("ciphertext")).isString()) {
        invalid_backup("The encrypted backup header is invalid.");
    }

    const auto salt = strict_base64(kdf.value(QStringLiteral("salt")).toString(), "The encrypted backup encoding is invalid.");
    const auto iv = strict_base64(cipher.value(QStringLiteral("iv")).toString(), "The encrypted backup encoding is invalid.");
    QByteArray ciphertext = strict_base64(
        envelope.value(QStringLiteral("ciphertext")).toString(), "The encrypted backup encoding is invalid.");
    if (salt.size() != salt_size || iv.size() != iv_size || ciphertext.size() < tag_size) {
        invalid_backup("The encrypted backup is incomplete or corrupted.");
    }

    QByteArray key = derive_key(passphrase, salt);
    QByteArray plaintext;
    try {
        plaintext = decrypt_gcm(ciphertext, key, iv, QByteArray(aad));
    } catch (...) {
        OPENSSL_cleanse(key.data(), static_cast<std::size_t>(key.size()));
        OPENSSL_cleanse(ciphertext.data(), static_cast<std::size_t>(ciphertext.size()));
        throw;
    }

    OPENSSL_cleanse(key.data(), static_cast<std::size_t>(key.size()));
    OPENSSL_cleanse(ciphertext.data(), static_cast<std::size_t>(ciphertext.size()));

    QJsonParseError document_error{};
    const auto document = QJsonDocument::fromJson(plaintext, &document_error);
    OPENSSL_cleanse(plaintext.data(), static_cast<std::size_t>(plaintext.size()));
    if (document_error.error != QJsonParseError::NoError || !document.isObject()) {
        invalid_backup("The decrypted backup content is malformed.");
    }
    const auto result = document.object();
    validate_backup_document(result);
    return result;
}

} // namespace miora
