// SPDX-License-Identifier: GPL-3.0-or-later
#include "FlightPlanningReport.h"
#include <QBuffer>
#include <QFont>
#include <QFontMetricsF>
#include <QLocale>
#include <QMarginsF>
#include <QPageLayout>
#include <QPageSize>
#include <QPdfWriter>
#include <QTextDocument>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QPainter>
#include <QPainterPath>
#include <QImage>
#include <QHash>
#include <QUrl>
#include <algorithm>
#include <limits>
#include <cmath>

QByteArray FlightPlanningReport::render(const QString &text) const
{
    if (text.isEmpty() || text.size() > 2000000)
        return {};
    QByteArray bytes;
    QBuffer buffer(&bytes);
    if (!buffer.open(QIODevice::WriteOnly))
        return {};
    {
        QPdfWriter writer(&buffer);
        writer.setPageSize(QPageSize(QPageSize::A4));
        writer.setPageMargins(QMarginsF(15, 15, 15, 15), QPageLayout::Millimeter);
        writer.setResolution(96);
        writer.setTitle(QStringLiteral("EnrouteTB Flugplanungsentwurf"));
        QTextDocument doc;
        QFont font;
        font.setPointSize(10);
        doc.setDefaultFont(font);
        doc.setPlainText(text);
        doc.print(&writer);
    }
    return bytes.startsWith("%PDF-") ? bytes : QByteArray{};
}

