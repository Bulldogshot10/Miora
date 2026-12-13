#include "AppController.hpp"

#include "miora/backup.hpp"

#include <QDate>
#include <QClipboard>
#include <QGuiApplication>
#include <QDir>
#include <QStandardPaths>
#include <QSettings>
#include <QStringList>
#include <QVariant>

#include <algorithm>
#include <array>
#include <cstdint>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

#if defined(Q_OS_ANDROID)
#include <QCoreApplication>
#include <QJniEnvironment>
#include <QJniObject>
#endif

namespace {

struct DatabaseCredentials {
    std::string path;
    std::vector<std::uint8_t> key;
};

#if defined(Q_OS_ANDROID)
DatabaseCredentials load_android_credentials() {
    const QJniObject context = QNativeInterface::QAndroidApplication::context();
    if (!context.isValid()) {
        throw std::runtime_error("Android application context is unavailable.");
    }

    const QJniObject key_object = QJniObject::callStaticObjectMethod(
        "com/bulldogshot10/miora/MioraDatabaseKeyStore",
        "getOrCreateDatabaseKey",
        "(Landroid/content/Context;)[B",
        context.object<jobject>());
    if (!key_object.isValid()) {
        throw std::runtime_error("Android Keystore did not return the database key.");
    }

    QJniEnvironment environment;
    const auto java_key = key_object.object<jbyteArray>();
    const jsize key_length = environment->GetArrayLength(java_key);
    if (environment->ExceptionCheck()) {
        environment->ExceptionDescribe();
        environment->ExceptionClear();
        throw std::runtime_error("Could not read the database key length.");
    }
    if (key_length != 32) {
        throw std::runtime_error("Android Keystore returned an invalid database key length.");
    }

    std::array<jbyte, 32> raw_key{};
    environment->GetByteArrayRegion(java_key, 0, key_length, raw_key.data());
    if (environment->ExceptionCheck()) {
        environment->ExceptionDescribe();
        environment->ExceptionClear();
        throw std::runtime_error("Could not read the database key returned by Android Keystore.");
    }

    std::vector<std::uint8_t> key(raw_key.size());
    for (std::size_t index = 0; index < raw_key.size(); ++index) {
        key[index] = static_cast<std::uint8_t>(static_cast<unsigned char>(raw_key[index]));
    }
    raw_key.fill(0);

    std::array<jbyte, 32> cleared{};
    environment->SetByteArrayRegion(java_key, 0, key_length, cleared.data());
    if (environment->ExceptionCheck()) {
        environment->ExceptionDescribe();
        environment->ExceptionClear();
        std::fill(key.begin(), key.end(), 0);
        throw std::runtime_error("Could not clear the temporary Java database key.");
    }

    const QJniObject data_directory = context.callObjectMethod(
        "getDataDir", "()Ljava/io/File;");
    if (!data_directory.isValid()) {
        std::fill(key.begin(), key.end(), 0);
        throw std::runtime_error("Android application data directory is unavailable.");
    }
    const QJniObject absolute_path = data_directory.callObjectMethod(
        "getAbsolutePath", "()Ljava/lang/String;");
    if (!absolute_path.isValid()) {
        std::fill(key.begin(), key.end(), 0);
        throw std::runtime_error("Could not resolve the Android database path.");
    }

    const QString database_path = absolute_path.toString() + QStringLiteral("/miora.sqlite3");
    return {database_path.toStdString(), std::move(key)};
}
#else
DatabaseCredentials load_desktop_credentials() {
    const QString key_hex = qEnvironmentVariable("MIORA_DATABASE_KEY").trimmed();
    if (key_hex.size() != 64) {
        throw std::runtime_error(
            "Desktop builds require MIORA_DATABASE_KEY with exactly 64 hexadecimal characters.");
    }

    std::vector<std::uint8_t> key;
    key.reserve(32U);
    for (qsizetype index = 0; index < key_hex.size(); index += 2) {
        bool ok = false;
        const auto byte = key_hex.mid(index, 2).toUInt(&ok, 16);
        if (!ok) throw std::runtime_error("MIORA_DATABASE_KEY is not valid hexadecimal.");
        key.push_back(static_cast<std::uint8_t>(byte));
    }

    const QString directory = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (directory.isEmpty() || !QDir().mkpath(directory)) {
        std::fill(key.begin(), key.end(), 0);
        throw std::runtime_error("Could not create the Miora application data directory.");
    }
    return {(directory + QStringLiteral("/miora.sqlite3")).toStdString(), std::move(key)};
}
#endif

QString to_qstring(const std::string& value) {
    return QString::fromUtf8(value.data(), static_cast<qsizetype>(value.size()));
}

} // namespace

