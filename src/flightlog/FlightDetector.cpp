/***************************************************************************
 *   Copyright (C) 2026 by Stefan Kebekus                                  *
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

#include "flightlog/FlightDetector.h"

// NOTE: this file must not use GlobalObject, the clock or any other part of
// the app. Everything the detector knows comes in through process(),
// endFlight() and the AirfieldLookup, see FlightDetector. The unit test in
// tests/ compiles this file on its own and stops linking otherwise.

using namespace Qt::Literals::StringLiterals;


Flightlog::FlightDetector::FlightDetector(AirfieldLookup airfieldLookup, QObject* parent)
    : QObject(parent)
    , m_airfieldLookup(std::move(airfieldLookup))
{
}


auto Flightlog::FlightDetector::airfieldNear(const QGeoCoordinate& position) const -> std::optional<Airfield>
{
    if (!m_airfieldLookup) {
        return {};
    }
    auto airfield = m_airfieldLookup(position);
    if (!airfield.has_value() || (position.distanceTo(airfield->coordinate) > airfieldProximityM)) {
        return {};
    }
    // An airfield without elevation is ignored: every test compares the
    // altitude of the fix with the elevation of the airfield.
    if (!qIsFinite(airfield->coordinate.altitude())) {
        return {};
    }
    return airfield;
}


void Flightlog::FlightDetector::process(const Input& input)
{
    if (!input.timestamp.isValid() || !input.coordinate.isValid()) {
        return;
    }

    if (m_lastFixTime.isValid() && input.timestamp <= m_lastFixTime) {
        return;
    }
    m_lastFixTime = input.timestamp;

    const auto groundSpeed = input.groundSpeed;
    const auto altitudeAMSL = input.altitudeAMSL;

    // The two ground speeds that the fix is compared with, see the class
    // documentation. The ground speed is the airspeed minus the headwind, and
    // the wind is not known. The moving speed is therefore well below the
    // speeds that the aircraft flies at, so that a takeoff into a headwind is
    // still seen.
    const bool hasMinimumSpeed = input.minimumSpeed.isFinite();
    const auto defaultSpeed = Units::Speed::fromKMH(defaultSpeedKMH);
    const auto movingSpeed = hasMinimumSpeed ? movingSpeedFactor * input.minimumSpeed : defaultSpeed;
    const auto touchdownSpeed = hasMinimumSpeed ? input.minimumSpeed : defaultSpeed;

    switch (m_detectionState) {

    case Idle: {
        // Need valid ground speed to detect takeoff
        if (!groundSpeed.isFinite()) {
            return;
        }

        // Speed must exceed takeoff threshold
        if (groundSpeed < movingSpeed) {
            return;
        }

        // Check if near an airfield
        const auto closestAD = airfieldNear(input.coordinate);
        if (!closestAD.has_value()) {
            return;
        }

        // If already well above the airfield, this is not a takeoff
        auto airfieldElevation = Units::Distance::fromM(closestAD->coordinate.altitude());
        if (altitudeAMSL.isFinite() && airfieldElevation.isFinite()
            && (altitudeAMSL - airfieldElevation) > Units::Distance::fromFT(maxTakeoffAltitudeAGLFT)) {
            return;
        }

        // Near airfield and speed above threshold → enter takeoff phase.
        // The departure coordinate is the real GPS fix, not the airfield's
        // charted position.
        m_pendingDepartureICAO = closestAD->name;
        m_pendingDepartureCoordinate = input.coordinate;
        m_pendingDepartureElevation = airfieldElevation;
        m_pendingStartTime = input.timestamp;
        m_detectionState = TakeoffPhase;
        emit detectionStateChanged();
        break;
    }

    case TakeoffPhase: {
        // Abort takeoff detection if speed drops significantly
        // or if more than 1 minute has elapsed without altitude confirmation
        if ((groundSpeed.isFinite() && groundSpeed < takeoffAbortSpeedFactor * movingSpeed)
            || (m_pendingStartTime.isValid() && m_pendingStartTime.secsTo(input.timestamp) > takeoffConfirmTimeoutS)) {
            resetDetection();
            return;
        }

        // Check if altitude has gained enough above the airfield to confirm
        // takeoff. Where the height above the terrain is known, it must have
        // gained as much: a car on a road that lies above the airfield is
        // high above the airfield, but not above the ground.
        const auto altAGL = input.altitudeAGL;
        const bool aboveGround = !altAGL.isFinite() || altAGL > Units::Distance::fromFT(altitudeGainFT);
        if (altitudeAMSL.isFinite() && m_pendingDepartureElevation.isFinite()
            && (altitudeAMSL - m_pendingDepartureElevation) > Units::Distance::fromFT(altitudeGainFT)
            && aboveGround) {
            // Report the takeoff before the state change, so that whoever
            // reacts to the state finds the flight already there.
            m_detectionState = InFlight;
            emit takeoffDetected(m_pendingDepartureICAO,
                                 m_pendingDepartureCoordinate,
                                 m_pendingStartTime);
            emit detectionStateChanged();
        }
        break;
    }

    case InFlight: {
        // Outlanding detection: sustained low ground speed close to the
        // terrain directly underneath (not tied to any airfield) is treated
        // as a landing on its own. This is what makes an outlanding away
        // from any charted airfield get detected automatically and
        // promptly, rather than relying on the pilot to press "End Flight"
        // or waiting for the many-hours-long safety valve below. The
        // altitude gate matters: ground speed alone can read near zero
        // while still fully airborne — e.g. a glider circling in a strong
        // headwind — so low speed is only trusted close to the ground.
        const auto altAGL = input.altitudeAGL;
        const bool nearGround = altAGL.isFinite() && altAGL < Units::Distance::fromFT(landingAltitudeAGLFT);
        const bool lowSpeed = groundSpeed.isFinite() && groundSpeed < movingSpeed;
        if (nearGround && lowSpeed) {
            if (!m_lowSpeedEntryTime.isValid()) {
                m_lowSpeedEntryTime = input.timestamp;
            } else if (m_lowSpeedEntryTime.secsTo(input.timestamp) >= landingConfirmTimeoutS) {
                // The landing time is the time we first went slow and low,
                // not the time of this confirmation. endFlight() clears
                // m_lowSpeedEntryTime, so hand it a copy.
                const auto landingTime = m_lowSpeedEntryTime;
                endFlight(landingTime, input.coordinate);
                return;
            }
        } else {
            m_lowSpeedEntryTime = {};
        }

        // Last-resort safety valve: if we have been InFlight for more than
        // maxFlightDurationH with no GPS speed, auto-end the flight so the
        // recorder doesn't grow unbounded. Only reachable when the check
        // above can't engage (e.g. no terrain elevation data for this
        // region). A real flight in progress will have a valid ground speed
        // above the minimum, so it won't be affected.
        if (m_pendingStartTime.isValid()
            && m_pendingStartTime.secsTo(input.timestamp) > static_cast<qint64>(maxFlightDurationH * 3600)
            && (!groundSpeed.isFinite() || groundSpeed < movingSpeed)) {
            endFlight(input.timestamp, input.coordinate);
            return;
        }

        // Need valid AMSL altitude to detect landing near an airfield
        if (!altitudeAMSL.isFinite()) {
            return;
        }

        // Skip the expensive airfield lookup while well above ground
        if (altAGL.isFinite() && altAGL > Units::Distance::fromFT(landingAltitudeAGLFT * 3.0)) {
            return;
        }

        // Check if near an airport
        const auto closestAD = airfieldNear(input.coordinate);
        if (!closestAD.has_value()) {
            return;
        }

        // Check altitude above the airfield elevation
        auto airfieldElevation = Units::Distance::fromM(closestAD->coordinate.altitude());
        if (!airfieldElevation.isFinite()
            || (altitudeAMSL - airfieldElevation) > Units::Distance::fromFT(landingAltitudeAGLFT)) {
            return;
        }

        // Near airport and low altitude → enter landing phase
        m_landingPhaseEntryTime = input.timestamp;
        m_lowSpeedEntryTime = {};
        m_slowInLandingPhase = groundSpeed.isFinite() && groundSpeed < touchdownSpeed
            && (altitudeAMSL - airfieldElevation) <= Units::Distance::fromFT(touchdownHeightFT)
            && (!altAGL.isFinite() || altAGL <= Units::Distance::fromFT(touchdownHeightFT));
        m_detectionState = LandingPhase;
        emit detectionStateChanged();
        break;
    }

    case LandingPhase: {
        // A low pass in a headwind can be slow without touching down.
        // Require near-surface altitude for touchdown evidence. Missing
        // speed is never evidence of a stop.
        const auto closest = airfieldNear(input.coordinate);
        const auto height = closest.has_value() && altitudeAMSL.isFinite()
            ? altitudeAMSL - Units::Distance::fromM(closest->coordinate.altitude())
            : Units::Distance {};
        const bool nearSurface = height.isFinite()
            && height <= Units::Distance::fromFT(touchdownHeightFT)
            && height >= Units::Distance::fromM(-25.0)
            && (!input.altitudeAGL.isFinite() || input.altitudeAGL <= Units::Distance::fromFT(touchdownHeightFT));
        if (nearSurface && groundSpeed.isFinite() && groundSpeed < touchdownSpeed) {
            m_slowInLandingPhase = true;
        }

        // Independent, conservative evidence for finishing a recording that
        // ends before the normal 60 s confirmation: several recent fixes
        // close to the surface, at taxi/walking speed, ending almost stopped.
        if (nearSurface && groundSpeed.isFinite() && groundSpeed < Units::Speed::fromKMH(20)) {
            if (!m_lastTaxiTime.isValid() || m_lastTaxiTime.secsTo(input.timestamp) > 12
                || m_lastTaxiTime >= input.timestamp) {
                m_firstTaxiTime = input.timestamp;
            }
            m_lastTaxiTime = input.timestamp;
            m_lastTaxiCoordinate = input.coordinate;
            m_stoppedEvidence = m_firstTaxiTime.secsTo(input.timestamp) >= 8
                && groundSpeed < Units::Speed::fromKMH(10);
        } else {
            m_firstTaxiTime = {};
            m_lastTaxiTime = {};
            m_stoppedEvidence = false;
        }

        const bool slow = nearSurface && groundSpeed.isFinite() && groundSpeed < movingSpeed;
        if (!slow) {
            m_lowSpeedEntryTime = {};
        } else if (!m_lowSpeedEntryTime.isValid()) {
            m_lowSpeedEntryTime = input.timestamp;
        }
        if (m_lowSpeedEntryTime.isValid()
            && m_lowSpeedEntryTime.secsTo(input.timestamp) >= landingConfirmTimeoutS) {
            // Use the time we first went low as the landing time
            auto landingTime = m_landingPhaseEntryTime.isValid() ? m_landingPhaseEntryTime : input.timestamp;
            // Arrival coordinate is the real GPS fix, not the airfield's
            // charted position; the ICAO code is only a label, when found.
            QString arrivalICAO;
            const auto closestAD = airfieldNear(input.coordinate);
            if (closestAD.has_value()) {
                arrivalICAO = closestAD->name;
            }
            auto arrivalCoordinate = input.coordinate;
            m_landingCount++;
            auto landingCount = m_landingCount;

            // Reset state before emitting signals. Report the landing
            // before the state change, see the takeoff.
            m_detectionState = Idle;
            clearPendingState();
            emit landingDetected(arrivalICAO, arrivalCoordinate, landingTime, landingCount);
            emit detectionStateChanged();
            break;
        }

        // No full stop (yet). The flight goes on if the aircraft has climbed
        // back above the airfield, or has left its vicinity.
        bool flightGoesOn = false;
        const auto closestAD = airfieldNear(input.coordinate);
        if (!closestAD.has_value()) {
            flightGoesOn = true;
        } else if (altitudeAMSL.isFinite()) {
            auto elev = Units::Distance::fromM(closestAD->coordinate.altitude());
            flightGoesOn = elev.isFinite() && (altitudeAMSL - elev) > Units::Distance::fromFT(altitudeGainFT);
        }
        if (flightGoesOn) {
            // Count a landing only if there is evidence of a touchdown: a
            // ground speed below the touchdown speed during this landing
            // phase. A go-around, a low pass and a flight past the airfield
            // do not have it. Neither does a touch-and-go whose roll stays
            // above the touchdown speed; GPS data cannot tell it from a
            // go-around, and a logbook must not show landings that did not
            // happen.
            if (m_slowInLandingPhase) {
                m_landingCount++;
            }
            m_landingPhaseEntryTime = {};
            m_lowSpeedEntryTime = {};
            m_slowInLandingPhase = false;
            m_firstTaxiTime = {};
            m_lastTaxiTime = {};
            m_stoppedEvidence = false;
            m_detectionState = InFlight;
            emit detectionStateChanged();
        }
        break;
    }

    } // switch
}


bool Flightlog::FlightDetector::finishRecordingIfStopped()
{
    if (m_detectionState != LandingPhase || !m_stoppedEvidence) {
        return false;
    }
    const auto time = m_landingPhaseEntryTime;
    const auto coordinate = m_lastTaxiCoordinate;
    endFlight(time, coordinate);
    return true;
}


void Flightlog::FlightDetector::endFlight(const QDateTime& time, const QGeoCoordinate& position)
{
    if (m_detectionState != InFlight && m_detectionState != LandingPhase) {
        return;
    }

    // The arrival coordinate is the real GPS position, regardless of whether
    // an airfield is nearby — this is what makes an outlanding away from any
    // charted airfield still get a usable coordinate. The ICAO code is only
    // a label, filled in when an airfield happens to be close by.
    QString arrivalICAO;
    if (position.isValid()) {
        const auto closestAD = airfieldNear(position);
        if (closestAD.has_value()) {
            arrivalICAO = closestAD->name;
        }
    }
    // endFlight() is only ever invoked externally (manual "End Flight",
    // or the InFlight safety valve) to finalize a landing that the
    // automatic LandingPhase confirmation hasn't completed yet — so this
    // call always accounts for exactly one more landing than whatever
    // prior touch-and-goes already incremented m_landingCount to.
    auto landingCount = m_landingCount + 1;

    // Reset state before emitting signals. Report the landing before the
    // state change, see the takeoff in process().
    m_detectionState = Idle;
    clearPendingState();
    emit landingDetected(arrivalICAO, position, time, landingCount);
    emit detectionStateChanged();
}


void Flightlog::FlightDetector::resetDetection()
{
    if (m_detectionState == Idle) {
        return;
    }

    m_detectionState = Idle;
    clearPendingState();
    emit detectionStateChanged();
}


void Flightlog::FlightDetector::resumeFlight(const QDateTime& startTime, int landingCount)
{
    if (m_detectionState != Idle || !startTime.isValid()) {
        return;
    }

    clearPendingState();
    m_pendingStartTime = startTime;
    m_landingCount = qMax(landingCount, 0);
    m_detectionState = InFlight;
    emit detectionStateChanged();
}


void Flightlog::FlightDetector::clearPendingState()
{
    m_lastFixTime = {};
    m_pendingDepartureICAO.clear();
    m_pendingDepartureCoordinate = {};
    m_pendingDepartureElevation = {};
    m_pendingStartTime = {};
    m_landingPhaseEntryTime = {};
    m_landingCount = 0;
    m_lowSpeedEntryTime = {};
    m_slowInLandingPhase = false;
    m_firstTaxiTime = {};
    m_lastTaxiTime = {};
    m_lastTaxiCoordinate = {};
    m_stoppedEvidence = false;
}
