// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QNetworkAccessManager>
#include <QDateTime>

namespace Weather {

// Explicit, bounded forecast downloads; no background location transmission.
class ForecastWindProvider : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString snapshot READ snapshot NOTIFY snapshotChanged)
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(int altitudeFeet MEMBER m_altitudeFeet NOTIFY selectionChanged)
    Q_PROPERTY(int leadHours MEMBER m_leadHours NOTIFY selectionChanged)
public:
    explicit ForecastWindProvider(QObject *parent = nullptr);
    QString snapshot() const { return m_snapshot; }
    QString status() const { return m_status; }
    bool busy() const { return m_busy; }

    Q_INVOKABLE void request(double latitude, double longitude, double spacing, const QString &model);
    Q_INVOKABLE void clearCache();

signals:
    void snapshotChanged();
    void statusChanged();
    void busyChanged();
    void selectionChanged();

private:
    void setStatus(const QString &status);
    QString cachePath() const;
    QNetworkAccessManager m_network;
    QString m_snapshot;
    QString m_status;
    bool m_busy = false;
    int m_altitudeFeet = 3000;
    int m_leadHours = 0;
    QDateTime m_lastRequest;
};
}
