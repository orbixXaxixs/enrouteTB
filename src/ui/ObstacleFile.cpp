// SPDX-License-Identifier: GPL-3.0-or-later
#include "ObstacleFile.h"
#include <QFile>
#include <QQmlFile>
#include <QStringDecoder>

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
