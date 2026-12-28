// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "FlightDetector.h"
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

namespace Flightlog {
// Isolated replay adapter: no FlightLog, recorder, GPS, FLARM or persistence.
class FlightSimulation : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(int state READ state NOTIFY changed)
    Q_PROPERTY(int touchAndGoes READ touchAndGoes NOTIFY changed)
    Q_PROPERTY(QVariantList events READ events NOTIFY changed)
public:
    explicit FlightSimulation(QObject* parent = nullptr);
    int state() const { return static_cast<int>(m_detector.detectionState()); }
    int touchAndGoes() const { return m_detector.landingCount(); }
    QVariantList events() const { return m_events; }
    Q_INVOKABLE void configure(const QGeoCoordinate& departure, const QGeoCoordinate& arrival);
    Q_INVOKABLE void reset();
    Q_INVOKABLE void process(const QDateTime& time, const QGeoCoordinate& pos,
                             double speedKn, double altitudeFt, double terrainFt, double minimumKn);
signals:
    void changed();
private:
    QGeoCoordinate m_departure, m_arrival;
    QVariantList m_events;
    FlightDetector m_detector;
    void append(const QString& kind, const QString& name, const QDateTime& time, int count);
};
}
