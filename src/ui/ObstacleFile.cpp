// SPDX-License-Identifier: GPL-3.0-or-later
#include "ObstacleFile.h"
#include <QFile>
#include <QQmlFile>
#include <QStringDecoder>
#include <QDir>
#include <QSaveFile>
#include <QStandardPaths>

namespace {
QString obstaclePath()
{
    const auto root = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    return root.isEmpty() ? QString{} : QDir(root).filePath(QStringLiteral("local-obstacles-v1.json"));
}
}


QVariantMap ObstacleFile::read(const QUrl &url) const
{
    // Only the file explicitly selected by the user; no HTTP/network scheme.
    constexpr qint64 maxBytes = 8 * 1024 * 1024;
    if ((!url.isLocalFile() && url.scheme() != QStringLiteral("content")) ||
        !QQmlFile::isLocalFile(url))
        return {{QStringLiteral("error"), tr("Keine lokale Datei.")}};
    QFile file(QQmlFile::urlToLocalFileOrQrc(url));
    if (!file.open(QIODevice::ReadOnly))
        return {{QStringLiteral("error"), tr("Datei konnte nicht geöffnet werden.")}};
    if (file.size() > maxBytes)
        return {{QStringLiteral("error"), tr("Datei größer als 8 MiB.")}};
    QByteArray data;
    while (!file.atEnd()) {
        auto chunk = file.read(qMin<qint64>(65536, maxBytes + 1 - data.size()));
        if (chunk.isEmpty() || file.error() != QFileDevice::NoError)
            return {{QStringLiteral("error"), tr("Datei konnte nicht vollständig gelesen werden.")}};
        data.append(chunk);
        if (data.size() > maxBytes)
            return {{QStringLiteral("error"), tr("Datei größer als 8 MiB.")}};
    }
    QStringDecoder decoder(QStringDecoder::Utf8);
    const QString text = decoder(data);
    if (decoder.hasError())
        return {{QStringLiteral("error"), tr("Datei ist nicht gültig UTF-8.")}};
    return {{QStringLiteral("text"), text}};
}


QVariantMap ObstacleFile::restore() const
{
    const auto path = obstaclePath();
    if (path.isEmpty())
        return {{QStringLiteral("error"), tr("Lokaler Datenspeicher nicht verfügbar.")}};
    if (!QFile::exists(path))
        return {{QStringLiteral("missing"), true}};
    return read(QUrl::fromLocalFile(path));
}

QString ObstacleFile::store(const QString &validatedText) const
{
    const auto path = obstaclePath();
    const auto bytes = validatedText.toUtf8();
    if (path.isEmpty() || bytes.isEmpty() || bytes.size() > 8 * 1024 * 1024)
        return tr("Ungültige Dateigröße oder Datenspeicher nicht verfügbar.");
    if (!QDir().mkpath(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)))
        return tr("Lokaler Datenspeicher nicht verfügbar.");
    // Atomic replacement. A failed import must preserve the previous catalogue.
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
        return tr("Hindernisdatei konnte nicht dauerhaft gespeichert werden.");
    return {};
}

QString ObstacleFile::removeStored() const
{
    const auto path = obstaclePath();
    if (path.isEmpty() || (QFile::exists(path) && !QFile::remove(path)))
        return tr("Hindernisdatei konnte nicht entfernt werden.");
    return {};
}
