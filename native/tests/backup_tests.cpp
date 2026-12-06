#include "miora/backup.hpp"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QString>

#include <cassert>
#include <iostream>
#include <stdexcept>

namespace {

constexpr auto browser_generated_fixture = R"json({"format":"miora.encrypted-backup","version":1,"kdf":{"algorithm":"PBKDF2-SHA-256","iterations":600000,"salt":"AAECAwQFBgcICQoLDA0ODw=="},"cipher":{"algorithm":"AES-256-GCM","iv":"EBESExQVFhcYGRob"},"ciphertext":"dzAbqmKSyQPpgLulpZwGmzxa+4ftEqaGp1Fvi+qVYpn7sfyAm4/UFv07gSbDiGUrJWsbZJUhQxll9/FXv+4dugqTD58V9ULaKjchz37BkLyd7DsoAskOXyGPTfqZaeUE3O6ZP2EJ3yOVP24Zdjf6Tb/o96KpbgSNwMGgF2hOFbPiOzS5/dRCxeXaRTOtQbx4rrMYz/duPn8PfgsLtg+4Q2O/R6iq/E/f4iLIuwwU8SPOj30XST+esU+dp4EPGqnzDlmXO6IJcd8wzULZr6p+wZKpLQ+IQZZ4lbrE5+XMjvyhJkG3QezNMiMwAYSTwuw8fCS+7RoARBXNYlelPsI5mMBvV4PNvicQvZTJC8HJ7WnMF39XxSCy9wTfzpdqDw=="})json";

QJsonObject sample_document() {
    return QJsonObject{
        {QStringLiteral("format"), QStringLiteral("miora-backup-data")},
        {QStringLiteral("version"), 1},
        {QStringLiteral("periods"), QJsonArray{
            QJsonObject{
                {QStringLiteral("startDate"), QStringLiteral("2026-10-01")},
                {QStringLiteral("endDate"), QJsonValue(QJsonValue::Null)},
                {QStringLiteral("flowIntensity"), QJsonValue(QJsonValue::Null)},
                {QStringLiteral("lastObservation"), QJsonValue(QJsonValue::Null)},
                {QStringLiteral("endConfirmed"), false}
            }
        }},
        {QStringLiteral("checkins"), QJsonArray{
            QJsonObject{
                {QStringLiteral("date"), QStringLiteral("2026-11-01")},
                {QStringLiteral("moodScore"), 3},
                {QStringLiteral("energyScore"), 4},
                {QStringLiteral("symptoms"), QJsonArray{
                    QJsonObject{
                        {QStringLiteral("code"), QStringLiteral("cramps")},
                        {QStringLiteral("severity"), 2}
                    }
                }}
            }
        }}
    };
}

void test_decrypts_existing_webcrypto_fixture() {
    const auto decoded = miora::BackupService::decrypt(
        QString::fromLatin1(browser_generated_fixture),
        QStringLiteral("correct horse battery staple"));
    const auto expected = sample_document();
    assert(decoded == expected);
}

void test_cpp_backup_round_trip() {
    const auto original = sample_document();
    const QString passphrase = QStringLiteral("Miora test passphrase 2026");
    const auto encrypted = miora::BackupService::encrypt(original, passphrase);
    const auto envelope = QJsonDocument::fromJson(encrypted.toUtf8()).object();

    assert(envelope.value(QStringLiteral("format")).toString() ==
           QStringLiteral("miora.encrypted-backup"));
    assert(envelope.value(QStringLiteral("version")).toInt() == 1);
    assert(envelope.value(QStringLiteral("kdf")).toObject()
               .value(QStringLiteral("iterations")).toInt() == 600000);
    assert(envelope.value(QStringLiteral("cipher")).toObject()
               .value(QStringLiteral("algorithm")).toString() == QStringLiteral("AES-256-GCM"));

    const auto decoded = miora::BackupService::decrypt(encrypted, passphrase);
    assert(decoded == original);
}

void test_rejects_wrong_passphrase() {
    bool rejected = false;
    try {
        static_cast<void>(miora::BackupService::decrypt(
            QString::fromLatin1(browser_generated_fixture),
            QStringLiteral("an entirely different passphrase")));
    } catch (const std::exception&) {
        rejected = true;
    }
    assert(rejected);
}

} // namespace

int main() {
    test_decrypts_existing_webcrypto_fixture();
    test_cpp_backup_round_trip();
    test_rejects_wrong_passphrase();
    std::cout << "Miora encrypted-backup interoperability tests passed.\n";
}
