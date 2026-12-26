// SPDX-License-Identifier: GPL-3.0-or-later
#include "FlightPlanningReport.h"
#include <QBuffer>
#include <QFont>
#include <QMarginsF>
#include <QPageLayout>
#include <QPageSize>
#include <QPdfWriter>
#include <QTextDocument>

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