namespace {
QImage renderPlot(const QJsonObject& plot)
{
    const auto series = plot.value(QStringLiteral("series")).toArray();
    double xmin=std::numeric_limits<double>::infinity(), ymin=xmin, xmax=-xmin, ymax=-xmin;
    auto valid=[](const QJsonArray& p) {
        return p.size()==2 && p.at(0).isDouble() && p.at(1).isDouble()
            && std::isfinite(p.at(0).toDouble()) && std::isfinite(p.at(1).toDouble());
    };
    for (const auto& entry : series) {
        for (const auto& value : entry.toObject().value(QStringLiteral("points")).toArray()) {
            const auto pt=value.toArray();
            if (!valid(pt)) continue;
            const double x=pt.at(0).toDouble(), y=pt.at(1).toDouble();
            xmin=std::min(xmin,x); xmax=std::max(xmax,x);
            ymin=std::min(ymin,y); ymax=std::max(ymax,y);
        }
    }
    if (!std::isfinite(xmin) || !std::isfinite(ymin)) return {};
    const double dx=std::max(1.0,xmax-xmin)*0.07, dy=std::max(1.0,ymax-ymin)*0.10;
    xmin-=dx; xmax+=dx; ymin-=dy; ymax+=dy;
    const bool profile=plot.value(QStringLiteral("profile")).toBool();
    if(profile){
        xmin=0;xmax=std::max(0.01,plot.value(QStringLiteral("total")).toDouble(xmax));
        ymin=std::min(0.0,std::floor(ymin/1000)*1000);
        ymax=std::max(5000.0,std::ceil((ymax+500)/1000)*1000);
    }
    if (plot.value(QStringLiteral("xlabel")).toString().startsWith(QStringLiteral("Ost"))) {
        // Equal horizontal/vertical distance scale for the schematic route.
        const double ratio=810.0/235.0;
        const double middleX=(xmin+xmax)/2, middleY=(ymin+ymax)/2;
        const double spanX=std::max(xmax-xmin,(ymax-ymin)*ratio), spanY=spanX/ratio;
        xmin=middleX-spanX/2; xmax=middleX+spanX/2;
        ymin=middleY-spanY/2; ymax=middleY+spanY/2;
    }
    QImage image(900,profile?340:320,QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::white);
    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    QFont font; font.setPixelSize(13); painter.setFont(font);
    const QRectF box(65,30,810,235);
    const auto point=[&](double x,double y) {
        return QPointF(box.left()+box.width()*(x-xmin)/(xmax-xmin),
                       box.bottom()-box.height()*(y-ymin)/(ymax-ymin));
    };
    // Draw the same clipped bands as the app, before axes/flight path.
    QList<QPair<QRectF,QJsonObject>> labels;
    if(profile){
        painter.save();painter.setClipRect(box);
        for(const auto& item:plot.value(QStringLiteral("bands")).toArray()){
            const auto band=item.toObject();const auto parts=band.value(QStringLiteral("parts")).toArray();
            QColor edge(band.value(QStringLiteral("color")).toString());if(!edge.isValid())continue;
            QColor fill=edge;fill.setAlpha(32);
            QRectF extent;bool have=false;
            QPen pen(edge,1.3);
            if(band.value(QStringLiteral("echo")).toBool())pen.setStyle(Qt::DashLine);
            for(qsizetype partIndex=0;partIndex<parts.size();++partIndex){
                const auto p=parts.at(partIndex).toObject();
                const double lo=p.value(QStringLiteral("lo")).toDouble(),hi=p.value(QStringLiteral("hi")).toDouble(),
                    l=p.value(QStringLiteral("left")).toDouble(),r=p.value(QStringLiteral("right")).toDouble();
                if(hi<=ymin||lo>=ymax||hi<=lo||r<=l)continue;
                const QRectF rect(point(l,std::min(hi,ymax)),point(r,std::max(lo,ymin)));
                painter.fillRect(rect,fill);painter.setPen(pen);
                if(p.value(QStringLiteral("drawLo")).toBool(true)&&lo>=ymin)painter.drawLine(point(l,lo),point(r,lo));
                if(p.value(QStringLiteral("drawHi")).toBool(true)&&hi<=ymax)painter.drawLine(point(l,hi),point(r,hi));
                if(!band.value(QStringLiteral("echo")).toBool()&&(partIndex==0||partIndex==parts.size()-1)){
                    // Only the original start/end boundary; not each sample.
                    if(partIndex==0)painter.drawLine(rect.topLeft(),rect.bottomLeft());
                    if(partIndex==parts.size()-1)painter.drawLine(rect.topRight(),rect.bottomRight());
                }
                if(!have){extent=rect;have=true;}
                else extent=QRectF(QPointF(std::min(extent.left(),rect.left()),std::max(extent.top(),rect.top())),
                    QPointF(std::max(extent.right(),rect.right()),std::min(extent.bottom(),rect.bottom())));
            }
            if(have&&extent.isValid())labels.append({extent.intersected(box),band});
        }
        painter.restore();
    }
    for (int i=0;i<=4;++i) {
        const double x=xmin+(xmax-xmin)*i/4, y=ymin+(ymax-ymin)*i/4;
        const auto p=point(x,y);
        painter.setPen(QColor("#dce6e6"));
        painter.drawLine(QPointF(p.x(),box.top()),QPointF(p.x(),box.bottom()));
        painter.drawLine(QPointF(box.left(),p.y()),QPointF(box.right(),p.y()));
        painter.setPen(QColor("#526567"));
        painter.drawText(QRectF(p.x()-45,box.bottom()+3,90,20),Qt::AlignHCenter,QString::number(x,'f',0));
        painter.drawText(QRectF(0,p.y()-10,60,20),Qt::AlignRight|Qt::AlignVCenter,QString::number(y,'f',0));
    }
    painter.drawText(QRectF(65,0,810,24),Qt::AlignLeft,plot.value(QStringLiteral("ylabel")).toString());
    painter.drawText(QRectF(65,profile?312:287,810,25),Qt::AlignHCenter,plot.value(QStringLiteral("xlabel")).toString());
    painter.save(); painter.setClipRect(box);
    if(profile){
        // High priority labels first; no label when it cannot fit a region.
        std::sort(labels.begin(),labels.end(),[](const auto& a,const auto& b){return a.second.value(QStringLiteral("priority")).toInt()>b.second.value(QStringLiteral("priority")).toInt();});
        QList<QRectF> occupied;
        for(const auto& item:labels){
            const auto extent=item.first;const auto band=item.second;
            if(extent.width()<24||extent.height()<15)continue;
            const QFontMetricsF fm(font);
            const QString title=fm.elidedText(band.value(QStringLiteral("name")).toString(),Qt::ElideRight,int(extent.width()-6));
            const QString bounds=fm.elidedText(band.value(QStringLiteral("lower")).toString()+QStringLiteral(" – ")+band.value(QStringLiteral("upper")).toString(),Qt::ElideRight,int(extent.width()-6));
            QRectF label(extent.left()+3,extent.top()+2,std::min(extent.width()-6,std::max(fm.horizontalAdvance(title),fm.horizontalAdvance(bounds))+2),extent.height()>31?29:15);
            bool collision=false;
            for(const auto& old:occupied)if(old.intersects(label)){collision=true;break;}
            if(collision)continue;
            occupied.append(label);
            painter.setPen(QColor(band.value(QStringLiteral("color")).toString()));
            painter.drawText(label.adjusted(0,0,0,-(label.height()>15?14:0)),Qt::AlignTop|Qt::AlignLeft,title);
            if(label.height()>15)painter.drawText(label.adjusted(0,14,0,0),Qt::AlignTop|Qt::AlignLeft,bounds);
        }
        double last=-1000;
        for(const auto& row:plot.value(QStringLiteral("clouds")).toArray()){
            const auto o=row.toObject();const double x=point(o.value(QStringLiteral("distance")).toDouble(),0).x();
            if(x-last<23)continue;last=x;
            if(o.value(QStringLiteral("status")).toString()==QStringLiteral("unknown")){
                painter.setPen(QColor("#ad762e"));painter.drawText(QPointF(x,box.top()+14),QStringLiteral("?"));continue;
            }
            for(const auto& entry:o.value(QStringLiteral("layers")).toArray()){
                const auto layer=entry.toObject();const double ft=layer.value(QStringLiteral("baseFt")).toDouble(-1);
                if(ft<ymin||ft>ymax)continue;
                const double y=point(0,ft).y();
                const QString amount=layer.value(QStringLiteral("amount")).toString(),type=layer.value(QStringLiteral("type")).toString();
                painter.setPen(QColor("#75889a"));painter.drawLine(QPointF(x-7,y),QPointF(x+7,y));
                if(!type.isEmpty()||amount==QStringLiteral("VV")){
                    painter.setPen(QColor("#a15327"));painter.drawText(QPointF(x-8,y-4),type.isEmpty()?amount:type);continue;
                }
                const int count=amount==QStringLiteral("OVC")?4:amount==QStringLiteral("BKN")?3:amount==QStringLiteral("SCT")?2:1;
                QColor cloud("#8294a5");cloud.setAlpha(50+count*40);painter.setBrush(cloud);painter.setPen(Qt::NoPen);
                for(int j=0;j<count;++j)painter.drawEllipse(QPointF(x+(j-(count-1)/2.0)*5,y-4),4,4);
            }
        }
    }
    for (const auto& entry : series) {
        const auto obj=entry.toObject();
        QColor color(obj.value(QStringLiteral("color")).toString());
        if (!color.isValid()) color=Qt::black;
        QPen pen(color,3);
        if (obj.value(QStringLiteral("dashed")).toBool()) pen.setStyle(Qt::DashLine);
        painter.setPen(pen); painter.setBrush(color);
        QPainterPath path;
        bool started=false;
        for (const auto& value : obj.value(QStringLiteral("points")).toArray()) {
            const auto pt=value.toArray();
            if (!valid(pt)) {started=false;continue;}
            const auto pos=point(pt.at(0).toDouble(),pt.at(1).toDouble());
            if (!started) {path.moveTo(pos);started=true;} else path.lineTo(pos);
            if (obj.value(QStringLiteral("markers")).toBool()) painter.drawEllipse(pos,4,4);
        }
        if(profile&&obj.value(QStringLiteral("color")).toString()==QStringLiteral("#829958")){
            const auto pts=obj.value(QStringLiteral("points")).toArray();
            if(pts.size()>1){
                QPainterPath terrain=path;
                terrain.lineTo(point(pts.last().toArray().at(0).toDouble(),ymin));
                terrain.lineTo(point(pts.first().toArray().at(0).toDouble(),ymin));terrain.closeSubpath();
                painter.fillPath(terrain,QColor("#b7c493"));
            }
        }
        painter.strokePath(path,pen);
    }
    if(profile){
        painter.setBrush(Qt::white);painter.setPen(QColor("#b12c96"));const QFontMetricsF fm(font);
        QList<QRectF> used;
        auto mark=[&](const QJsonObject& p,const QString& name,bool dot){
            const double ft=p.value(QStringLiteral("ft")).toDouble(-1),at=p.value(QStringLiteral("at")).toDouble(-1);
            if(ft<ymin||ft>ymax||at<xmin||at>xmax)return;
            const auto pt=point(at,ft);
            if(dot)painter.drawEllipse(pt,4,4);
            QRectF rect(std::clamp(pt.x()-fm.horizontalAdvance(name)/2,box.left()+2,box.right()-fm.horizontalAdvance(name)-2),std::max(box.top()+2,pt.y()-19),fm.horizontalAdvance(name)+4,16);
            for(const auto& old:used)if(old.intersects(rect))return;
            used.append(rect);painter.drawText(rect,Qt::AlignCenter,name);
        };
        for(const auto& v:plot.value(QStringLiteral("phaseMarkers")).toArray()){const auto p=v.toObject();mark(p,p.value(QStringLiteral("name")).toString(),true);}
        for(const auto& v:plot.value(QStringLiteral("targets")).toArray()){const auto p=v.toObject();if(p.value(QStringLiteral("ft")).isDouble())mark(p,QString::number(p.value(QStringLiteral("ft")).toDouble(),'f',0)+QStringLiteral(" ft"),false);}
    }
    painter.restore();
    if(profile){
        painter.setPen(QColor("#284446"));const QFontMetricsF fm(font);QList<QRectF> used;
        const auto stations=plot.value(QStringLiteral("stations")).toArray();
        for(qsizetype i=0;i<stations.size();++i){
            const auto st=stations.at(i).toObject();const double x=point(st.value(QStringLiteral("at")).toDouble(),0).x();
            painter.setPen(QColor("#8da2a4"));painter.drawLine(QPointF(x,box.bottom()),QPointF(x,box.bottom()+5));
            painter.setPen(QColor("#284446"));
            QString label=fm.elidedText(st.value(QStringLiteral("name")).toString(),Qt::ElideRight,180);
            const double w=fm.horizontalAdvance(label)+4;
            QRectF rect(std::clamp(x-w/2,box.left(),box.right()-w),box.bottom()+20+(i%2)*14,w,15);
            bool collision=false;for(const auto& old:used)if(old.intersects(rect)){collision=true;break;}
            if(!collision){used.append(rect);painter.drawText(rect,Qt::AlignCenter,label);}
        }
    }
    painter.setPen(QColor("#b12c96"));
    for(const auto& v:plot.value(QStringLiteral("routeMarkers")).toArray()){
        const auto p=v.toObject();const auto pos=point(p.value(QStringLiteral("x")).toDouble(),p.value(QStringLiteral("y")).toDouble());
        QFontMetricsF fm(font);const auto label=fm.elidedText(p.value(QStringLiteral("name")).toString(),Qt::ElideRight,180);
        painter.drawText(QPointF(std::clamp(pos.x()+6,box.left(),box.right()-fm.horizontalAdvance(label)),std::max(pos.y()-7,box.top()+12)),label);
    }
    for(const auto& v:plot.value(QStringLiteral("cgMarkers")).toArray()){
        const auto p=v.toObject();const auto pos=point(p.value(QStringLiteral("x")).toDouble(),p.value(QStringLiteral("y")).toDouble());
        painter.drawText(QPointF(std::min(pos.x()+8,box.right()-45),std::max(pos.y()-5,box.top()+12)),p.value(QStringLiteral("name")).toString());
    }
    return image;
}

QImage renderRunway(const QJsonObject& r)
{
    const auto p=r.value(QStringLiteral("piste")).toObject();
    const double length=p.value(QStringLiteral("lengthM")).toDouble();
    if(length<=0)return {};
    const double scale=std::max({length,r.value(QStringLiteral("roll")).toDouble(),r.value(QStringLiteral("total")).toDouble(),
        r.value(QStringLiteral("tora")).toDouble(),r.value(QStringLiteral("toda")).toDouble()});
    const auto x=[&](double m){return 160.0+710*m/scale;};
    QImage image(900,170,QImage::Format_ARGB32_Premultiplied);image.fill(Qt::white);
    QPainter painter(&image);painter.setRenderHint(QPainter::Antialiasing);QFont font;font.setPixelSize(14);painter.setFont(font);
    painter.fillRect(QRectF(x(0),16,x(length)-x(0),22),QColor("#667d72"));
    painter.setPen(QPen(Qt::white,1.4,Qt::DashLine));painter.drawLine(QPointF(x(0),27),QPointF(x(length),27));
    painter.setPen(QPen(QColor("#c99c44"),2));painter.drawLine(QPointF(x(length/2),12),QPointF(x(length/2),42));
    for(const QString key:{QStringLiteral("thresholdM"),QStringLiteral("oppositeThresholdM")}){
        if(!p.value(key).isDouble())continue;
        const double m=p.value(key).toDouble();if(m<0||m>=length)continue;
        const double at=key==QStringLiteral("thresholdM")?m:length-m;
        painter.setPen(QPen(Qt::white,2));painter.drawLine(QPointF(x(at),16),QPointF(x(at),38));
    }
    painter.setPen(QColor("#20393d"));painter.drawText(5,30,QStringLiteral("RWY ")+p.value(QStringLiteral("id")).toString());
    const QStringList keys={QStringLiteral("roll"),QStringLiteral("total"),QStringLiteral("tora"),QStringLiteral("toda")};
    const QStringList labels={QStringLiteral("Rollstrecke"),QStringLiteral("Startstrecke"),QStringLiteral("TORA"),QStringLiteral("TODA")};
    for(int i=0;i<4;++i){
        const int y=55+i*23;const auto value=r.value(keys[i]);
        painter.setPen(QColor("#526567"));painter.drawText(5,y+11,labels[i]);
        if(!value.isDouble()||value.toDouble()<0){painter.drawText(162,y+11,QStringLiteral("—"));continue;}
        const double dist=value.toDouble();
        const auto color=i<2?QColor("#226d70"):QColor("#9ab3ad");
        painter.fillRect(QRectF(x(0),y,std::max(1.0,x(dist)-x(0)),14),color);
        painter.setPen(QColor("#20393d"));painter.drawText(QRectF(x(0)+4,y,705,15),Qt::AlignVCenter|Qt::AlignLeft,QString::number(dist,'f',0)+QStringLiteral(" m"));
    }
    return image;
}

QImage renderFuel(const QJsonObject& f)
{
    const double available=f.value(QStringLiteral("available")).toDouble(),trip=f.value(QStringLiteral("trip")).toDouble(),
        reserve=f.value(QStringLiteral("reserve")).toDouble(),required=f.value(QStringLiteral("required")).toDouble(),margin=f.value(QStringLiteral("margin")).toDouble();
    if(available<=0||trip<0||reserve<0||required<0)return {};
    const double scale=std::max(available,required);
    QImage image(900,110,QImage::Format_ARGB32_Premultiplied);image.fill(Qt::white);
    QPainter painter(&image);QFont font; font.setPixelSize(16);painter.setFont(font);
    const QColor green("#226d70"),gold("#c99c44"),pale("#d3e5e3"),red("#a33d32");
    const double w=880.0;
    painter.fillRect(QRectF(10,8,w*trip/scale,24),green);
    painter.fillRect(QRectF(10+w*trip/scale,8,w*reserve/scale,24),gold);
    if(margin>0)painter.fillRect(QRectF(10+w*required/scale,8,w*margin/scale,24),pale);
    if(margin<0){
        painter.setPen(QPen(red,2));painter.drawLine(QPointF(10+w*available/scale,3),QPointF(10+w*available/scale,36));
    }
    const QLocale locale(QLocale::German);
    const QStringList labels={QStringLiteral("Verbrauch"),QStringLiteral("Reserve / Ausweich"),margin>=0?QStringLiteral("Vorrat minus Bedarf"):QStringLiteral("Fehlmenge")};
    const QList<double> values={trip,reserve,std::abs(margin)};
    const QList<QColor> colors={green,gold,margin>=0?green:red};
    for(int i=0;i<3;++i){const int x=10+i*295;painter.setPen(QColor("#607577"));painter.drawText(x,55,labels[i]);painter.setPen(colors[i]);painter.drawText(x,83,locale.toString(values[i],'f',1)+QStringLiteral(" l"));}
    return image;
}
}