AppController::AppController(QObject* parent)
    : QObject(parent),
      dark_mode_(QSettings().value(QStringLiteral("appearance/darkMode"), false).toBool()) {
    try {
#if defined(Q_OS_ANDROID)
        auto credentials = load_android_credentials();
#else
        auto credentials = load_desktop_credentials();
#endif
        try {
            repository_ = std::make_unique<miora::Repository>(
                credentials.path, credentials.key);
        } catch (...) {
            std::fill(credentials.key.begin(), credentials.key.end(), 0);
            throw;
        }
        std::fill(credentials.key.begin(), credentials.key.end(), 0);

        service_ = std::make_unique<miora::ApplicationService>(*repository_);
        if (auto* gui_application =
                qobject_cast<QGuiApplication*>(QCoreApplication::instance())) {
            connect(gui_application, &QGuiApplication::applicationStateChanged,
                this, [this](Qt::ApplicationState state) {
                    if (state == Qt::ApplicationActive && service_)
                        refresh();
                });
        }
        ready_ = true;
        emit readyChanged();
        refresh();
    } catch (const std::exception& error) {
        setStatusMessage(to_qstring(error.what()));
    }
}

QString AppController::todayIsoDate() const {
    return QDate::currentDate().toString(Qt::ISODate);
}

miora::Date AppController::todayDate() const {
    const QDate date = QDate::currentDate();
    return miora::Date(date.year(), static_cast<unsigned>(date.month()),
                       static_cast<unsigned>(date.day()));
}

void AppController::setDarkMode(bool enabled) {
    if (dark_mode_ == enabled) return;

    QSettings settings;
    settings.setValue(QStringLiteral("appearance/darkMode"), enabled);
    settings.sync();
    if (settings.status() != QSettings::NoError) {
        setStatusMessage(QStringLiteral("Could not save the appearance preference."));
        return;
    }

    dark_mode_ = enabled;
    emit darkModeChanged();
}

void AppController::setStatusMessage(const QString& message) {
    if (status_message_ == message) return;
    status_message_ = message;
    emit statusMessageChanged();
}

