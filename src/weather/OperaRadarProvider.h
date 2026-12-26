// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QObject>
#include <QQmlEngine>
#include <QNetworkAccessManager>
#include <QUrl>

namespace Weather {
class OperaRadarProvider : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QUrl imageUrl READ imageUrl NOTIFY changed)
    Q_PROPERTY(double observed READ observed NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
public:
    explicit OperaRadarProvider(QObject *parent=nullptr);
    QUrl imageUrl() const { return m_imageUrl; }
    double observed() const { return m_observed; }
    QString status() const { return m_status; }
    bool busy() const { return m_busy; }
    Q_INVOKABLE void request(const QUrl &endpoint);
    Q_INVOKABLE void clearCache();
signals:
    void changed();
private:
    bool load(const QByteArray &bytes, bool persist);
    QString cacheDir() const;
    QNetworkAccessManager m_network;
    QUrl m_imageUrl;
    double m_observed=0;
    QString m_status;
    bool m_busy=false;
    qint64 m_lastRequest=0;
};
}
