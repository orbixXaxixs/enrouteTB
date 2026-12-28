// SPDX-License-Identifier: GPL-3.0-or-later
#include "FlightSimulation.h"
#include <QVariantMap>
#include <cmath>

using namespace Flightlog;

FlightSimulation::FlightSimulation(QObject* parent)
    : QObject(parent), m_detector([this](const QGeoCoordinate& pos) -> std::optional<FlightDetector::Airfield> {
        std::optional<FlightDetector::Airfield> result;
        for (const auto& field : {FlightDetector::Airfield{QStringLiteral("SIM DEP"), m_departure},
                                  FlightDetector::Airfield{QStringLiteral("SIM ARR"), m_arrival}}) {
            if (field.coordinate.isValid() && std::isfinite(field.coordinate.altitude()) &&
                (!result || pos.distanceTo(field.coordinate) < pos.distanceTo(result->coordinate)))
                result = field;
        }
        return result;
    })
{
    connect(&m_detector, &FlightDetector::takeoffDetected, this,
            [this](const QString& name, const QGeoCoordinate&, const QDateTime& time) {
                append(QStringLiteral("takeoff"), name, time, 0);
            });
    connect(&m_detector, &FlightDetector::landingDetected, this,
            [this](const QString& name, const QGeoCoordinate&, const QDateTime& time, int count) {
                append(QStringLiteral("landing"), name, time, count);
            });
}
void FlightSimulation::configure(const QGeoCoordinate& departure, const QGeoCoordinate& arrival)
{
    m_departure = departure;
    m_arrival = arrival;
    reset();
}
void FlightSimulation::reset()
{
    m_detector.resetDetection();
    m_events.clear();
    emit changed();
}
void FlightSimulation::append(const QString& kind, const QString& name, const QDateTime& time, int count)
{
    if (m_events.size() >= 10000) return;
    m_events.append(QVariantMap{{QStringLiteral("kind"), kind}, {QStringLiteral("airfield"), name},
                                {QStringLiteral("time"), time}, {QStringLiteral("count"), count}});
}
void FlightSimulation::process(const QDateTime& time, const QGeoCoordinate& pos,
                               double speedKn, double altitudeFt, double terrainFt, double minimumKn)
{
    m_detector.process({time, pos, Units::Speed::fromKN(speedKn),
                       Units::Distance::fromFT(altitudeFt),
                       Units::Distance::fromFT(altitudeFt-terrainFt), Units::Speed::fromKN(minimumKn)});
    emit changed();
}
