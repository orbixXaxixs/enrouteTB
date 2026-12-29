// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QNetworkAccessManager>
#include <QDateTime>
#include <QVariantMap>
#include <limits>

namespace Weather {

// Explicit, bounded forecast downloads; no background location transmission.
class ForecastWindProvider : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString snapshot READ snapshot NOTIFY snapshotChanged)
    Q_PROPERTY(QString planningSnapshot READ planningSnapshot NOTIFY planningSnapshotChanged)
    Q_PROPERTY(int planningAltitudeFeet MEMBER m_planningAltitudeFeet NOTIFY planningSessionChanged)
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(int altitudeFeet MEMBER m_altitudeFeet NOTIFY selectionChanged)
    Q_PROPERTY(int leadHours MEMBER m_leadHours NOTIFY selectionChanged)
    // Runtime planning session, shared by route and flight-planning pages.
    Q_PROPERTY(QString planningWindMode MEMBER m_planningWindMode NOTIFY planningSessionChanged)
    Q_PROPERTY(QString planningRouteKey MEMBER m_planningRouteKey NOTIFY planningSessionChanged)
    Q_PROPERTY(double planningDepartureEpoch MEMBER m_planningDepartureEpoch NOTIFY planningSessionChanged)
    Q_PROPERTY(QVariantMap planningLegAltitudes MEMBER m_planningLegAltitudes NOTIFY planningSessionChanged)
    Q_PROPERTY(QString planningLegAltitudesJson READ planningLegAltitudesJson NOTIFY planningSessionChanged)
public:
    explicit ForecastWindProvider(QObject *parent = nullptr);
    QString snapshot() const { return m_snapshot; }
    QString planningSnapshot() const { return m_planningSnapshot; }
    QString status() const { return m_status; }
    bool busy() const { return m_busy; }

    QString planningLegAltitudesJson() const;
    Q_INVOKABLE void bindPlanningRoute(const QString &routeKey);
    Q_INVOKABLE void setPlanningHeights(const QString &routeKey, int commonFeet, const QString &overridesJson);
    Q_INVOKABLE void setPlanningLegAltitude(const QString &routeKey, int index, int feet);
    Q_INVOKABLE void setPlanningCommonAltitude(const QString &routeKey, int feet);

    Q_INVOKABLE void request(double latitude, double longitude, double spacing, const QString &model);
    Q_INVOKABLE void clearCache();
    Q_INVOKABLE void requestPlanning(double latitude, double longitude, double spacing, const QString &model);
    Q_INVOKABLE void useCachedPlanningForecast();

signals:
    void snapshotChanged();
    void planningSnapshotChanged();
    void statusChanged();
    void busyChanged();
    void selectionChanged();
    void planningSessionChanged();

private:
    void setStatus(const QString &status);
    QString cachePath() const;
    QString planningCachePath() const;
    void requestInternal(double latitude, double longitude, double spacing, const QString &model, bool planning);
    bool savePlanningSnapshot();
    QNetworkAccessManager m_network;
    QString m_snapshot;
    QString m_planningSnapshot;
    int m_planningAltitudeFeet = 3000;
    QString m_status;
    bool m_busy = false;
    int m_altitudeFeet = 3000;
    int m_leadHours = 0;
    QString m_planningWindMode = QStringLiteral("none");
    QString m_planningRouteKey;
    double m_planningDepartureEpoch = std::numeric_limits<double>::quiet_NaN();
    QVariantMap m_planningLegAltitudes;
    QDateTime m_lastRequest;
};
}

