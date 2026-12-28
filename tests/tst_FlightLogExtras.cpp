// SPDX-License-Identifier: GPL-3.0-or-later
#include <QTest>
#include <QTimeZone>
#include <QXmlStreamReader>

#include "flightlog/FlightLogExtras.h"

using namespace Flightlog;

class tst_FlightLogExtras : public QObject
{
    Q_OBJECT
private slots:
    void totalsIgnoreIncompleteAndUseDepartureDate();
    void gpxPreservesTimeAltitudeAndGaps();
    void replayUsesRealElapsedAndWrapsLongitude();
};

static QDateTime utc(const char* iso)
{
    return QDateTime::fromString(QString::fromLatin1(iso), Qt::ISODate);
}

static Flight makeFlight(const char* start, const char* end, int landings)
{
    Flight flight;
    flight.setStartTime(utc(start));
    flight.setLandingTime(utc(end));
    flight.setLandingCount(landings);
    return flight;
}

void tst_FlightLogExtras::totalsIgnoreIncompleteAndUseDepartureDate()
{
    const auto now = utc("2026-12-25T18:00:00Z");
    auto current = makeFlight("2026-12-25T14:00:00Z", "2026-12-25T15:00:00Z", 1);
    QList<Flight> flights{
        makeFlight("2026-12-25T09:00:00Z", "2026-12-25T09:37:30Z", 2),
        makeFlight("2026-12-24T23:40:00Z", "2026-12-25T00:10:00Z", 1),
        makeFlight("2026-11-01T10:00:00Z", "2026-11-01T11:00:00Z", 1),
        makeFlight("2025-12-25T09:00:00Z", "2025-12-25T10:00:00Z", 1),
        makeFlight("2026-12-25T17:00:00Z", "", 0),
        makeFlight("2026-12-25T11:00:00Z", "2026-12-25T10:00:00Z", 1),
        makeFlight("2026-12-25T20:00:00Z", "2026-12-25T21:00:00Z", 1),
        current
    };
    const auto totals = Extras::totals(flights, now, current.uuid());
    QCOMPARE(totals.value("todaySeconds").toLongLong(), 2250);
    QCOMPARE(totals.value("todayLandings").toLongLong(), 2);
    QCOMPARE(totals.value("monthSeconds").toLongLong(), 4050);
    QCOMPARE(totals.value("monthFlights").toLongLong(), 2);
    QCOMPARE(totals.value("yearSeconds").toLongLong(), 7650);
    QCOMPARE(totals.value("yearLandings").toLongLong(), 4);
    QCOMPARE(totals.value("incomplete").toLongLong(), 4);
}

static TrackPoint fix(double lat, double lon, double alt, const char* iso)
{
    TrackPoint point;
    point.coordinate = QGeoCoordinate(lat, lon, alt);
    point.timestamp = utc(iso);
    return point;
}

void tst_FlightLogExtras::gpxPreservesTimeAltitudeAndGaps()
{
    FlightTrack input{
        fix(51.0, 6.0, 155.0, "2026-12-24T23:59:55Z"),
        fix(51.01, 6.02, qQNaN(), "2026-12-25T00:00:01Z"),
        fix(51.02, 6.03, 175.0, "2026-12-25T00:03:00Z"),
        fix(51.03, 6.04, 180.0, "2026-12-25T00:02:59Z"),
        TrackPoint{}
    };
    const auto gpx = Extras::toGPX(input, "Test & Meiersberg");
    QVERIFY(!gpx.isEmpty());
    QXmlStreamReader xml(gpx);
    int segments = 0, fixes = 0, elevations = 0;
    QStringList times;
    while (!xml.atEnd()) {
        xml.readNext();
        if (!xml.isStartElement())
            continue;
        if (xml.name() == QStringLiteral("trkseg"))
            ++segments;
        if (xml.name() == QStringLiteral("trkpt"))
            ++fixes;
        if (xml.name() == QStringLiteral("ele"))
            ++elevations;
        if (xml.name() == QStringLiteral("time"))
            times.append(xml.readElementText());
    }
    QVERIFY(!xml.hasError());
    QCOMPARE(segments, 2);
    QCOMPARE(fixes, 3);
    QCOMPARE(elevations, 2);
    QCOMPARE(times.last(), QStringLiteral("2026-12-25T00:03:00.000Z"));
    QVERIFY(Extras::toGPX({}, "empty").isEmpty());
}

void tst_FlightLogExtras::replayUsesRealElapsedAndWrapsLongitude()
{
    FlightTrack input{
        fix(51.0, 179.0, 200.0, "2026-12-24T23:59:50Z"),
        fix(51.1, -179.0, 250.0, "2026-12-25T00:00:10Z"),
        fix(51.2, -178.0, 300.0, "2026-12-25T00:05:10Z")
    };
    const auto points = Extras::replayPoints(input);
    QCOMPARE(points.size(), 3);
    const auto mid = points.at(1).toMap();
    QCOMPARE(mid.value("seconds").toLongLong(), 20);
    QCOMPARE(mid.value("x").toDouble(), 181.0);
    QCOMPARE(mid.value("longitude").toDouble(), -179.0);
    QVERIFY(!mid.value("gap").toBool());
    QVERIFY(points.last().toMap().value("gap").toBool());
    QCOMPARE(points.last().toMap().value("seconds").toLongLong(), 320);
    QVERIFY(Extras::replayPoints({}).isEmpty());
}

QTEST_GUILESS_MAIN(tst_FlightLogExtras)
#include "tst_FlightLogExtras.moc"