void AppController::updateDashboard(const miora::DashboardSnapshot& snapshot) {
    QVariantMap next;
    next.insert(QStringLiteral("hasPeriod"), snapshot.last_period_start.has_value());
    next.insert(QStringLiteral("lastPeriodStart"), snapshot.last_period_start
        ? to_qstring(snapshot.last_period_start->to_string()) : QString{});
    next.insert(QStringLiteral("cycleDay"), snapshot.cycle_day
        ? QVariant::fromValue(*snapshot.cycle_day) : QVariant{});
    next.insert(QStringLiteral("cyclesTracked"), QVariant::fromValue(
        static_cast<qulonglong>(snapshot.cycles_tracked)));
    next.insert(QStringLiteral("checkinsTracked"), QVariant::fromValue(
        static_cast<qulonglong>(snapshot.checkins_tracked)));
    next.insert(QStringLiteral("hasAverageCycleLength"), snapshot.average_cycle_length.has_value());
    next.insert(QStringLiteral("averageCycleLength"), snapshot.average_cycle_length
        ? QVariant::fromValue(*snapshot.average_cycle_length) : QVariant{});

    next.insert(QStringLiteral("hasPrediction"), snapshot.expected_next_period_start.has_value());
    next.insert(QStringLiteral("expectedNextPeriodStart"), snapshot.expected_next_period_start
        ? to_qstring(snapshot.expected_next_period_start->to_string()) : QString{});
    next.insert(QStringLiteral("earliestNextPeriodStart"), snapshot.earliest_next_period_start
        ? to_qstring(snapshot.earliest_next_period_start->to_string()) : QString{});
    next.insert(QStringLiteral("latestNextPeriodStart"), snapshot.latest_next_period_start
        ? to_qstring(snapshot.latest_next_period_start->to_string()) : QString{});

    next.insert(QStringLiteral("hasPhase"), snapshot.phase.has_value());
    if (snapshot.phase) {
        const auto& phase = *snapshot.phase;
        next.insert(QStringLiteral("phaseCode"),
            QString::fromLatin1(miora::cycle_phase_key(phase.phase)));
        next.insert(QStringLiteral("phaseLabel"),
            QString::fromUtf8(miora::cycle_phase_label(phase.phase)));
        next.insert(QStringLiteral("phaseDescription"),
            QString::fromUtf8(miora::cycle_phase_description(phase.phase)));
        next.insert(QStringLiteral("phaseConfidence"), phase.confidence);
        next.insert(QStringLiteral("isPersonalizedPhase"), phase.is_personalized);
        next.insert(QStringLiteral("cycleHistoryAvailable"), phase.cycle_history_available);
        next.insert(QStringLiteral("bleedingHistoryAvailable"), phase.bleeding_history_available);
        next.insert(QStringLiteral("estimatedCycleLength"), phase.estimated_cycle_length);
        next.insert(QStringLiteral("phaseCycleDay"), phase.cycle_day);
        next.insert(QStringLiteral("completedIntervalsUsed"),
            QVariant::fromValue(static_cast<qulonglong>(phase.completed_intervals_used)));
        next.insert(QStringLiteral("completedBleedingDurationsUsed"),
            QVariant::fromValue(static_cast<qulonglong>(phase.completed_bleeding_durations_used)));
        next.insert(QStringLiteral("phaseProbabilities"), QVariantMap{
            {QStringLiteral("menstrual"), phase.probabilities.menstrual},
            {QStringLiteral("follicular"), phase.probabilities.follicular},
            {QStringLiteral("ovulationWindow"), phase.probabilities.ovulation_window},
            {QStringLiteral("luteal"), phase.probabilities.luteal},
            {QStringLiteral("uncertain"), phase.probabilities.uncertain}
        });
    } else {
        next.insert(QStringLiteral("phaseCode"), QStringLiteral("learning"));
        next.insert(QStringLiteral("phaseLabel"), QStringLiteral("Still learning your cycle"));
        next.insert(QStringLiteral("phaseDescription"),
            QStringLiteral("Log a period start to begin building your individual cycle pattern."));
        next.insert(QStringLiteral("phaseConfidence"), 0.0);
        next.insert(QStringLiteral("isPersonalizedPhase"), false);
        next.insert(QStringLiteral("cycleHistoryAvailable"), false);
        next.insert(QStringLiteral("bleedingHistoryAvailable"), false);
        next.insert(QStringLiteral("estimatedCycleLength"), 0);
        next.insert(QStringLiteral("phaseCycleDay"), 0);
        next.insert(QStringLiteral("completedIntervalsUsed"), 0);
        next.insert(QStringLiteral("completedBleedingDurationsUsed"), 0);
        next.insert(QStringLiteral("phaseProbabilities"), QVariantMap{
            {QStringLiteral("menstrual"), 0.0},
            {QStringLiteral("follicular"), 0.0},
            {QStringLiteral("ovulationWindow"), 0.0},
            {QStringLiteral("luteal"), 0.0},
            {QStringLiteral("uncertain"), 0.0}
        });
    }

    QVariantList symptom_patterns;
    symptom_patterns.reserve(static_cast<qsizetype>(snapshot.symptom_patterns.size()));
    for (const auto& pattern : snapshot.symptom_patterns) {
        const auto code = miora::symptom_key(pattern.code);
        const auto label = miora::symptom_label(pattern.code);
        symptom_patterns.push_back(QVariantMap{
            {QStringLiteral("code"), QString::fromLatin1(
                code.data(), static_cast<qsizetype>(code.size()))},
            {QStringLiteral("label"), QString::fromLatin1(
                label.data(), static_cast<qsizetype>(label.size()))},
            {QStringLiteral("probability"), pattern.probability},
            {QStringLiteral("observationsUsed"),
                QVariant::fromValue(static_cast<qulonglong>(pattern.observations_used))}
        });
    }
    next.insert(QStringLiteral("symptomPatterns"), symptom_patterns);

    QStringList periods;
    periods.reserve(static_cast<qsizetype>(snapshot.period_starts.size()));
    for (const auto& date : snapshot.period_starts) {
        periods.push_back(to_qstring(date.to_string()));
    }
    next.insert(QStringLiteral("periodStarts"), periods);

    QStringList checkins;
    checkins.reserve(static_cast<qsizetype>(snapshot.checkin_dates.size()));
    for (const auto& date : snapshot.checkin_dates) {
        checkins.push_back(to_qstring(date.to_string()));
    }
    next.insert(QStringLiteral("checkinDates"), checkins);

    next.insert(QStringLiteral("hasBleedingPrompt"), snapshot.bleeding_prompt.has_value());
    if (snapshot.bleeding_prompt) {
        next.insert(QStringLiteral("bleedingPromptPeriodStart"),
            to_qstring(snapshot.bleeding_prompt->period_start.to_string()));
        next.insert(QStringLiteral("bleedingPromptDate"),
            to_qstring(snapshot.bleeding_prompt->check_date.to_string()));
        next.insert(QStringLiteral("predictedBleedingDuration"),
            snapshot.bleeding_prompt->predicted_bleeding_duration_days);
        next.insert(QStringLiteral("bleedingPromptCompletedDurationsUsed"),
            QVariant::fromValue(static_cast<qulonglong>(
                snapshot.bleeding_prompt->completed_bleeding_durations_used)));
    } else {
        next.insert(QStringLiteral("bleedingPromptPeriodStart"), QString{});
        next.insert(QStringLiteral("bleedingPromptDate"), QString{});
        next.insert(QStringLiteral("predictedBleedingDuration"), 0);
        next.insert(QStringLiteral("bleedingPromptCompletedDurationsUsed"), 0);
    }

    dashboard_ = std::move(next);
    emit dashboardChanged();
}