QByteArray FlightPlanningReport::renderHtml(const QString& html, const QString& plotsJson, const QVariant& rasterImage) const
{
    if (html.isEmpty() || html.size()>2000000 || plotsJson.size()>2000000) return {};
    const auto plots=QJsonDocument::fromJson(plotsJson.toUtf8()).object();
    QByteArray bytes;
    QBuffer buffer(&bytes);
    if (!buffer.open(QIODevice::WriteOnly)) return {};
    {
        QPdfWriter writer(&buffer);
        writer.setPageSize(QPageSize(QPageSize::A4));
        writer.setPageMargins(QMarginsF(13,13,13,13),QPageLayout::Millimeter);
        writer.setResolution(96);
        writer.setTitle(QStringLiteral("Enroute NBG Flugvorbereitung"));
        QTextDocument doc;
        QFont font; font.setPointSize(9);doc.setDefaultFont(font);
        // Fit images to the actual printable A4 area at the writer DPI,
        // keeping a fixed aspect ratio and reserving room for headings.
        const QRect printable=writer.pageLayout().paintRectPixels(writer.resolution());
        const int contentWidth=std::max(1,printable.width()-24);
        QString fittedHtml=html;
        QHash<QString,QImage> resources;
        for (const QString& name : {QStringLiteral("route"),QStringLiteral("profile"),QStringLiteral("cg"),QStringLiteral("fuel"),QStringLiteral("runway")}) {
            const QImage raster=name==QStringLiteral("route")?qvariant_cast<QImage>(rasterImage):QImage{};
            if (!plots.contains(name)&&raster.isNull()) continue;
            const auto image=!raster.isNull()?raster:name==QStringLiteral("fuel")?renderFuel(plots.value(name).toObject()):name==QStringLiteral("runway")?renderRunway(plots.value(name).toObject()):renderPlot(plots.value(name).toObject());
            if (image.isNull()) continue;
            const double heightFraction=name==QStringLiteral("route")?0.36:name==QStringLiteral("profile")?0.48:
                name==QStringLiteral("cg")?0.32:name==QStringLiteral("runway")?0.20:0.14;
            const int maxWidth=name==QStringLiteral("fuel")||name==QStringLiteral("runway")?int(contentWidth*0.90):contentWidth;
            const QSize fitted=image.size().scaled(QSize(maxWidth,std::max(1,int(printable.height()*heightFraction))),Qt::KeepAspectRatio);
            const QString src=QStringLiteral("src=\"enroute:/")+name+QStringLiteral("\" width=\"650\"");
            const QString replacement=QStringLiteral("src=\"enroute:/%1\" width=\"%2\" height=\"%3\"").arg(name).arg(fitted.width()).arg(fitted.height());
            fittedHtml.replace(src,replacement);
            resources.insert(name,image);
        }
        doc.setHtml(fittedHtml);
        for(auto it=resources.cbegin();it!=resources.cend();++it)
            doc.addResource(QTextDocument::ImageResource,QUrl(QStringLiteral("enroute:/")+it.key()),it.value());
        doc.setDocumentMargin(8);
        doc.setPageSize(QSizeF(printable.size()));
        doc.markContentsDirty(0,doc.characterCount());
        doc.print(&writer);
    }
    return bytes.startsWith("%PDF-") ? bytes : QByteArray{};
}

