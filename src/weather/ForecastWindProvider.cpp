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
    m_status = tr("No wind forecast downloaded — open WX and download an area");
    QFile file(cachePath());
    if (file.open(QIODevice::ReadOnly) && file.size() <= maxBytes) {
        const auto doc = QJsonDocument::fromJson(file.readAll());
        if (doc.isObject()) {
            m_snapshot = QString::fromUtf8(doc.toJson(QJsonDocument::Compact));
            m_status = tr("Cached forecast — check age and validity");
        }
    }
    QFile planned(planningCachePath());
    if (planned.open(QIODevice::ReadOnly) && planned.size() <= maxBytes) {
        const auto doc = QJsonDocument::fromJson(planned.readAll());
        if (doc.isObject())
            m_planningSnapshot = QString::fromUtf8(doc.toJson(QJsonDocument::Compact));
    }
}

// A single authoritative route/height session. JSON avoids converting a
// QML-owned QVariantMap wrapper via Object.assign across pages.
QString ForecastWindProvider::planningLegAltitudesJson() const
{
    return QString::fromUtf8(QJsonDocument::fromVariant(m_planningLegAltitudes).toJson(QJsonDocument::Compact));
}

void ForecastWindProvider::bindPlanningRoute(const QString &routeKey)
{
    if (m_planningRouteKey == routeKey)
        return;
    m_planningRouteKey = routeKey;
    m_planningLegAltitudes.clear();
    if (m_planningWindMode == QStringLiteral("manual"))
        m_planningWindMode = QStringLiteral("none");
    emit planningSessionChanged();
}

void ForecastWindProvider::setPlanningHeights(const QString &routeKey, int commonFeet, const QString &overridesJson)
{
    if (commonFeet < 500 || commonFeet > 15000 || overridesJson.size() > 16384)
        return;
    const auto doc = QJsonDocument::fromJson(overridesJson.toUtf8());
    if (!doc.isObject())
        return;
    QVariantMap overrides;
    const auto object = doc.object();
    for (auto it = object.begin(); it != object.end(); ++it) {
        bool ok = false;
        const int index = it.key().toInt(&ok);
        const double feet = it.value().toDouble(-1);
        if (!ok || index < 0 || index >= 500 || QString::number(index) != it.key()
            || !std::isfinite(feet) || feet < 500 || feet > 15000 || std::floor(feet) != feet)
            return;
        overrides.insert(it.key(), static_cast<int>(feet));
    }
    if (routeKey.isEmpty() && !overrides.isEmpty())
        return;
    if (m_planningRouteKey == routeKey && m_planningAltitudeFeet == commonFeet
        && m_planningLegAltitudes == overrides)
        return;
    if (m_planningRouteKey != routeKey && m_planningWindMode == QStringLiteral("manual"))
        m_planningWindMode = QStringLiteral("none");
    m_planningRouteKey = routeKey;
    m_planningAltitudeFeet = commonFeet;
    m_planningLegAltitudes = overrides;
    emit planningSessionChanged();
}

void ForecastWindProvider::setPlanningLegAltitude(const QString &routeKey, int index, int feet)
{
    if (routeKey.isEmpty() || index < 0 || index >= 500 || feet < 500 || feet > 15000)
        return;
    QVariantMap next = m_planningRouteKey == routeKey ? m_planningLegAltitudes : QVariantMap{};
    next.insert(QString::number(index), feet);
    setPlanningHeights(routeKey, m_planningAltitudeFeet,
                       QString::fromUtf8(QJsonDocument::fromVariant(next).toJson(QJsonDocument::Compact)));
}

void ForecastWindProvider::setPlanningCommonAltitude(const QString &routeKey, int feet)
{
    setPlanningHeights(routeKey, feet, m_planningRouteKey == routeKey
                      ? planningLegAltitudesJson() : QStringLiteral("{}"));
}

QString ForecastWindProvider::cachePath() const
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
           + QStringLiteral("/wind-forecast-v1.json");
}

QString ForecastWindProvider::planningCachePath() const
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
           + QStringLiteral("/planning-wind-forecast-v1.json");
}

bool ForecastWindProvider::savePlanningSnapshot()
{
    QDir().mkpath(QStandardPaths::writableLocation(QStandardPaths::CacheLocation));
    const auto bytes = m_planningSnapshot.toUtf8();
    QSaveFile file(planningCachePath());
    return file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size() && file.commit();
}

void ForecastWindProvider::useCachedPlanningForecast()
{
    if (m_busy || m_snapshot.isEmpty())
        return;
    m_planningSnapshot = m_snapshot;
    const bool saved = savePlanningSnapshot();
    emit planningSnapshotChanged();
    setStatus(saved ? tr("Cached forecast — check age and validity")
                    : tr("Forecast downloaded — offline cache not saved"));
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
    requestInternal(latitude, longitude, spacing, model, false);
}

void ForecastWindProvider::requestPlanning(double latitude, double longitude, double spacing, const QString &model)
{
    requestInternal(latitude, longitude, spacing, model, true);
}

