/***************************************************************************
 *   Copyright (C) 2021-2024 by Stefan Kebekus                             *
 *   stefan.kebekus@gmail.com                                              *
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 3 of the License, or     *
 *   (at your option) any later version.                                   *
 *                                                                         *
 *   This program is distributed in the hope that it will be useful,       *
 *   but WITHOUT ANY WARRANTY; without even the implied warranty of        *
 *   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the         *
 *   GNU General Public License for more details.                          *
 *                                                                         *
 *   You should have received a copy of the GNU General Public License     *
 *   along with this program; if not, write to the                         *
 *   Free Software Foundation, Inc.,                                       *
 *   59 Temple Place - Suite 330, Boston, MA  02111-1307, USA.             *
 ***************************************************************************/


#include "traffic/TrafficDataSource_Simulate.h"
#include "flightlog/FlightReplayProfiles.h"


// Member functions

Traffic::TrafficDataSource_Simulate::TrafficDataSource_Simulate(bool isCanonical, QObject* parent) :
    TrafficDataSource_Abstract(isCanonical, parent)
{
    simulatorTimer.setInterval(1s);
    simulatorTimer.setSingleShot(false);
    connect(&simulatorTimer, &QTimer::timeout, this, &Traffic::TrafficDataSource_Simulate::sendSimulatorData);

    // Initially, set properties
    TrafficDataSource_Simulate::disconnectFromTrafficReceiver();
}


void Traffic::TrafficDataSource_Simulate::connectToTrafficReceiver()
{
    // Do not do anything if the traffic receiver is connected and is receiving.
    if (receivingHeartbeat())
    {
        return;
    }

    setConnectivityStatus( tr("Connected.") );
    if (!replay.isEmpty()) {
        replayIndex = 0;
        replayClock.start();
    }
    simulatorTimer.start();
}


void Traffic::TrafficDataSource_Simulate::disconnectFromTrafficReceiver()
{
    setConnectivityStatus( tr("Not connected.") );
    setReceivingHeartbeat(false);
    simulatorTimer.stop();
}


void Traffic::TrafficDataSource_Simulate::setLandingReplay(const QGeoCoordinate& origin, bool truncated)
{
    // Do not feed real flight paths into a public test scenario.
    disconnectFromTrafficReceiver();
    replay.clear();
    replayIndex = 0;
    geoInfo = {};
    barometricHeight = {};
    if (!origin.isValid() || !qIsFinite(origin.altitude())) {
        return;
    }
    const auto add = [this, &origin](int t, double height, double speed, double distance, double direction) {
        auto coordinate = origin.atDistanceAndAzimuth(distance, direction);
        coordinate.setAltitude(origin.altitude() + height);
        QGeoPositionInfo info(coordinate, QDateTime::currentDateTimeUtc());
        info.setAttribute(QGeoPositionInfo::GroundSpeed, speed / 3.6);
        info.setAttribute(QGeoPositionInfo::Direction, direction == 90.0 ? 90.0 : 270.0);
        replay.append({t, info});
    };
    add(0, 0, 0, 0, 90);
    add(10, 0, 74, 100, 90);
    add(20, 30, 110, 400, 90);
    add(30, 76, 130, 800, 90);
    add(60, 100, 120, 1100, 90);
    // Straight synthetic final, with distances integrated backwards from
    // the end of the rollout. Relative altitude and speed are quantized.
    const auto profile = Flightlog::Replay::landing(truncated);
    double remaining = 0;
    for (size_t i = 1; i < profile.size(); ++i) {
        remaining += (profile[i].seconds - profile[i-1].seconds)
            * (profile[i].speedKMH + profile[i-1].speedKMH) / 7.2;
    }
    for (size_t i = 0; i < profile.size(); ++i) {
        if (i > 0) {
            remaining -= (profile[i].seconds - profile[i-1].seconds)
                * (profile[i].speedKMH + profile[i-1].speedKMH) / 7.2;
        }
        add(90 + profile[i].seconds, profile[i].heightM,
            profile[i].speedKMH, qMax(0.0, remaining), 90);
        replay.last().second.setAttribute(QGeoPositionInfo::Direction, 270.0);
    }
}

void Traffic::TrafficDataSource_Simulate::clearLandingReplay()
{
    disconnectFromTrafficReceiver();
    replay.clear();
    replayIndex = 0;
    geoInfo = {};
}

void Traffic::TrafficDataSource_Simulate::sendSimulatorData()
{
    if (!replay.isEmpty()) {
        if (replayIndex >= replay.size()) {
            disconnectFromTrafficReceiver();
            geoInfo = {};
            return;
        }
        if (replayClock.elapsed() < replay.at(replayIndex).first * 1000LL) {
            return;
        }
        geoInfo = replay.at(replayIndex++).second;
    }

    geoInfo.setTimestamp( QDateTime::currentDateTimeUtc() );
    if (geoInfo.isValid())
    {
        setPositionInfo( Positioning::PositionInfo(geoInfo, sourceName()) );
        setReceivingHeartbeat(true);
    }
    else
    {
        setReceivingHeartbeat(false);
    }

    // Re-emit the configured traffic once per second. The data records carry no
    // lifetime of their own; each emission restarts the lifetime of the
    // corresponding object in the TrafficDataProvider.
    for (const auto& trafficFactor : std::as_const(trafficFactors))
    {
        emit factorWithPosition(trafficFactor);
    }

    if (trafficFactor_DistanceOnly.has_value())
    {
        emit factorWithoutPosition(*trafficFactor_DistanceOnly);
    }

    setPressureAltitude(barometricHeight);
}