void AppController::refresh() {
    if (!service_) {
        setStatusMessage(QStringLiteral("Miora could not open its encrypted local database."));
        return;
    }
    try {
        updateDashboard(service_->dashboard_snapshot(todayDate()));
        setStatusMessage(QStringLiteral("Your local cycle data is up to date."));
    } catch (const std::exception& error) {
        setStatusMessage(to_qstring(error.what()));
    }
}

void AppController::logPeriodStart(const QString& start_date, const QString& end_date) {
    if (!service_) {
        setStatusMessage(QStringLiteral("The encrypted local database is not ready."));
        return;
    }
    try {
        const auto start = miora::Date::parse(start_date.trimmed().toStdString());
        std::optional<miora::Date> end;
        if (!end_date.trimmed().isEmpty()) {
            end = miora::Date::parse(end_date.trimmed().toStdString());
        }
        const auto existing_starts = repository_->period_start_dates();
        const bool already_logged = std::find(
            existing_starts.begin(), existing_starts.end(), start) != existing_starts.end();
        updateDashboard(service_->log_period_start(start, end, todayDate()));
        setStatusMessage(already_logged
            ? (end ? QStringLiteral("Bleeding end saved.")
                   : QStringLiteral("That date is already in your history."))
            : QStringLiteral("Period start saved."));
    } catch (const std::exception& error) {
        setStatusMessage(to_qstring(error.what()));
    }
}

QVariantMap AppController::loadDailyCheckin(const QString& iso_date) {
    QVariantMap result;
    result.insert(QStringLiteral("ok"), false);
    if (!service_) {
        result.insert(QStringLiteral("found"), false);
        setStatusMessage(QStringLiteral("The encrypted local database is not ready."));
        return result;
    }
    try {
        const auto date = miora::Date::parse(iso_date.trimmed().toStdString());
        const auto record = service_->get_daily_checkin(date, todayDate());
        if (!record) {
            result.insert(QStringLiteral("ok"), true);
            result.insert(QStringLiteral("found"), false);
            result.insert(QStringLiteral("moodScore"), 3);
            result.insert(QStringLiteral("energyScore"), 3);
            result.insert(QStringLiteral("symptoms"), QVariantList{});
            return result;
        }

        result.insert(QStringLiteral("ok"), true);
        result.insert(QStringLiteral("found"), true);
        result.insert(QStringLiteral("moodScore"), record->mood_score);
        result.insert(QStringLiteral("energyScore"), record->energy_score);
        QVariantList symptoms;
        for (const auto& symptom : record->symptoms) {
            const auto key = miora::symptom_key(symptom.code);
            const auto label = miora::symptom_label(symptom.code);
            symptoms.push_back(QVariantMap{
                {QStringLiteral("code"), QString::fromLatin1(
                    key.data(), static_cast<qsizetype>(key.size()))},
                {QStringLiteral("label"), QString::fromLatin1(
                    label.data(), static_cast<qsizetype>(label.size()))},
                {QStringLiteral("severity"), static_cast<int>(symptom.severity)}
            });
        }
        result.insert(QStringLiteral("symptoms"), symptoms);
    } catch (const std::exception& error) {
        result.insert(QStringLiteral("found"), false);
        result.insert(QStringLiteral("error"), to_qstring(error.what()));
        setStatusMessage(to_qstring(error.what()));
    }
    return result;
}

