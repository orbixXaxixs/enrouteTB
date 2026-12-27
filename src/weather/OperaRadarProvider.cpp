// SPDX-License-Identifier: GPL-3.0-or-later
#include "weather/OperaRadarProvider.h"
#include <QBuffer>
#include <QDir>
#include <QFile>
#include <QImageReader>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrlQuery>
#include <QTimeZone>
#include <QXmlStreamReader>
#include <QtConcurrentRun>

using namespace Weather;
namespace {
constexpr qint64 maxAge=30*60,maxCache=4*1024*1024;
const QUrl bucket(QStringLiteral("https://s3.r1.cloud.eumetsat.int/openradar-24h/"));
bool fresh(qint64 stamp){const auto age=QDateTime::currentSecsSinceEpoch()-stamp;return stamp>0&&age>=0&&age<=maxAge;}
}
OperaRadarProvider::OperaRadarProvider(QObject *parent):QObject(parent) {
    // Default OFF. No disk reads, timers, requests or worker on application start.
    m_status=tr("Radar disabled");
}
OperaRadarProvider::~OperaRadarProvider(){
    if(m_cancel)m_cancel->store(true);
    if(m_reply){m_reply->disconnect(this);m_reply->abort();}
    m_worker.waitForFinished();
}
bool OperaRadarProvider::available() const {
#ifdef ENROUTE_HAVE_HDF5
    return true;
#else
    return false;
#endif
}
QString OperaRadarProvider::cacheDir() const {
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation)+"/opera-direct-v1";
}
void OperaRadarProvider::setEnabled(bool value){
    if(value==m_enabled)return;
    if(value&&!available()){m_status=tr("Direct radar decoder not included in this build");emit changed();return;}
    m_enabled=value;
    if(!value){cancel();m_imageUrl=QUrl();m_observed=0;m_status=tr("Radar disabled");}
    else {m_status=loadCache()?tr("Cached OPERA observation"):tr("Radar enabled — download when needed");}
    emit changed();
}
void OperaRadarProvider::setEcoMode(bool value){
    if(value==m_ecoMode)return;
    m_ecoMode=value;emit changed();
}
void OperaRadarProvider::cancel(){
    ++m_generation;
    if(m_cancel)m_cancel->store(true);
    // Invalidate before abort; finished signals can be synchronous.
    if(m_reply){auto *reply=m_reply.data();m_reply.clear();reply->abort();}
    m_busy=false;
    m_status=m_enabled?tr("Radar download paused"):tr("Radar disabled");
    emit changed();
}
void OperaRadarProvider::finish(const QString &status){
    m_busy=false;m_status=status;emit changed();
}
bool OperaRadarProvider::saveImage(const QImage &image,qint64 observed){
    if(!fresh(observed)||observed<m_observed||image.isNull()||!QDir().mkpath(cacheDir()))return false;
    QByteArray png;QBuffer buffer(&png);buffer.open(QIODevice::WriteOnly);
    if(!image.save(&buffer,"PNG")||png.size()>maxCache)return false;
    QJsonObject envelope{{"observed",static_cast<double>(observed)},{"image",QString::fromLatin1(png.toBase64())}};
    const auto json=QJsonDocument(envelope).toJson(QJsonDocument::Compact);
    if(json.size()>maxCache)return false;
    const auto path=cacheDir()+"/rate-"+QString::number(observed)+".png";
    QSaveFile file(path);
    if(!file.open(QIODevice::WriteOnly)||file.write(png)!=png.size()||!file.commit())return false;
    QSaveFile cache(cacheDir()+"/snapshot.json");
    if(!cache.open(QIODevice::WriteOnly)||cache.write(json)!=json.size()||!cache.commit())return false;
    m_imageUrl=QUrl::fromLocalFile(path);m_observed=observed;
    const QDir dir(cacheDir());
    for(const auto &name:dir.entryList({"rate-*.png"},QDir::Files))
        if(dir.filePath(name)!=path)QFile::remove(dir.filePath(name));
    return true;
}
bool OperaRadarProvider::loadCache(){
    QFile file(cacheDir()+"/snapshot.json");
    if(!file.open(QIODevice::ReadOnly)||file.size()>maxCache)return false;
    const auto object=QJsonDocument::fromJson(file.readAll()).object();
    const auto stamp=static_cast<qint64>(object.value("observed").toDouble());
    if(!fresh(stamp))return false;
    const auto png=QByteArray::fromBase64Encoding(object.value("image").toString().toLatin1(),QByteArray::AbortOnBase64DecodingErrors);
    if(!png)return false;
    QBuffer buf;buf.setData(png.decoded);buf.open(QIODevice::ReadOnly);QImageReader reader(&buf,"PNG");
    const auto size=reader.size();
    if(size.width()!=size.height()||(size.width()!=480&&size.width()!=960))return false;
    const auto image=reader.read();
    return !image.isNull()&&saveImage(image,stamp);
}
void OperaRadarProvider::get(const QUrl &url,qint64 max,quint64 token,std::function<void(QByteArray,bool)> done){
    if(!m_enabled||token!=m_generation)return;
    QNetworkRequest req(url);
    req.setTransferTimeout(30000);
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    req.setHeader(QNetworkRequest::UserAgentHeader,QStringLiteral("EnrouteTB-OPERA/1"));
    auto *reply=m_network.get(req);m_reply=reply;
    auto buffer=std::make_shared<QByteArray>();
    auto read=[reply,buffer,max]{
        if(buffer->size()+reply->bytesAvailable()>max){reply->abort();return;}
        buffer->append(reply->readAll());
    };
    connect(reply,&QNetworkReply::readyRead,this,read);
    connect(reply,&QNetworkReply::finished,this,[this,reply,buffer,token,read,done=std::move(done)]{
        if(reply->error()==QNetworkReply::NoError)read();
        const bool ok=reply->error()==QNetworkReply::NoError&&reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()==200;
        if(m_reply==reply)m_reply.clear();
        reply->deleteLater();
        if(token==m_generation&&m_enabled)done(std::move(*buffer),ok);
    });
}
void OperaRadarProvider::request(){
    if(!m_enabled||!available()||m_busy||m_workerActive)return;
    const auto now=QDateTime::currentDateTimeUtc();
    if(now.toSecsSinceEpoch()-m_lastRequest<120){m_status=tr("Wait two minutes between radar downloads");emit changed();return;}
    m_lastRequest=now.toSecsSinceEpoch();m_busy=true;m_status=tr("Checking public OPERA radar data");emit changed();
    listHour(now,false,++m_generation);
}
void OperaRadarProvider::listHour(const QDateTime &hour,bool fallback,quint64 token){
    auto url=bucket;
    QUrlQuery q;
    q.addQueryItem("list-type","2");
    q.addQueryItem("prefix",hour.toString("yyyy/MM/dd")+"/OPERA/COMP/OPERA@"+hour.toString("yyyyMMdd'T'HH"));
    url.setQuery(q);
    get(url,2*1024*1024,token,[this,hour,fallback,token](QByteArray body,bool ok){
        if(!ok){finish(tr("OPERA data unavailable; previous observation retained until expiry"));return;}
        QXmlStreamReader xml(body);
        const QRegularExpression pattern(R"(^(\d{4}/\d{2}/\d{2})/OPERA/COMP/OPERA@(\d{8}T\d{4})@0@RATE\.h5$)");
        QString best; qint64 stamp=0; bool truncated=false;
        while(!xml.atEnd()){
            xml.readNext();
            if(!xml.isStartElement())continue;
            if(xml.name()==QStringLiteral("IsTruncated"))truncated=xml.readElementText()=="true";
            else if(xml.name()==QStringLiteral("Key")){
                const auto key=xml.readElementText();const auto match=pattern.match(key);
                if(!match.hasMatch())continue;
                const auto parsed=QDateTime::fromString(match.captured(2),"yyyyMMdd'T'hhmm");
                const QDateTime time(parsed.date(),parsed.time(),QTimeZone::utc());
                const auto epoch=time.toSecsSinceEpoch();
                if(time.isValid()&&time.toString("yyyy/MM/dd")==match.captured(1)&&fresh(epoch)&&epoch>stamp){best=key;stamp=epoch;}
            }
        }
        if(xml.hasError()||truncated){finish(tr("Invalid OPERA catalogue"));return;}
        if(best.isEmpty()){
            if(!fallback){listHour(hour.addSecs(-3600),true,token);return;}
            finish(tr("No recent OPERA RATE observation"));return;
        }
        if(stamp<=m_observed&&fresh(static_cast<qint64>(m_observed))){finish(tr("Latest observation already cached"));return;}
        auto object=bucket;object.setPath(bucket.path()+best);
        m_status=tr("Downloading OPERA observation");emit changed();
        get(object,64*1024*1024,token,[this,stamp,token](QByteArray raw,bool success){
            if(!success){finish(tr("OPERA download failed"));return;}
            m_status=tr("Processing radar on device");emit changed();
            m_cancel=std::make_shared<std::atomic_bool>(false);
            const auto cancellation=m_cancel;
            const int resolution=m_ecoMode?480:960;
            m_workerActive=true;
            // A disabled or backgrounded radar discards any result and cancels row-by-row work.
            connect(&m_worker,&QFutureWatcher<Opera::Decoded>::finished,this,[this,token]{
                const auto result=m_worker.result();
                m_workerActive=false;
                m_worker.disconnect(this);
                if(!m_enabled||token!=m_generation)return;
                if(result.image.isNull()||!saveImage(result.image,result.observed)){
                    finish(tr("Radar processing failed: %1").arg(result.error));return;
                }
                finish(tr("OPERA observation ready"));
            });
            m_worker.setFuture(QtConcurrent::run([raw=std::move(raw),stamp,cancellation,resolution]{
                return Opera::decode(raw,stamp,cancellation,resolution);
            }));
        });
    });
}
void OperaRadarProvider::clearCache(){
    if(m_busy)return;
    QDir dir(cacheDir());
    for(const auto &name:dir.entryList({"snapshot.json","rate-*.png"},QDir::Files))QFile::remove(dir.filePath(name));
    m_imageUrl=QUrl();m_observed=0;m_status=tr("Radar cache cleared");emit changed();
}
