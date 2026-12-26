// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QVariantMap>
#include <QVariantList>
#include <QXmlStreamWriter>

#include <cmath>

#include "flightlog/Flight.h"
#include "flightlog/FlightTrack.h"

namespace Flightlog::Extras {

// Totals are assigned to the UTC departure date (not split at midnight).
// The current or incomplete flight is never included.
inline QVariantMap totals(const QList<Flight>& flights, const QDateTime& now,
                          const QUuid& inProgress = {})
{
    struct Counter { qint64 seconds = 0; qint64 landings = 0; qint64 flights = 0; };
    Counter day, month, year;
    qint64 incomplete = 0;
    const auto today = now.toUTC().date();
    const auto accumulate = [](Counter& counter, qint64 seconds, int landings) {
        counter.seconds += seconds;
        counter.landings += qMax(0, landings);
        ++counter.flights;
    };
    for (const auto& flight : flights) {
        const auto start = flight.startTime();
        const auto end = flight.landingTime();
        if ((!inProgress.isNull() && flight.uuid() == inProgress)
            || !start.isValid() || !end.isValid() || end <= start || end > now) {
            ++incomplete;
            continue;
        }
        const auto date = start.toUTC().date();
        if (date.year() != today.year())
            continue;
        const auto seconds = start.secsTo(end);
        accumulate(year, seconds, flight.landingCount());
        if (date.month() != today.month())
            continue;
        accumulate(month, seconds, flight.landingCount());
        if (date == today)
            accumulate(day, seconds, flight.landingCount());
    }
    return {{QStringLiteral("todaySeconds"), day.seconds},
            {QStringLiteral("todayLandings"), day.landings},
            {QStringLiteral("todayFlights"), day.flights},
            {QStringLiteral("monthSeconds"), month.seconds},
            {QStringLiteral("monthLandings"), month.landings},
            {QStringLiteral("monthFlights"), month.flights},
            {QStringLiteral("yearSeconds"), year.seconds},
            {QStringLiteral("yearLandings"), year.landings},
            {QStringLiteral("yearFlights"), year.flights},
            {QStringLiteral("incomplete"), incomplete}};
}

// Do not invent positions or times. Drop invalid and non-increasing fixes.
// Separate long gaps so neither GPX nor replay draws a falsely recorded link.
inline FlightTrack cleanTrack(const FlightTrack& input)
{
    FlightTrack result;
    result.reserve(input.size());
    for (const auto& point : input) {
        if (!point.isValid() || (!result.isEmpty() && point.timestamp <= result.last().timestamp))
            continue;
        result.append(point);
    }
    return result;
}

inline constexpr qint64 gapSeconds = 120;

inline QByteArray toGPX(const FlightTrack& input, const QString& name)
{
    const auto track = cleanTrack(input);
    if (track.isEmpty())
        return {};
    QByteArray result;
    QXmlStreamWriter xml(&result);
    xml.setAutoFormatting(true);
    xml.writeStartDocument();
    xml.writeStartElement(QStringLiteral("gpx"));
    xml.writeDefaultNamespace(QStringLiteral("http://www.topografix.com/GPX/1/1"));
    xml.writeAttribute(QStringLiteral("version"), QStringLiteral("1.1"));
    xml.writeAttribute(QStringLiteral("creator"), QStringLiteral("Enroute Niederberg"));
    xml.writeStartElement(QStringLiteral("trk"));
    xml.writeTextElement(QStringLiteral("name"), name);
    xml.writeStartElement(QStringLiteral("trkseg"));
    QDateTime previous;
    for (const auto& point : track) {
        if (previous.isValid() && previous.secsTo(point.timestamp) > gapSeconds) {
            xml.writeEndElement();
            xml.writeStartElement(QStringLiteral("trkseg"));
        }
        xml.writeStartElement(QStringLiteral("trkpt"));
        xml.writeAttribute(QStringLiteral("lat"), QString::number(point.coordinate.latitude(), 'f', 8));
        xml.writeAttribute(QStringLiteral("lon"), QString::number(point.coordinate.longitude(), 'f', 8));
        if (std::isfinite(point.coordinate.altitude()))
            xml.writeTextElement(QStringLiteral("ele"), QString::number(point.coordinate.altitude(), 'f', 1));
        xml.writeTextElement(QStringLiteral("time"), point.timestamp.toUTC().toString(Qt::ISODateWithMs));
        xml.writeEndElement();
        previous = point.timestamp;
    }
    xml.writeEndElement(); // trkseg
    xml.writeEndElement(); // trk
    xml.writeEndElement(); // gpx
    xml.writeEndDocument();
    return result;
}

// A snapshot for the replay dialog: elapsed real time, UTC timestamp and
// original coordinates. Longitude is unwrapped for the schematic overview only.
inline QVariantList replayPoints(const FlightTrack& input)
{
    const auto track = cleanTrack(input);
    QVariantList result;
    if (track.isEmpty())
        return result;
    result.reserve(track.size());
    const auto first = track.first().timestamp;
    QDateTime previous;
    double lastLongitude = track.first().coordinate.longitude();
    double unwrapped = lastLongitude;
    for (const auto& point : track) {
        const auto longitude = point.coordinate.longitude();
        unwrapped += std::remainder(longitude - lastLongitude, 360.0);
        lastLongitude = longitude;
        const auto altitude = point.coordinate.altitude();
        result.append(QVariantMap{
            {QStringLiteral("seconds"), first.secsTo(point.timestamp)},
            {QStringLiteral("utc"), point.timestamp.toUTC().toString(Qt::ISODate)},
            {QStringLiteral("latitude"), point.coordinate.latitude()},
            {QStringLiteral("longitude"), longitude},
            {QStringLiteral("x"), unwrapped},
            {QStringLiteral("altitude"), std::isfinite(altitude) ? QVariant(altitude) : QVariant()},
            {QStringLiteral("gap"), previous.isValid() && previous.secsTo(point.timestamp) > gapSeconds}
        });
        previous = point.timestamp;
    }
    return result;
}

} // namespace Flightlog::Extras