bool AppController::saveDailyCheckin(
    const QString& iso_date, int mood_score, int energy_score,
    const QVariantList& symptoms) {
    if (!service_) {
        setStatusMessage(QStringLiteral("The encrypted local database is not ready."));
        return false;
    }
    try {
        const auto date = miora::Date::parse(iso_date.trimmed().toStdString());
        std::vector<miora::SymptomEntry> entries;
        entries.reserve(static_cast<std::size_t>(symptoms.size()));

        for (const auto& value : symptoms) {
            const auto item = value.toMap();
            const auto code = miora::parse_symptom_code(
                item.value(QStringLiteral("code")).toString().toStdString());
            if (!code) throw std::invalid_argument("A check-in contains an unknown symptom.");
            const int severity = item.value(QStringLiteral("severity")).toInt();
            if (severity < 1 || severity > 3) {
                throw std::invalid_argument("Symptom severity must be between 1 and 3.");
            }
            entries.push_back({*code, static_cast<miora::Severity>(severity)});
        }

        updateDashboard(service_->save_daily_checkin(
            date, mood_score, energy_score, entries, todayDate()));
        setStatusMessage(QStringLiteral("Daily check-in saved."));
        return true;
    } catch (const std::exception& error) {
        setStatusMessage(to_qstring(error.what()));
        return false;
    }
}

bool AppController::reportBleedingStatus(
    const QString& period_start, bool still_bleeding,
    const QString& last_bleeding_date) {
    if (!service_) {
        setStatusMessage(QStringLiteral("The encrypted local database is not ready."));
        return false;
    }
    try {
        const auto start = miora::Date::parse(period_start.trimmed().toStdString());
        std::optional<miora::Date> last_date;
        if (!last_bleeding_date.trimmed().isEmpty()) {
            last_date = miora::Date::parse(last_bleeding_date.trimmed().toStdString());
        }
        updateDashboard(service_->report_bleeding_status(
            start, todayDate(), still_bleeding, last_date, todayDate()));
        setStatusMessage(still_bleeding
            ? QStringLiteral("Bleeding noted for today. Miora will check again tomorrow.")
            : QStringLiteral("Bleeding end confirmed. Your personal model has been updated."));
        return true;
    } catch (const std::exception& error) {
        setStatusMessage(to_qstring(error.what()));
        return false;
    }
}

QVariantMap AppController::createEncryptedBackup(const QString& passphrase) {
    QVariantMap result;
    if (!repository_) {
        result.insert(QStringLiteral("ok"), false);
        result.insert(QStringLiteral("error"),
            QStringLiteral("The encrypted local database is not ready."));
        return result;
    }
    try {
        const auto document = miora::BackupService::export_document(*repository_);
        const auto encrypted = miora::BackupService::encrypt(document, passphrase);
        result.insert(QStringLiteral("ok"), true);
        result.insert(QStringLiteral("encryptedText"), encrypted);
        setStatusMessage(QStringLiteral("Encrypted backup created."));
    } catch (const std::exception& error) {
        result.insert(QStringLiteral("ok"), false);
        result.insert(QStringLiteral("error"), to_qstring(error.what()));
    }
    return result;
}

QVariantMap AppController::restoreEncryptedBackup(
    const QString& encrypted_text, const QString& passphrase) {
    QVariantMap result;
    if (!repository_ || !service_) {
        result.insert(QStringLiteral("ok"), false);
        result.insert(QStringLiteral("error"),
            QStringLiteral("The encrypted local database is not ready."));
        return result;
    }
    try {
        const auto document = miora::BackupService::decrypt(encrypted_text, passphrase);
        miora::BackupService::restore_document(*repository_, document, todayDate());
        updateDashboard(service_->dashboard_snapshot(todayDate()));
        result.insert(QStringLiteral("ok"), true);
        setStatusMessage(QStringLiteral("Encrypted backup restored successfully."));
    } catch (const std::exception& error) {
        result.insert(QStringLiteral("ok"), false);
        result.insert(QStringLiteral("error"), to_qstring(error.what()));
        setStatusMessage(to_qstring(error.what()));
    }
    return result;
}


void AppController::copyTextToClipboard(const QString& text) {
    if (auto* clipboard = QGuiApplication::clipboard()) {
        clipboard->setText(text);
        setStatusMessage(QStringLiteral("Copied to clipboard."));
    } else {
        setStatusMessage(QStringLiteral("Clipboard is unavailable on this device."));
    }
}
