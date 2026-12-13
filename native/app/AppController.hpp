#pragma once

#include "miora/application.hpp"

#include <QObject>
#include <QVariantList>
#include <QVariantMap>

#include <memory>

class AppController final : public QObject {
    Q_OBJECT
    Q_PROPERTY(QVariantMap dashboard READ dashboard NOTIFY dashboardChanged)
    Q_PROPERTY(QString statusMessage READ statusMessage NOTIFY statusMessageChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(bool darkMode READ darkMode WRITE setDarkMode NOTIFY darkModeChanged)

public:
    explicit AppController(QObject* parent = nullptr);

    [[nodiscard]] QVariantMap dashboard() const { return dashboard_; }
    [[nodiscard]] QString statusMessage() const { return status_message_; }
    [[nodiscard]] bool ready() const noexcept { return ready_; }
    [[nodiscard]] bool darkMode() const noexcept { return dark_mode_; }
    void setDarkMode(bool enabled);

    Q_INVOKABLE QString todayIsoDate() const;
    Q_INVOKABLE QVariantMap loadDailyCheckin(const QString& iso_date);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void logPeriodStart(const QString& start_date, const QString& end_date);
    Q_INVOKABLE void saveDailyCheckin(
        const QString& iso_date, int mood_score, int energy_score,
        const QVariantList& symptoms);

signals:
    void dashboardChanged();
    void statusMessageChanged();
    void readyChanged();
    void darkModeChanged();

private:
    void setStatusMessage(const QString& message);
    void updateDashboard(const miora::DashboardSnapshot& snapshot);
    [[nodiscard]] miora::Date todayDate() const;

    std::unique_ptr<miora::Repository> repository_;
    std::unique_ptr<miora::ApplicationService> service_;
    QVariantMap dashboard_;
    QString status_message_;
    bool ready_{};
    bool dark_mode_{};
};
