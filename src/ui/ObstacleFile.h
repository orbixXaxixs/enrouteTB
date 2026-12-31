// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <QObject>
#include <QUrl>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class ObstacleFile : public QObject
{
    Q_OBJECT
    QML_ELEMENT
public:
    using QObject::QObject;
    Q_INVOKABLE QVariantMap read(const QUrl &url) const;
    Q_INVOKABLE QVariantMap restore() const;
    Q_INVOKABLE QString store(const QString &validatedText) const;
    Q_INVOKABLE QString removeStored() const;
};