void ForecastWindProvider::requestInternal(double latitude, double longitude, double spacing, const QString &model, bool planning)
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
        || (model != QStringLiteral("icon_eu") && model != QStringLiteral("ecmwf_ifs025") && model != QStringLiteral("dwd_icon_d2"))) {
        setStatus(tr("Unsupported forecast area or model"));
        return;
    }

    if (model == QStringLiteral("dwd_icon_d2") &&
        (latitude-2*spacing < 46.8 || latitude+2*spacing > 55.1 ||
         longitude-2*spacing < 5.6 || longitude+2*spacing > 15.6)) {
        setStatus(tr("ICON-D2: zoom to the regional coverage or select ICON-EU"));
        return;
    }
    QStringList latitudes, longitudes, elevations, variables;
    QJsonArray grid;
    for (int row = -2; row <= 2; ++row) {
        for (int column = -2; column <= 2; ++column) {
            const double lat = latitude + row * spacing;
            const double lon = longitude + column * spacing;
            latitudes << QString::number(lat, 'f', 5);
            longitudes << QString::number(lon, 'f', 5);
            elevations << QStringLiteral("nan");
            grid.append(QJsonArray{lat, lon});
        }
    }
    variables << QStringLiteral("wind_speed_10m") << QStringLiteral("wind_direction_10m") << QStringLiteral("temperature_2m");
    // ECMWF Open Data does not contain all ICON-EU pressure levels.
    // 500 hPa is needed to bracket the 15,000 ft selection in both models.
    const QList<int> levels = model == QStringLiteral("icon_eu")
        ? QList<int>{1000, 975, 950, 925, 900, 850, 800, 700, 600, 500}
        : QList<int>{1000, 925, 850, 700, 600, 500};
    for (int level : levels) {
        const auto suffix = QString::number(level) + QStringLiteral("hPa");
        variables << QStringLiteral("wind_speed_") + suffix
                  << QStringLiteral("wind_direction_") + suffix
                  << QStringLiteral("geopotential_height_") + suffix
                  << QStringLiteral("temperature_") + suffix;
    }
    QUrl url(QStringLiteral("https://api.open-meteo.com/v1/forecast"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("latitude"), latitudes.join(','));
    query.addQueryItem(QStringLiteral("longitude"), longitudes.join(','));
    query.addQueryItem(QStringLiteral("hourly"), variables.join(','));
    query.addQueryItem(QStringLiteral("models"), model);
    query.addQueryItem(QStringLiteral("wind_speed_unit"), QStringLiteral("kn"));
    query.addQueryItem(QStringLiteral("temperature_unit"), QStringLiteral("celsius"));
    query.addQueryItem(QStringLiteral("timezone"), QStringLiteral("GMT"));
    query.addQueryItem(QStringLiteral("timeformat"), QStringLiteral("unixtime"));
    query.addQueryItem(QStringLiteral("forecast_days"), model == QStringLiteral("dwd_icon_d2") ? QStringLiteral("2") : QStringLiteral("4"));
    // The API requires one elevation value per requested coordinate.
    query.addQueryItem(QStringLiteral("elevation"), elevations.join(','));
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
    connect(reply, &QNetworkReply::finished, this, [this, reply, model, grid, variables, planning] {
        const auto bytes = reply->readAll();
        const auto error = reply->error();
        const auto networkMessage = reply->errorString();
        const auto httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        reply->deleteLater();
        m_busy = false;
        emit busyChanged();
        QJsonParseError parseError;
        const auto doc = QJsonDocument::fromJson(bytes, &parseError);
        if (bytes.size() > maxBytes) {
            setStatus(tr("Forecast response exceeds size limit — previous cache unchanged"));
            return;
        }
        if (error != QNetworkReply::NoError || (doc.isObject() && doc.object().value(QStringLiteral("error")).toBool())) {
            const auto reason = doc.object().value(QStringLiteral("reason")).toString().simplified().left(240);
            setStatus(httpStatus > 0
                ? tr("Forecast download failed (HTTP %1): %2 — previous cache unchanged").arg(httpStatus).arg(reason.isEmpty() ? networkMessage : reason)
                : tr("Forecast network error: %1 — previous cache unchanged").arg(networkMessage));
            return;
        }
        if (parseError.error != QJsonParseError::NoError || !doc.isArray()
            || doc.array().size() != gridSize * gridSize) {
            setStatus(tr("Invalid forecast response (expected 25 locations) — previous cache unchanged"));
            return;
        }
        // Reject malformed or incorrectly ordered responses. Null samples
        // are allowed and remain unavailable to the interpolation code.
        int locationIndex = 0;
        for (const auto &value : doc.array()) {
            const auto o = value.toObject();
            const auto hourly = o.value(QStringLiteral("hourly")).toObject();
            const auto times = hourly.value(QStringLiteral("time")).toArray();
            if (!o.value(QStringLiteral("elevation")).isDouble()
                || o.value(QStringLiteral("utc_offset_seconds")).toInt(-1) != 0
                || o.value(QStringLiteral("location_id")).toInt(locationIndex == 0 ? 0 : -1) != locationIndex
                || times.isEmpty()) {
                setStatus(tr("Incomplete or unordered forecast — previous cache unchanged"));
                return;
            }
            for (const auto &variable : variables) {
                if (variable.startsWith(QStringLiteral("temperature_"))) continue; // optional for backwards-compatible wind forecasts
                if (!hourly.value(variable).isArray() || hourly.value(variable).toArray().size() != times.size()) {
                    setStatus(tr("Missing forecast series: %1 — previous cache unchanged").arg(variable));
                    return;
                }
            }
            ++locationIndex;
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
        bool planningSaved = true;
        if (planning) {
            m_planningSnapshot = m_snapshot;
            planningSaved = savePlanningSnapshot();
            emit planningSnapshotChanged();
        }
        setStatus(saved && planningSaved ? tr("Forecast downloaded") : tr("Forecast downloaded — offline cache not saved"));
    });
}

