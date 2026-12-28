// SPDX-License-Identifier: GPL-3.0-or-later
#include "weather/OperaRadarProvider.h"
#include <QBuffer>
#include <QFileInfo>
#include <algorithm>
#include <cmath>
#include "weather/OperaRadarHistory.h"
#include "weather/OperaRadarSampling.h"
#include <QDir>
#include <QFile>
#include <QImageReader>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrlQuery>
#include <QTimeZone>
#include <QXmlStreamReader>
#include <QtConcurrentRun>

using namespace Weather;
namespace {
constexpr qint64 maxCache=12*1024*1024;
const QUrl bucket(QStringLiteral("https://s3.r1.cloud.eumetsat.int/openradar-24h/"));
const QUrl dwdBucket(QStringLiteral("https://opendata.dwd.de/weather/radar/radolan/ry/"));
bool fresh(qint64 stamp){return Opera::History::fresh(stamp,QDateTime::currentSecsSinceEpoch());}
bool historical(qint64 stamp){return Opera::History::historical(stamp,QDateTime::currentSecsSinceEpoch());}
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
    return cacheDir(m_dwd);
}
QString OperaRadarProvider::cacheDir(bool dwd) const {
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation)+(dwd?"/radar-dwd-ry-v1":"/opera-direct-v3");
}
bool OperaRadarProvider::freshCurrent(qint64 stamp) const {
    return Opera::History::within(stamp,QDateTime::currentSecsSinceEpoch(),currentMaxAge());
}
void OperaRadarProvider::setSourceMode(int mode){
    if(mode<0||mode>2||mode==m_sourceMode)return;
    m_sourceMode=mode;
    changeSource(preferredDwd(),true);
    emit changed();
}
void OperaRadarProvider::setRegionalView(bool regional){
    if(regional==m_regional)return;
    m_regional=regional;
    if(m_sourceMode==0)changeSource(preferredDwd(),true);
}
void OperaRadarProvider::changeSource(bool dwd,bool refresh){
    if(dwd==m_dwd)return;
    if(m_busy||m_workerActive)cancel();
    m_dwd=dwd;m_frames.clear();m_selected=0;
    const bool cached=m_enabled&&loadCache();
    m_status=!m_enabled?tr("Radar disabled"):(cached?tr("Cached %1 observation").arg(source()):tr("%1 selected — no current observation").arg(source()));
    emit changed();
    if(refresh&&m_enabled&&!cached){
        if(m_workerActive)m_requestAfterWorker=true;
        else startRequest(false);
    }
}
void OperaRadarProvider::setEnabled(bool value){
    if(value==m_enabled)return;
    if(value&&!available()){m_status=tr("Direct radar decoder not included in this build");emit changed();return;}
    if(value)changeSource(preferredDwd(),false);
    m_enabled=value;
    if(!value){cancel();m_frames.clear();m_selected=0;m_status=tr("Radar disabled");}
    else {m_status=loadCache()?tr("Cached %1 observation").arg(source()):tr("Radar enabled — download when needed");}
    emit changed();
}
void OperaRadarProvider::setEcoMode(bool value){
    if(value==m_ecoMode||m_busy||m_workerActive)return;
    m_ecoMode=value;
    // The old image would otherwise keep its resolution until its timestamp
    // expired. Invalidate the raster and reload once in the selected mode.
    clearCache();
    m_lastRequest[m_dwd]=0;m_lastHistoryRequest[m_dwd]=0;
    emit changed();
    if(m_enabled)request();
}
QUrl OperaRadarProvider::imageUrl() const {
    const auto stamp=static_cast<qint64>(selectedObserved());
    return stamp>0 ? m_frames.value(stamp) : QUrl();
}
double OperaRadarProvider::selectedObserved() const {
    if(!m_enabled||m_frames.isEmpty()||!freshCurrent(m_frames.lastKey()))return 0;
    if(m_selected && m_frames.contains(m_selected) && historical(m_selected))return m_selected;
    return m_frames.lastKey();
}
QVariantList OperaRadarProvider::frames() const {
    QVariantList list;
    if(!m_enabled||m_frames.isEmpty()||!freshCurrent(m_frames.lastKey()))return list;
    for(auto it=m_frames.cbegin();it!=m_frames.cend();++it)
        if(historical(it.key()))list.append(static_cast<double>(it.key()));
    return list;
}
void OperaRadarProvider::selectFrame(double stamp){
    if(!std::isfinite(stamp)||stamp<0||stamp>QDateTime::currentSecsSinceEpoch())return;
    const auto key=static_cast<qint64>(stamp);
    if(stamp!=0 && (!m_frames.contains(key)||!historical(key)))return;
    m_selected=key==observed()?0:key;emit changed();
}
void OperaRadarProvider::cancel(){
    ++m_generation;
    m_requestAfterWorker=false;
    m_candidates.clear();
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
void OperaRadarProvider::pruneFrames(){
    for(auto it=m_frames.begin();it!=m_frames.end();){
        if(!historical(it.key())||m_frames.size()>Opera::History::frameLimit(m_dwd,m_ecoMode)){
            QFile::remove(it.value().toLocalFile());it=m_frames.erase(it);
        }else ++it;
    }
    if(!m_frames.contains(m_selected))m_selected=0;
}
bool OperaRadarProvider::saveImage(const QImage &image,qint64 observed){
    if(!historical(observed)||image.isNull()||!QDir().mkpath(cacheDir()))return false;
    QByteArray png;QBuffer buffer(&png);buffer.open(QIODevice::WriteOnly);
    if(!image.save(&buffer,"PNG")||png.size()>maxCache)return false;
    const auto path=cacheDir()+"/rate-"+QString::number(observed)+".png";
    QSaveFile file(path);
    if(!file.open(QIODevice::WriteOnly)||file.write(png)!=png.size()||!file.commit())return false;
    m_frames.insert(observed,QUrl::fromLocalFile(path));
    pruneFrames();
    return true;
}
bool OperaRadarProvider::loadCache(){
    const QDir dir(cacheDir());
    const QRegularExpression pattern(R"(^rate-(\d{1,12})\.png$)");
    for(const auto &name:dir.entryList({"rate-*.png"},QDir::Files)){
        const auto match=pattern.match(name);
        const auto stamp=match.hasMatch()?match.captured(1).toLongLong():0;
        const auto path=dir.filePath(name);
        const QFileInfo info(path);
        if(!historical(stamp)||info.size()>maxCache||info.isSymLink()){QFile::remove(path);continue;}
        QImageReader reader(path,"PNG");
        const auto size=reader.size();
        if(size.width()!=size.height()||size.width()!=(m_ecoMode?Opera::ecoResolution:Opera::detailedResolution)||reader.read().isNull()){
            QFile::remove(path);continue;
        }
        m_frames.insert(stamp,QUrl::fromLocalFile(path));
    }
    pruneFrames();
    return freshCurrent(static_cast<qint64>(observed()));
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
    if(!m_enabled||m_busy||m_workerActive)return;
    // Retry preferred DWD on an explicit/automatic refresh after fallback.
    if(preferredDwd()!=m_dwd && QDateTime::currentSecsSinceEpoch()-m_lastRequest[preferredDwd()]>=120)
        changeSource(preferredDwd(),false);
    startRequest(false);
}
void OperaRadarProvider::requestHistory(){startRequest(true);}
void OperaRadarProvider::startRequest(bool history){
    if(!m_enabled||!available()||m_busy||m_workerActive)return;
    const auto now=QDateTime::currentDateTimeUtc();
    auto &lastRequest=history?m_lastHistoryRequest[m_dwd]:m_lastRequest[m_dwd];
    if(now.toSecsSinceEpoch()-lastRequest<120){m_status=tr("Wait two minutes between radar downloads");emit changed();return;}
    lastRequest=now.toSecsSinceEpoch();m_busy=true;m_history=history;m_failures=0;m_dwdCollected=0;
    m_candidates.clear();pruneFrames();
    m_status=tr("Checking public %1 radar data").arg(source());emit changed();
    const auto token=++m_generation;
    if(m_dwd)prepareDwd(now,token);
    else listHour(now,false,token);
}
void OperaRadarProvider::prepareDwd(const QDateTime &now,quint64 token){
    // Published fixed five-minute UTC filenames. No map coordinates leave the device.
    const qint64 latest=now.toSecsSinceEpoch()/300*300;
    const int frameCount=m_history?Opera::History::dwdHistoryCandidates:4;
    for(int i=0;i<frameCount;i++){
        const auto stamp=latest-300*i;
        const auto time=QDateTime::fromSecsSinceEpoch(stamp,QTimeZone::utc());
        if(m_history?historical(stamp):freshCurrent(stamp))
            m_candidates.append(Candidate(stamp,"raa01-ry_10000-"+time.toString("yyMMddhhmm")+"-dwd---bin.hdf5"));
    }
    downloadNext(token);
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
        const QRegularExpression pattern(R"(^([0-9]{4}/[0-9]{2}/[0-9]{2})/OPERA/COMP/OPERA@([0-9]{8}T[0-9]{4})@0@RATE\.h5$)");
        bool truncated=false;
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
                if(time.isValid()&&time.toString("yyyy/MM/dd")==match.captured(1)&&
                   (m_history?historical(epoch):fresh(epoch)))m_candidates.append(Candidate(epoch,key));
            }
        }
        if(xml.hasError()||truncated){finish(tr("Invalid OPERA catalogue"));return;}
        if(!fallback&&(m_history||m_candidates.isEmpty())){listHour(hour.addSecs(-3600),true,token);return;}
        std::sort(m_candidates.begin(),m_candidates.end(),[](const Candidate &a,const Candidate &b){return a.first>b.first;});
        m_candidates.erase(std::unique(m_candidates.begin(),m_candidates.end(),[](const Candidate &a,const Candidate &b){return a.first==b.first;}),m_candidates.end());
        if(m_candidates.isEmpty()||!fresh(m_candidates.first().first)){
            finish(tr("No recent OPERA RATE observation"));return;
        }
        while(m_candidates.size()>(m_history?Opera::History::frameLimit(m_dwd,m_ecoMode):1))m_candidates.removeLast();
        downloadNext(token);
    });
}
void OperaRadarProvider::downloadNext(quint64 token){
    if(!m_enabled||token!=m_generation)return;
    const auto limit=m_history?Opera::History::frameLimit(m_dwd,m_ecoMode):1;
    while(!m_candidates.isEmpty()){
        const auto stamp=m_candidates.first().first;
        if(!historical(stamp)||(m_dwd&&!m_history&&!freshCurrent(stamp))){
            m_candidates.removeFirst();continue;
        }
        if(!m_frames.contains(stamp))break;
        m_candidates.removeFirst();
        if(m_dwd&&++m_dwdCollected>=limit)break;
    }
    if(m_candidates.isEmpty()||(m_dwd&&m_dwdCollected>=limit)){
        if(m_dwd&&!freshCurrent(static_cast<qint64>(observed()))&&m_sourceMode==0&&m_regional){
            // Distinct source/cache/timestamp; never overlay stale DWD over OPERA.
            finish(tr("DWD unavailable — switching to OPERA"));
            changeSource(false,true);
            return;
        }
        if(m_dwd)
            finish(freshCurrent(static_cast<qint64>(observed()))?tr("DWD observations ready (%1 frames)").arg(m_frames.size()):tr("No recent DWD RY observation"));
        else finish(m_failures?tr("Radar download incomplete (%1 failed)").arg(m_failures):tr("OPERA observations ready"));
        return;
    }
    const auto candidate=m_candidates.takeFirst();
    const auto stamp=candidate.first;
    const auto base=m_dwd?dwdBucket:bucket;
    auto object=base;object.setPath(base.path()+candidate.second);
    m_status=tr("Downloading %1 observation (%2 UTC)").arg(source(),QDateTime::fromSecsSinceEpoch(stamp,QTimeZone::utc()).toString("HH:mm"));emit changed();
    get(object,64*1024*1024,token,[this,stamp,token](QByteArray raw,bool success){
        if(!success){++m_failures;downloadNext(token);return;}
        m_status=tr("Processing radar on device");emit changed();
        m_cancel=std::make_shared<std::atomic_bool>(false);
        const auto cancellation=m_cancel;
        const bool dwd=m_dwd;
        const int resolution=m_ecoMode?Opera::ecoResolution:Opera::detailedResolution;
        m_workerActive=true;
        connect(&m_worker,&QFutureWatcher<Opera::Decoded>::finished,this,[this,token]{
            const auto result=m_worker.result();
            m_workerActive=false;
            m_worker.disconnect(this);
            if(!m_enabled||token!=m_generation){
                if(m_enabled&&m_requestAfterWorker){m_requestAfterWorker=false;startRequest(false);}
                return;
            }
            if(result.image.isNull()||!saveImage(result.image,result.observed))++m_failures;
            else if(m_dwd)++m_dwdCollected;
            emit changed();
            downloadNext(token);
        });
        m_worker.setFuture(QtConcurrent::run([raw=std::move(raw),stamp,cancellation,resolution,dwd]{
            return Opera::decode(raw,stamp,cancellation,resolution,dwd);
        }));
    });
}
void OperaRadarProvider::clearCache(){
    if(m_busy)return;
    for(bool dwd:{false,true}){
        QDir dir(cacheDir(dwd));
        for(const auto &name:dir.entryList({"rate-*.png"},QDir::Files))QFile::remove(dir.filePath(name));
    }
    m_frames.clear();m_selected=0;m_status=tr("Radar cache cleared");emit changed();
}
