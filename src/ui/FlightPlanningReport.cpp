// SPDX-License-Identifier: GPL-3.0-or-later
#include "FlightPlanningReport.h"
#include <QBuffer>
#include <QFont>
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
    if (plot.value(QStringLiteral("xlabel")).toString().startsWith(QStringLiteral("Ost"))) {
        // Equal horizontal/vertical distance scale for the schematic route.
        const double ratio=810.0/235.0;
        const double middleX=(xmin+xmax)/2, middleY=(ymin+ymax)/2;
        const double spanX=std::max(xmax-xmin,(ymax-ymin)*ratio), spanY=spanX/ratio;
        xmin=middleX-spanX/2; xmax=middleX+spanX/2;
        ymin=middleY-spanY/2; ymax=middleY+spanY/2;
    }
    QImage image(900,320,QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::white);
    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    QFont font; font.setPixelSize(13); painter.setFont(font);
    const QRectF box(65,30,810,235);
    const auto point=[&](double x,double y) {
        return QPointF(box.left()+box.width()*(x-xmin)/(xmax-xmin),
                       box.bottom()-box.height()*(y-ymin)/(ymax-ymin));
    };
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
    painter.drawText(QRectF(65,287,810,25),Qt::AlignHCenter,plot.value(QStringLiteral("xlabel")).toString());
    painter.save(); painter.setClipRect(box);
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
        painter.strokePath(path,pen);
    }
    painter.restore();
    return image;
}
}

QByteArray FlightPlanningReport::renderHtml(const QString& html, const QString& plotsJson) const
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
        doc.setHtml(html);
        for (const QString& name : {QStringLiteral("route"),QStringLiteral("profile"),QStringLiteral("cg")}) {
            if (!plots.contains(name)) continue;
            const auto image=renderPlot(plots.value(name).toObject());
            if (!image.isNull()) doc.addResource(QTextDocument::ImageResource,QUrl(QStringLiteral("enroute:/")+name),image);
        }
        doc.markContentsDirty(0,doc.characterCount());
        doc.print(&writer);
    }
    return bytes.startsWith("%PDF-") ? bytes : QByteArray{};
}
