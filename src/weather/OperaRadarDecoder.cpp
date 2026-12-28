// SPDX-License-Identifier: GPL-3.0-or-later
#include "weather/OperaRadarDecoder.h"
#include "weather/OperaProjection.h"
#include "weather/OperaRadarPalette.h"
#include "weather/OperaRadarSampling.h"
#include <QDateTime>
#include <QTimeZone>
#include <QStringList>
#include <QHash>
#include <QRegularExpression>
#include <QTemporaryFile>
#include <algorithm>
#include <vector>
#include <cmath>
#ifdef ENROUTE_HAVE_HDF5
#include <hdf5.h>
#endif

using namespace Weather::Opera;
#ifdef ENROUTE_HAVE_HDF5
namespace {
struct Hid {
    hid_t id=-1;
    herr_t (*close)(hid_t)=nullptr;
    Hid(hid_t i,herr_t (*c)(hid_t)):id(i),close(c){}
    ~Hid(){if(id>=0&&close)close(id);}
    Hid(const Hid&)=delete; Hid& operator=(const Hid&)=delete;
    operator hid_t()const{return id;}
    bool ok()const{return id>=0;}
};

bool scalar(hid_t attr) {
    Hid space(H5Aget_space(attr),H5Sclose);
    return space.ok()&&H5Sget_simple_extent_npoints(space)==1;
}
QString str(hid_t object,const char *name) {
    Hid attr(H5Aopen(object,name,H5P_DEFAULT),H5Aclose);
    if(!attr.ok()||!scalar(attr))return {};
    Hid type(H5Aget_type(attr),H5Tclose);
    if(!type.ok()||H5Tget_class(type)!=H5T_STRING)return {};
    if(H5Tis_variable_str(type)>0){
        char *p=nullptr;
        if(H5Aread(attr,type,&p)<0||!p)return {};
        const QString result=QString::fromUtf8(p);
        H5free_memory(p);
        return result.size()<=1024?result.trimmed():QString();
    }
    const size_t n=H5Tget_size(type);
    if(n==0||n>1024)return {};
    QByteArray buf(static_cast<qsizetype>(n+1),'\0');
    if(H5Aread(attr,type,buf.data())<0)return {};
    return QString::fromUtf8(buf.constData()).trimmed();
}
double num(hid_t object,const char *name) {
    Hid attr(H5Aopen(object,name,H5P_DEFAULT),H5Aclose);
    double v=std::numeric_limits<double>::quiet_NaN();
    if(attr.ok()&&scalar(attr)&&H5Aread(attr,H5T_NATIVE_DOUBLE,&v)>=0)return v;
    return std::numeric_limits<double>::quiet_NaN();
}
// Never follow soft/external links in an untrusted HDF5 file.
bool hard(hid_t root,const QByteArray &path) {
    QByteArray current;
    for(const auto &part:path.split('/')){
        if(part.isEmpty())continue;
        current+='/';current+=part;
        H5L_info2_t info{};
        if(H5Lget_info2(root,current.constData(),&info,H5P_DEFAULT)<0||info.type!=H5L_TYPE_HARD)return false;
    }
    return true;
}
bool projection(const QString &definition,Projection &p,bool dwd) {
    QHash<QString,QString> tags;
    for(const auto &token:definition.split(QRegularExpression("\\s+"),Qt::SkipEmptyParts)){
        if(!token.startsWith('+'))return false;
        const int sep=token.indexOf('=');
        const QString key=sep<0?token.mid(1):token.mid(1,sep-1);
        if(tags.contains(key))return false;
        tags[key]=sep<0?QString():token.mid(sep+1);
    }
    if(tags.value("proj")!=(dwd?"stere":"laea")||tags.value("units","m")!="m")return false;
    p.stereographic=dwd;
    QStringList allowed{"proj","lat_0","lon_0","x_0","y_0","units","ellps","datum","R","a","b","no_defs","type","axis"};
    if(dwd)allowed.append("lat_ts");
    for(auto it=tags.cbegin();it!=tags.cend();++it)if(!allowed.contains(it.key()))return false;
    if(tags.value("axis","enu")!="enu"||tags.value("type","crs")!="crs")return false;
    auto read=[&](const char *name,double &v,bool required){
        if(!tags.contains(name))return !required;
        bool ok=false;v=tags.value(name).toDouble(&ok);return ok&&std::isfinite(v);
    };
    if(!read("lat_0",p.lat0,true)||!read("lon_0",p.lon0,true)||
       !read("x_0",p.x0,false)||!read("y_0",p.y0,false))return false;
    if(tags.contains("datum")&&tags.value("datum")!="WGS84")return false;
    if(tags.contains("ellps")){
        if(tags.value("ellps")=="GRS80")p.b=6356752.314140356;
        else if(tags.value("ellps")!="WGS84")return false;
    }else if(!tags.contains("datum")&&!tags.contains("R")&&!tags.contains("a"))return false;
    if(tags.contains("R")){
        if(tags.contains("a")||tags.contains("b")||tags.contains("datum")||tags.contains("ellps"))return false;
        if(!read("R",p.a,true))return false;p.b=p.a;
    }else if(tags.contains("a")||tags.contains("b")){
        if(tags.contains("ellps")||tags.contains("datum")||!read("a",p.a,true)||!read("b",p.b,true))return false;
    }
    if(dwd){
        // Reject unrecognised DWD grid definitions rather than guessing.
        if(!read("lat_ts",p.latTs,true)||p.lat0!=90||p.latTs!=60||p.lon0!=10||
           std::abs(p.a-6378137)>0.01||std::abs(p.b-6356752.31424518)>0.01||
           std::abs(p.x0)>1e7||std::abs(p.y0)>1e7)return false;
        return true;
    }
    return std::abs(p.lat0)<89&&std::abs(p.lon0)<=180&&p.a>6000000&&p.a<7000000&&p.b>6000000&&p.b<=p.a;
}
QRgb color(double value){
    const auto c=radarColor(value);
    return qRgba(c.r,c.g,c.b,c.a);
}
}
#endif
Decoded Weather::Opera::decode(const QByteArray &bytes,qint64 expected,const std::shared_ptr<std::atomic_bool> &cancel,int resolution,bool dwd) {
#ifndef ENROUTE_HAVE_HDF5
    Q_UNUSED(bytes);Q_UNUSED(expected);Q_UNUSED(cancel);Q_UNUSED(resolution);Q_UNUSED(dwd);
    return {{},0,QStringLiteral("HDF5 decoder unavailable in this build")};
#else
    auto fail=[](const char *message){return Decoded{{},0,QString::fromLatin1(message)};};
    if(cancel->load()||bytes.isEmpty()||bytes.size()>64*1024*1024||resolution<256||resolution>maxRenderedResolution)return fail("Cancelled or invalid file");
    // Run only on a single worker. Disable dynamic filter plugins and automatic diagnostics.
    H5PLset_loading_state(0);
    H5Eset_auto2(H5E_DEFAULT,nullptr,nullptr);
    QTemporaryFile temp;
    if(!temp.open()||temp.write(bytes)!=bytes.size()||!temp.flush())return fail("Cannot stage radar file");
    const auto filename=temp.fileName().toUtf8();
    temp.close();
    Hid file(H5Fopen(filename.constData(),H5F_ACC_RDONLY,H5P_DEFAULT),H5Fclose);
    if(!file.ok()||!hard(file,"/what")||!hard(file,"/where"))return fail("Not a valid ODIM composite");
    Hid what(H5Gopen2(file,"/what",H5P_DEFAULT),H5Gclose),where(H5Gopen2(file,"/where",H5P_DEFAULT),H5Gclose);
    if(!what.ok()||!where.ok())return fail("Missing ODIM metadata");
    const auto parsed=QDateTime::fromString(str(what,"date")+str(what,"time"),"yyyyMMddhhmmss");
    const QDateTime stamp(parsed.date(),parsed.time(),QTimeZone::utc());
    if(!stamp.isValid()||std::abs(stamp.toSecsSinceEpoch()-expected)>60)return fail("Observation timestamp mismatch");
    Projection proj;
    if(!projection(str(where,"projdef"),proj,dwd))return fail("Unsupported radar projection");
    const double xs=num(where,"xscale"),ys=num(where,"yscale"),nx=num(where,"xsize"),ny=num(where,"ysize");
    if(!(xs>=100&&xs<=10000&&ys>=100&&ys<=10000&&nx>=1&&ny>=1&&nx<=5000&&ny<=5000&&nx*ny<=6000000&&std::floor(nx)==nx&&std::floor(ny)==ny))
        return fail("Invalid ODIM grid size");
    const int width=static_cast<int>(nx),height=static_cast<int>(ny);
    if(dwd&&(width!=1100||height!=1200||xs!=1000||ys!=1000||str(what,"object")!="COMP"||!str(what,"source").startsWith("ORG:78,")))return fail("Unsupported DWD RY grid");
    auto corner=[&](const QByteArray &prefix){return proj.forward(num(where,(prefix+"_lat").constData()),num(where,(prefix+"_lon").constData()));};
    const auto ll=corner("LL"),ul=corner("UL"),ur=corner("UR"),lr=corner("LR");
    if(!std::isfinite(ll.first+ll.second+ul.first+ul.second+ur.first+ur.second+lr.first+lr.second)||
       std::abs(ll.first-ul.first)>2*xs||std::abs(lr.first-ur.first)>2*xs||
       std::abs(ll.second-lr.second)>2*ys||std::abs(ul.second-ur.second)>2*ys||
       std::abs(ur.first-ul.first-nx*xs)>2*xs||std::abs(ul.second-ll.second-ny*ys)>2*ys)
        return fail("ODIM corner and resolution mismatch");
    const double left=(ll.first+ul.first)/2,top=(ul.second+ur.second)/2;
    QByteArray ratePath;
    // The documented ODIM dataset/data hierarchy. Fail closed if there are multiple RATE planes.
    for(int i=1;i<=16;i++)for(int j=1;j<=16;j++){
        QByteArray base="/dataset"+QByteArray::number(i)+"/data"+QByteArray::number(j);
        if(!hard(file,base+"/what"))continue;
        Hid metadata(H5Gopen2(file,(base+"/what").constData(),H5P_DEFAULT),H5Gclose);
        if(metadata.ok()&&str(metadata,"quantity")=="RATE"){
            if(!ratePath.isEmpty())return fail("Multiple RATE planes");
            ratePath=base;
        }
    }
    if(ratePath.isEmpty()||!hard(file,ratePath+"/data"))return fail("RATE plane missing");
    if(dwd){
        const auto dsWhat=ratePath.left(ratePath.lastIndexOf("/data"))+"/what";
        if(!hard(file,dsWhat))return fail("Missing DWD RY product metadata");
        Hid ds(H5Gopen2(file,dsWhat.constData(),H5P_DEFAULT),H5Gclose);
        if(!ds.ok()||str(ds,"prodname")!="RY"||str(ds,"product")!="COMP")return fail("Not a DWD RY rate product");
    }
    Hid info(H5Gopen2(file,(ratePath+"/what").constData(),H5P_DEFAULT),H5Gclose);
    Hid data(H5Dopen2(file,(ratePath+"/data").constData(),H5P_DEFAULT),H5Dclose);
    if(!info.ok()||!data.ok())return fail("Cannot open RATE plane");
    Hid properties(H5Dget_create_plist(data),H5Pclose);
    if(!properties.ok()||H5Pget_external_count(properties)!=0||H5Pget_layout(properties)==H5D_VIRTUAL)return fail("External data not permitted");
    Hid space(H5Dget_space(data),H5Sclose),type(H5Dget_type(data),H5Tclose);
    hsize_t dims[2]{};
    if(!space.ok()||!type.ok()||H5Sget_simple_extent_ndims(space)!=2||H5Sget_simple_extent_dims(space,dims,nullptr)<0||
       dims[0]!=static_cast<hsize_t>(height)||dims[1]!=static_cast<hsize_t>(width)||
       (H5Tget_class(type)!=H5T_INTEGER&&H5Tget_class(type)!=H5T_FLOAT))return fail("Invalid RATE array");
    const double gain=num(info,"gain"),offset=num(info,"offset"),nodata=num(info,"nodata"),undetect=num(info,"undetect");
    if(!std::isfinite(gain+offset+nodata+undetect)||gain<=0||nodata==undetect)return fail("Invalid RATE scaling");
    std::vector<double> raw(static_cast<size_t>(width)*height);
    if(cancel->load()||H5Dread(data,H5T_NATIVE_DOUBLE,H5S_ALL,H5S_ALL,H5P_DEFAULT,raw.data())<0)return fail("RATE decode failed");
    // Convert raw codes once. Nodata remains NaN and undetect is valid dry.
    for(size_t i=0;i<raw.size();++i){
        if(i%4096==0&&cancel->load())return fail("Cancelled");
        const auto code=raw[i];
        const auto rate=code==undetect?0:code*gain+offset;
        raw[i]=(code!=nodata&&std::isfinite(rate)&&rate>=0)?rate:std::numeric_limits<double>::quiet_NaN();
    }
    QImage image(resolution,resolution,QImage::Format_ARGB32);
    if(image.isNull())return fail("Insufficient memory");
    // DWD needs local bounds for its native 1 km detail. OPERA keeps Europe bounds.
    const double north=dwd?57:73,south=dwd?44:28,west=dwd?0:-25,east=dwd?20:45;
    const double yNorth=mercatorY(north),ySouth=mercatorY(south);
    size_t valid=0;
    for(int row=0;row<resolution;row++){
        if(cancel->load())return fail("Cancelled");
        const double lat=inverseMercatorY(yNorth+(ySouth-yNorth)*(row+0.5)/resolution);
        auto *line=reinterpret_cast<QRgb*>(image.scanLine(row));
        for(int col=0;col<resolution;col++){
            const double lon=west+(east-west)*(col+0.5)/resolution;
            const auto [x,y]=proj.forward(lat,lon);
            double value=std::numeric_limits<double>::quiet_NaN();
            if(std::isfinite(x+y)&&x>=left&&x<left+nx*xs&&y<=top&&y>top-ny*ys){
                value=displayRate(raw.data(),width,height,(x-left)/xs,(top-y)/ys);
                if(std::isfinite(value)&&value>=0)valid++;
            }
            line[col]=color(value);
        }
    }
    if(valid==0)return fail("No valid precipitation coverage");
    return {image,stamp.toSecsSinceEpoch(),{}};
#endif
}
