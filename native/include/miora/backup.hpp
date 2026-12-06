#pragma once

#include "miora/storage.hpp"

#include <QJsonObject>
#include <QString>

namespace miora {

class BackupService final {
public:
    [[nodiscard]] static QJsonObject export_document(const Repository& repository);
    static void restore_document(
        Repository& repository, const QJsonObject& document, const Date& today);

    [[nodiscard]] static QString encrypt(
        const QJsonObject& document, const QString& passphrase);
    [[nodiscard]] static QJsonObject decrypt(
        const QString& encrypted_text, const QString& passphrase);
};

} // namespace miora
