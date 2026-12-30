// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QObject>
#include <QByteArray>
#include <QString>
#include <QVariant>
#include <QtQml/qqmlregistration.h>

class FlightPlanningReport : public QObject
{
    Q_OBJECT
    QML_ELEMENT
public:
    using QObject::QObject;
    Q_INVOKABLE QByteArray render(const QString &text) const;
    Q_INVOKABLE QByteArray renderHtml(const QString &html, const QString &plotsJson, const QVariant &rasterImage) const;
};
