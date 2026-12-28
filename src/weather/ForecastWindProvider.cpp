// SPDX-License-Identifier: GPL-3.0-or-later
#include "weather/ForecastWindProvider.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStringList>
#include <QUrlQuery>
#include <cmath>

using namespace Weather;

namespace {
constexpr int gridSize = 5;
constexpr qint64 maxBytes = 8 * 1024 * 1024;
}

ForecastWindProvider::ForecastWindProvider(QObject *parent)
    : QObject(parent)
{
    QFile file(cachePath());
    if (file.open(QIODevice::ReadOnly) && file.size() <= maxBytes) {
        const auto doc = QJsonDocument::fromJson(file.readAll());
        if (doc.isObject()) {
            m_snapshot = QString::fromUtf8(doc.toJson(QJsonDocument::Compact));
            m_status = tr("Cached forecast — check age and validity");
        }
    }
}

QString ForecastWindProvider::cachePath() const
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
           + QStringLiteral("/wind-forecast-v1.json");
}

void ForecastWindProvider::setStatus(const QString &status)
{
    m_status = status;
    emit statusChanged();
}

void ForecastWindProvider::clearCache()
{
    if (m_busy)
        return;
    QFile::remove(cachePath());
    m_snapshot.clear();
    emit snapshotChanged();
    setStatus(tr("Forecast cache cleared"));
}

void ForecastWindProvider::request(double latitude, double longitude, double spacing, const QString &model)
{
    if (m_busy)
        return;
    if (m_lastRequest.isValid() && m_lastRequest.secsTo(QDateTime::currentDateTimeUtc()) < 60) {
        setStatus(tr("Wait one minute between downloads"));
        return;
    }
    if (!std::isfinite(latitude) || !std::isfinite(longitude) || !std::isfinite(spacing)
        || spacing < 0.1 || spacing > 4 || std::abs(latitude) + 2 * spacing > 80
        || std::abs(longitude) + 2 * spacing > 180
        || (model != QStringLiteral("icon_eu") && model != QStringLiteral("ecmwf_ifs025"))) {
        setStatus(tr("Unsupported forecast area or model"));
        return;
    }

    QStringList latitudes, longitudes, variables;
    QJsonArray grid;
    for (int row = -2; row <= 2; ++row) {
        for (int column = -2; column <= 2; ++column) {
            const double lat = latitude + row * spacing;
            const double lon = longitude + column * spacing;
            latitudes << QString::number(lat, 'f', 5);
            longitudes << QString::number(lon, 'f', 5);
            grid.append(QJsonArray{lat, lon});
        }
    }
    variables << QStringLiteral("wind_speed_10m") << QStringLiteral("wind_direction_10m");
    for (int level : {1000, 975, 950, 925, 900, 850, 800, 700, 600}) {
        const auto suffix = QString::number(level) + QStringLiteral("hPa");
        variables << QStringLiteral("wind_speed_") + suffix
                  << QStringLiteral("wind_direction_") + suffix
                  << QStringLiteral("geopotential_height_") + suffix;
    }
    QUrl url(QStringLiteral("https://api.open-meteo.com/v1/forecast"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("latitude"), latitudes.join(','));
    query.addQueryItem(QStringLiteral("longitude"), longitudes.join(','));
    query.addQueryItem(QStringLiteral("hourly"), variables.join(','));
    query.addQueryItem(QStringLiteral("models"), model);
    query.addQueryItem(QStringLiteral("wind_speed_unit"), QStringLiteral("kn"));
    query.addQueryItem(QStringLiteral("timezone"), QStringLiteral("GMT"));
    query.addQueryItem(QStringLiteral("timeformat"), QStringLiteral("unixtime"));
    query.addQueryItem(QStringLiteral("forecast_days"), QStringLiteral("4"));
    query.addQueryItem(QStringLiteral("elevation"), QStringLiteral("nan"));
    query.addQueryItem(QStringLiteral("cell_selection"), QStringLiteral("nearest"));
    url.setQuery(query);

    QNetworkRequest request(url);
    request.setTransferTimeout(30000);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    m_lastRequest = QDateTime::currentDateTimeUtc();
    m_busy = true;
    emit busyChanged();
    setStatus(tr("Downloading forecast…"));
    auto *reply = m_network.get(request);
    connect(reply, &QNetworkReply::downloadProgress, this, [reply](qint64 received, qint64) {
        if (received > maxBytes)
            reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, model, grid] {
        const auto bytes = reply->readAll();
        const auto error = reply->error();
        reply->deleteLater();
        m_busy = false;
        emit busyChanged();
        const auto doc = QJsonDocument::fromJson(bytes);
        if (error != QNetworkReply::NoError || bytes.size() > maxBytes || !doc.isArray()
            || doc.array().size() != gridSize * gridSize) {
            setStatus(tr("Forecast download failed — previous cache unchanged"));
            return;
        }
        // Reject structurally incomplete responses before replacing a usable cache.
        for (const auto &value : doc.array()) {
            const auto o = value.toObject();
            if (!o.value(QStringLiteral("elevation")).isDouble()
                || o.value(QStringLiteral("utc_offset_seconds")).toInt(-1) != 0
                || o.value(QStringLiteral("hourly")).toObject().value(QStringLiteral("time")).toArray().isEmpty()) {
                setStatus(tr("Incomplete forecast — previous cache unchanged"));
                return;
            }
        }
        QJsonObject envelope{
            {QStringLiteral("version"), 1},
            {QStringLiteral("model"), model},
            {QStringLiteral("downloaded"), static_cast<double>(QDateTime::currentSecsSinceEpoch())},
            {QStringLiteral("grid"), grid},
            {QStringLiteral("locations"), doc.array()}
        };
        const auto data = QJsonDocument(envelope).toJson(QJsonDocument::Compact);
        QDir().mkpath(QStandardPaths::writableLocation(QStandardPaths::CacheLocation));
        QSaveFile file(cachePath());
        const bool saved = file.open(QIODevice::WriteOnly) && file.write(data) == data.size() && file.commit();
        m_snapshot = QString::fromUtf8(data);
        emit snapshotChanged();
        setStatus(saved ? tr("Forecast downloaded") : tr("Forecast downloaded — offline cache not saved"));
    });
}
