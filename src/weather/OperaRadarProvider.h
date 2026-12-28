// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QObject>
#include <QQmlEngine>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QFutureWatcher>
#include <QUrl>
#include <QDateTime>
#include <QMap>
#include <QVariant>
#include <QPair>
#include <QList>
#include <functional>
#include "weather/OperaRadarDecoder.h"

namespace Weather {
class OperaRadarProvider : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QUrl imageUrl READ imageUrl NOTIFY changed)
    Q_PROPERTY(double observed READ observed NOTIFY changed)
    Q_PROPERTY(double selectedObserved READ selectedObserved NOTIFY changed)
    Q_PROPERTY(QVariantList frames READ frames NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed)
    Q_PROPERTY(bool ecoMode READ ecoMode WRITE setEcoMode NOTIFY changed)
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(QString source READ source NOTIFY changed)
    Q_PROPERTY(int sourceMode READ sourceMode WRITE setSourceMode NOTIFY changed)
    Q_PROPERTY(int currentMaxAge READ currentMaxAge NOTIFY changed)
public:
    explicit OperaRadarProvider(QObject *parent=nullptr);
    ~OperaRadarProvider() override;
    QUrl imageUrl() const;
    double observed() const { return m_enabled&&!m_frames.isEmpty()?m_frames.lastKey():0; }
    double selectedObserved() const;
    QVariantList frames() const;
    QString status() const { return m_status; }
    bool busy() const { return m_busy; }
    bool enabled() const { return m_enabled; }
    bool ecoMode() const { return m_ecoMode; }
    bool available() const;
    QString source() const { return m_dwd?QStringLiteral("DWD RY"):QStringLiteral("OPERA"); }
    int sourceMode() const { return m_sourceMode; }
    int currentMaxAge() const { return m_dwd?900:1800; }
    void setSourceMode(int mode);
    Q_INVOKABLE void setRegionalView(bool regional);
    void setEnabled(bool value);
    void setEcoMode(bool value);
    Q_INVOKABLE void request();
    Q_INVOKABLE void requestHistory();
    Q_INVOKABLE void selectFrame(double stamp);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void clearCache();
signals:
    void changed();
private:
    void get(const QUrl &url,qint64 max,quint64 token,std::function<void(QByteArray,bool)> done);
    using Candidate = QPair<qint64, QString>;
    void startRequest(bool history);
    void changeSource(bool dwd,bool refresh);
    bool preferredDwd() const { return m_sourceMode==1||(m_sourceMode==0&&m_regional); }
    bool freshCurrent(qint64 stamp) const;
    void prepareDwd(const QDateTime &now,quint64 token);
    void listHour(const QDateTime &hour,bool fallback,quint64 token);
    void downloadNext(quint64 token);
    void pruneFrames();
    void finish(const QString &status);
    bool loadCache();
    bool saveImage(const QImage &image,qint64 observed);
    QString cacheDir() const;
    QString cacheDir(bool dwd) const;
    QNetworkAccessManager m_network;
    QPointer<QNetworkReply> m_reply;
    QFutureWatcher<Opera::Decoded> m_worker;
    std::shared_ptr<std::atomic_bool> m_cancel;
    QMap<qint64, QUrl> m_frames;
    qint64 m_selected=0;
    QList<Candidate> m_candidates;
    bool m_history=false,m_dwd=true,m_regional=true,m_requestAfterWorker=false;
    int m_sourceMode=0,m_dwdCollected=0;
    int m_failures=0;
    QString m_status;
    bool m_busy=false,m_enabled=false,m_ecoMode=false,m_workerActive=false;
    qint64 m_lastRequest[2]{},m_lastHistoryRequest[2]{};
    quint64 m_generation=0;
};
}
