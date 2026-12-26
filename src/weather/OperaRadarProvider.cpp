// SPDX-License-Identifier: GPL-3.0-or-later
#include "weather/OperaRadarProvider.h"
#include <QBuffer>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QImageReader>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QStandardPaths>
#include <cmath>

using namespace Weather;
namespace {
constexpr qint64 maxBytes=4*1024*1024;
constexpr qint64 maxAge=30*60;
}

OperaRadarProvider::OperaRadarProvider(QObject *parent):QObject(parent) {
    QFile cache(cacheDir()+"/snapshot.json");
    if (cache.open(QIODevice::ReadOnly) && cache.size()<=maxBytes && load(cache.readAll(),false))
        m_status=tr("Cached OPERA observation");
}
QString OperaRadarProvider::cacheDir() const {
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation)+"/opera-radar";
}
bool OperaRadarProvider::load(const QByteArray &bytes,bool persist) {
    if (bytes.size()>maxBytes) return false;
    const auto doc=QJsonDocument::fromJson(bytes);
    if (!doc.isObject()) return false;
    const auto o=doc.object();
    const double observed=o.value("observed").toDouble();
    const auto now=QDateTime::currentSecsSinceEpoch();
    const QJsonArray bounds{-25.0,28.0,45.0,73.0};
    if (o.value("version").toInt()!=1 || o.value("source").toString()!="EUMETNET OPERA RATE"
        || o.value("license").toString()!="CC BY 4.0" || o.value("bounds").toArray()!=bounds
        || !std::isfinite(observed) || observed>now || now-observed>maxAge || observed<m_observed)
        return false;
    const auto decoded=QByteArray::fromBase64Encoding(o.value("image").toString().toLatin1(),QByteArray::AbortOnBase64DecodingErrors);
    if (!decoded) return false;
    QBuffer buffer;
    buffer.setData(decoded.decoded);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer,"PNG");
    if (reader.size()!=QSize(960,960) || reader.read().isNull()) return false;
    if (!QDir().mkpath(cacheDir())) return false;
    const QString png=cacheDir()+"/rate-"+QString::number(static_cast<qint64>(observed))+".png";
    QSaveFile image(png);
    if (!image.open(QIODevice::WriteOnly) || image.write(decoded.decoded)!=decoded.decoded.size() || !image.commit())
        return false;
    if (persist) {
        QSaveFile snapshot(cacheDir()+"/snapshot.json");
        if (!snapshot.open(QIODevice::WriteOnly) || snapshot.write(bytes)!=bytes.size() || !snapshot.commit()) {
            if (m_imageUrl.toLocalFile()!=png) QFile::remove(png);
            return false;
        }
    }
    m_imageUrl=QUrl::fromLocalFile(png);
    m_observed=observed;
    const QDir dir(cacheDir());
    for (const auto &name:dir.entryList({"rate-*.png"},QDir::Files))
        if (dir.filePath(name)!=png) QFile::remove(dir.filePath(name));
    return true;
}
void OperaRadarProvider::request(const QUrl &endpoint) {
    if (m_busy) return;
    if (!endpoint.isValid() || endpoint.scheme()!="https" || endpoint.host().isEmpty()
        || !endpoint.userInfo().isEmpty() || endpoint.hasFragment()) {
        m_status=tr("Enter the HTTPS URL of the OPERA snapshot service"); emit changed(); return;
    }
    const auto now=QDateTime::currentSecsSinceEpoch();
    if (now-m_lastRequest<60) {
        m_status=tr("Wait one minute between radar downloads"); emit changed(); return;
    }
    m_lastRequest=now;
    m_busy=true; m_status=tr("Downloading OPERA observation"); emit changed();
    QNetworkRequest req(endpoint);
    req.setTransferTimeout(30000);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    auto *reply=m_network.get(req);
    connect(reply,&QNetworkReply::downloadProgress,this,[reply](qint64 n,qint64){
        if (n>maxBytes) reply->abort();
    });
    connect(reply,&QNetworkReply::finished,this,[this,reply]{
        const auto bytes=reply->readAll();
        const bool ok=reply->error()==QNetworkReply::NoError
            && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()==200 && load(bytes,true);
        m_status=ok?tr("OPERA observation downloaded"):tr("Radar download failed, stale or invalid; previous observation retained until expiry");
        reply->deleteLater(); m_busy=false; emit changed();
    });
}
void OperaRadarProvider::clearCache() {
    if (m_busy) return;
    QDir dir(cacheDir());
    for (const auto &name:dir.entryList({"snapshot.json","rate-*.png"},QDir::Files))
        QFile::remove(dir.filePath(name));
    m_imageUrl=QUrl(); m_observed=0; m_status=tr("Radar cache cleared"); emit changed();
}
