/***************************************************************************
 *   Copyright (C) 2019-2026 by Stefan Kebekus                             *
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

#include <QQmlEngine>
#include <QStandardPaths>
#include <QCryptographicHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>
#include <cmath>

#include "GlobalObject.h"
#include "GlobalSettings.h"
#include "dataManagement/DataManager.h"
#include "fileFormats/DataFileAbstract.h"
#include "navigation/Navigator.h"
#include "positioning/PositionProvider.h"


//
// Constructors and destructors
//

Navigation::Navigator::~Navigator()
{
    // Break all bindings before destruction proceeds
    m_hasAviationMapForCurrentLocation.takeBinding();
}


Navigation::Navigator::Navigator(QObject *parent) : GlobalObject(parent)
{
    m_aircraftFileName = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + u"/aircraft.json"_s;

    // Restore wind
    QSettings const settings;
    m_wind.setSpeed(Units::Speed::fromKN(settings.value(QStringLiteral("Wind/windSpeedInKT"), qQNaN()).toDouble()));
    m_wind.setDirectionFrom( Units::Angle::fromDEG(settings.value(QStringLiteral("Wind/windDirectionInDEG"), qQNaN()).toDouble()) );

    // Restore aircraft
    QFile file(m_aircraftFileName);
    Navigation::Aircraft newAircraft;
    if (file.open(QIODevice::ReadOnly))
    {
        (void)newAircraft.loadFromJSON(file.readAll());
    }
    else
    {
        auto cruiseSpeed = Units::Speed::fromKN(settings.value(QStringLiteral("Aircraft/cruiseSpeedInKTS"), 0.0).toDouble());
        auto descentSpeed = Units::Speed::fromKN(settings.value(QStringLiteral("Aircraft/descentSpeedInKTS"), 0.0).toDouble());
        auto fuelConsumption = Units::VolumeFlow::fromLPH(settings.value(QStringLiteral("Aircraft/fuelConsumptionInLPH"), 0.0).toDouble());
        newAircraft.setCruiseSpeed(cruiseSpeed);
        newAircraft.setDescentSpeed(descentSpeed);
        newAircraft.setFuelConsumption(fuelConsumption);
    }
    m_aircraft = newAircraft;
}


void Navigation::Navigator::deferredInitialization()
{
    connect(GlobalObject::positionProvider(), &Positioning::PositionProvider::positionInfoChanged, this, &Navigation::Navigator::updateAltitudeLimit);
    connect(GlobalObject::positionProvider(), &Positioning::PositionProvider::positionInfoChanged, this, &Navigation::Navigator::updateFlightStatus);

    connect(GlobalObject::positionProvider(), &Positioning::PositionProvider::positionInfoChanged, this, &Navigation::Navigator::updateRemainingRouteInfo);
    connect(this, &Navigation::Navigator::aircraftChanged, this, [this](){ updateRemainingRouteInfo(); });
    connect(this, &Navigation::Navigator::windChanged, this, [this](){ updateRemainingRouteInfo(); });
    connect(flightRoute(), &Navigation::FlightRoute::waypointsChanged, this, [this](){ clearActiveFlightPlan(); updateRemainingRouteInfo(); });
    connect(this, &Navigator::activeFlightPlanChanged, flightRoute(), &FlightRoute::summaryChanged);
    connect(this, &Navigator::activeFlightPlanChanged, this, &Navigator::updateRemainingRouteInfo);
    restoreActiveFlightPlan();

    connect(GlobalObject::dataManager()->aviationMaps(), &DataManagement::Downloadable_MultiFile::downloadablesChanged, this,
            [this]() { m_aviationMapsGeneration = m_aviationMapsGeneration.value() + 1; });
    m_hasAviationMapForCurrentLocation.setBinding([this]() {return computeHasAviationMapForCurrentLocation();});
}


//
// Getter Methods
//

Navigation::FlightRoute* Navigation::Navigator::flightRoute()
{
    if (m_flightRoute.isNull())
    {
        m_flightRoute = new FlightRoute(this);
        m_flightRoute->load(m_flightRouteFileName);
        connect(m_flightRoute, &Navigation::FlightRoute::waypointsChanged, this, [this]() {if (m_flightRoute != nullptr) {(void)m_flightRoute->save(m_flightRouteFileName);}});
        QQmlEngine::setObjectOwnership(m_flightRoute, QQmlEngine::CppOwnership);
    }
    return m_flightRoute;
}


// The snapshot is local to this aircraft and exact ordered route. It is not
// exported or embedded in route-library files.
QByteArray Navigation::Navigator::flightPlanIdentity()
{
    return QCryptographicHash::hash(flightRoute()->toGeoJSON() + '\0' + aircraft().toJSON(),
                                     QCryptographicHash::Sha256).toHex();
}

bool Navigation::Navigator::validateActiveFlightPlan(const QVariantMap& plan)
{
    if (plan.value(u"version"_s).toInt() != 1) return false;
    const auto rows = plan.value(u"legs"_s).toList();
    const auto legs = flightRoute()->legs();
    if (rows.isEmpty() || rows.size() != legs.size() || rows.size() > 200) return false;
    auto finite = [](const QVariantMap& row, const QString& key, double lo, double hi) {
        bool ok = false;
        const auto v = row.value(key);
        const double n = v.toDouble(&ok);
        return v.isValid() && !v.isNull() && ok && std::isfinite(n) && n >= lo && n <= hi;
    };
    for (qsizetype i=0; i<rows.size(); ++i) {
        const auto row = rows.at(i).toMap();
        if (!finite(row,u"nm"_s,0.000001,10000) || !finite(row,u"minutes"_s,0.000001,100000)
            || !finite(row,u"altitudeFt"_s,0,50000) || !finite(row,u"windFrom"_s,0,359.9999999)
            || !finite(row,u"windKt"_s,0,500) || !finite(row,u"gs"_s,0.000001,1000)
            || std::abs(row.value(u"nm"_s).toDouble()-legs.at(i).distance().toNM()) > 0.001)
            return false;
        if (row.contains(u"fuelL"_s) && !row.value(u"fuelL"_s).isNull()
            && !finite(row,u"fuelL"_s,0,100000)) return false;
    }
    const auto mode=plan.value(u"windMode"_s).toString();
    if (mode!=u"forecast"_s && mode!=u"manual"_s && mode!=u"stillAir"_s) return false;
    if (mode==u"forecast"_s && !finite(plan,u"validUntil"_s,1,1e12)) return false;
    return true;
}

bool Navigation::Navigator::activateFlightPlan(const QString& json)
{
    if (json.size()>512000) return false;
    QJsonParseError error;
    const auto doc=QJsonDocument::fromJson(json.toUtf8(),&error);
    if (error.error!=QJsonParseError::NoError || !doc.isObject()) return false;
    auto plan=doc.object().toVariantMap();
    if (!validateActiveFlightPlan(plan)) return false;
    if (plan.value(u"windMode"_s).toString()==u"forecast"_s &&
        plan.value(u"validUntil"_s).toDouble()<=QDateTime::currentSecsSinceEpoch()) return false;
    QSettings settings;
    settings.setValue(u"ActiveFlightPlan/identity"_s, flightPlanIdentity());
    settings.setValue(u"ActiveFlightPlan/snapshot"_s, json);
    settings.sync();
    if (settings.status()!=QSettings::NoError) return false;
    m_activeFlightPlan=plan;
    emit activeFlightPlanChanged();
    return true;
}

void Navigation::Navigator::restoreActiveFlightPlan()
{
    QSettings settings;
    if (settings.value(u"ActiveFlightPlan/identity"_s).toByteArray()!=flightPlanIdentity()) {
        settings.remove(u"ActiveFlightPlan"_s);
        return;
    }
    const auto doc=QJsonDocument::fromJson(settings.value(u"ActiveFlightPlan/snapshot"_s).toString().toUtf8());
    const auto plan=doc.object().toVariantMap();
    if (validateActiveFlightPlan(plan)) {
        m_activeFlightPlan=plan;
        emit activeFlightPlanChanged();
    } else settings.remove(u"ActiveFlightPlan"_s);
}

void Navigation::Navigator::clearActiveFlightPlan()
{
    if (m_activeFlightPlan.isEmpty()) return;
    m_activeFlightPlan.clear();
    QSettings settings;
    settings.remove(u"ActiveFlightPlan"_s);
    settings.sync();
    emit activeFlightPlanChanged();
}

QString Navigation::Navigator::activeFlightPlanWarning() const
{
    if (m_activeFlightPlan.isEmpty()) return {};
    if (m_activeFlightPlan.value(u"windMode"_s).toString()==u"forecast"_s &&
        m_activeFlightPlan.value(u"validUntil"_s).toDouble()<=QDateTime::currentSecsSinceEpoch())
        return tr("Flight plan: forecast outdated. Saved estimate only.");
    if (m_activeFlightPlan.value(u"durationKind"_s).toString()==u"cruise-estimate"_s)
        return tr("Flight plan active — cruise-only experimental estimate; climb/descent not included.");
    return tr("Flight plan active — experimental estimate; not validated for flight.");
}

//
 // Setter Methods
//

void Navigation::Navigator::setAircraft(const Navigation::Aircraft& newAircraft)
{
    if (newAircraft == m_aircraft)
    {
        return;
    }

    // Save aircraft atomically; the helper logs failures.
    (void)FileFormats::DataFileAbstract::saveFileAtomically(m_aircraftFileName, newAircraft.toJSON());

    // Set new aircraft
    m_aircraft = newAircraft;
    clearActiveFlightPlan();
    emit aircraftChanged();
}


void Navigation::Navigator::setFlightStatus(FlightStatus newFlightStatus)
{
    if (m_flightStatus == newFlightStatus)
    {
        return;
    }

    m_flightStatus = newFlightStatus;
    emit flightStatusChanged();
}


void Navigation::Navigator::setWind(Weather::Wind newWind)
{
    if (newWind == m_wind)
    {
        return;
    }
    clearActiveFlightPlan();

    // Save wind
    QSettings settings;
    settings.setValue(QStringLiteral("Wind/windSpeedInKT"), newWind.speed().toKN());
    settings.setValue(QStringLiteral("Wind/windDirectionInDEG"), newWind.directionFrom().toDEG());

    // Set new wind
    m_wind = newWind;
    emit windChanged();
}


//
// Slots
//

void Navigation::Navigator::updateAltitudeLimit()
{  
    auto info = GlobalObject::positionProvider()->positionInfo();
    if (!info.isValid())
    {
        return;
    }

    auto altLimit = GlobalObject::globalSettings()->airspaceAltitudeLimit();
    auto trueAltitude = info.trueAltitudeAMSL();
    if (altLimit.isFinite() &&
        trueAltitude.isFinite() &&
        (trueAltitude + Units::Distance::fromFT(1000) > altLimit))
    {
        // Round trueAltitude+1000ft up to nearest 500ft and set that as a new limit
        auto newAltLimit = Units::Distance::fromFT(500.0*qCeil(trueAltitude.toFeet()/500.0+2.0));
        GlobalObject::globalSettings()->setAirspaceAltitudeLimit(newAltLimit);
        emit airspaceAltitudeLimitAdjusted();
    }
}


void Navigation::Navigator::updateFlightStatus()
{
    auto info = GlobalObject::positionProvider()->positionInfo();
    if (!info.isValid())
    {
        setFlightStatus(Unknown);
        return;
    }

    // Get ground speed
    auto GS = info.groundSpeed();
    if (!GS.isFinite())
    {
        setFlightStatus(Unknown);
        return;
    }

    // Get aircraft minimum speed. Many users never set it.
    auto aircraftMinSpeed = m_aircraft.value().minimumSpeed();
    if (!aircraftMinSpeed.isFinite())
    {
        aircraftMinSpeed = defaultMinimumSpeed;
    }

    // Go to ground mode if ground speed is less then aircraftMinSpeed-flightSpeedHysteresis
    if (m_flightStatus == Flight)
    {
        // If we are in flight at present, go back to ground mode only if the ground speed is less than minFlightSpeedInKT-flightSpeedHysteresis
        if ( GS < aircraftMinSpeed-flightSpeedHysteresis)
        {
            setFlightStatus(Ground);
        }
        return;
    }

    // Go to flight mode if ground speed is more than aircraftMinSpeed
    if ( GS > aircraftMinSpeed )
    {
        setFlightStatus(Flight);
    }
}


void Navigation::Navigator::updateRemainingRouteInfo()
{
    auto info = GlobalObject::positionProvider()->positionInfo();

    // If there are no waypoints, then there is no remaining route info
    auto geoPath = flightRoute()->geoPath();
    if (geoPath.isEmpty())
    {
        RemainingRouteInfo rrInfo;
        rrInfo.status = RemainingRouteInfo::NoRoute;
        m_remainingRouteInfo = rrInfo;
        return;
    }

    // If there is no valid positionInfo, then there is no remaining route info
    if (!info.isValid())
    {
        RemainingRouteInfo rrInfo;
        rrInfo.status = RemainingRouteInfo::PositionUnknown;
        m_remainingRouteInfo = rrInfo;
        return;
    }

    // If we are close to the endpoint and not in flight, then we do not give a remaining route info. In flight, the
    // info continues all the way to the endpoint. Note that the flight status is "Unknown" and not "Ground" before
    // the first take-off.
    const auto &finalCoordinate = geoPath[geoPath.size() - 1];
    if ((m_flightStatus != Flight) && Units::Distance::fromM(finalCoordinate.distanceTo(info.coordinate())) < Leg::nearThreshold)
    {
        RemainingRouteInfo rrInfo;
        rrInfo.status = RemainingRouteInfo::NearDestination;
        m_remainingRouteInfo = rrInfo;
        return;
    }

    //
    // Figure out what the current leg is
    //
    auto legs = flightRoute()->legs();

    // If the flight route contains one waypoint only, then create an artificial leg from the current position
    // to the one waypoint of the route.
    if (flightRoute()->size() == 1)
    {
        auto start = Positioning::PositionProvider::lastValidCoordinate();
        auto end = flightRoute()->waypoints()[0];
        legs += Leg(start, end);
    }

    // Check legs that we are following, and take the last one
    qsizetype currentLeg = -1;
    for(auto i=legs.size()-1; i>=0; i--)
    {
        if (legs[i].isFollowing(info))
        {
            currentLeg = i;
            break;
        }
    }

    // If no current leg found, check legs that we are near to, and take the last one.
    if (currentLeg < 0)
    {
        for(auto i=legs.size()-1; i>=0; i--)
        {
            if (legs[i].isNear(info))
            {
                currentLeg = i;
                break;
            }
        }
    }

    // If still no current leg found, then abort
    if (currentLeg < 0)
    {
        RemainingRouteInfo rrInfo;
        rrInfo.status = RemainingRouteInfo::OffRoute;
        m_remainingRouteInfo = rrInfo;
        return;
    }

    //
    //
    //
    RemainingRouteInfo rri;
    rri.status = RemainingRouteInfo::OnRoute;
    Leg const legToNextWP(info.coordinate(), legs[currentLeg].endPoint());
    auto dist = legToNextWP.distance();
    const auto planRows=activeFlightPlanLegs();
    const bool planned=planRows.size()==legs.size() && !planRows.isEmpty();
    const auto plannedRow=planned?planRows.at(currentLeg).toMap():QVariantMap{};
    auto ETE = planned
        ? Units::Timespan::fromS(60*plannedRow.value(u"minutes"_s).toDouble()
                   * dist.toNM()/plannedRow.value(u"nm"_s).toDouble())
        : legToNextWP.ETE(m_wind, m_aircraft);

    // If bearing is less than +/- 30°, then use current ground speed to
    // estimate ETE for leg to next waypoint
    if (legToNextWP.TC().isFinite() &&
            info.trueTrack().isFinite() &&
            info.groundSpeed().isFinite() &&
            (info.groundSpeed() > Units::Speed::fromKN(10.0)) )
    {
        auto bearing = legToNextWP.TC()-info.trueTrack();
        auto bearingDEG = bearing.toDEG();

        if ((bearingDEG < 30) || (bearingDEG > 360-30))
        {
            ETE = dist/(bearing.cos()*info.groundSpeed());
        }
    }

    rri.nextWP = legToNextWP.endPoint();
    rri.nextWP_DIST = dist;
    rri.nextWP_ETE  = ETE;
    if (ETE.isFinite())
    {
        rri.nextWP_ETA = QDateTime::currentDateTimeUtc().addSecs( qRound64(rri.nextWP_ETE.toS()) );
    }
    rri.nextWP_TC = legToNextWP.TC();

    if (currentLeg < legs.size()-1)
    {
        for(auto i=currentLeg+1; i<legs.size(); i++)
        {
            dist += legs[i].distance();
            ETE += planned ? Units::Timespan::fromS(60*planRows.at(i).toMap().value(u"minutes"_s).toDouble())
                           : legs[i].ETE(m_wind, m_aircraft);
        }

        rri.finalWP = legs.last().endPoint();
        rri.finalWP_DIST = dist;
        rri.finalWP_ETE  = ETE;
        if (ETE.isFinite())
        {
            rri.finalWP_ETA = QDateTime::currentDateTimeUtc().addSecs( qRound64(rri.finalWP_ETE.toS()) ).toUTC();
        }
    }

    if (planned) {
        rri.note=activeFlightPlanWarning()+tr(" • %1 ft MSL • %2°/%3 kt (planned)")
            .arg(qRound(plannedRow.value(u"altitudeFt"_s).toDouble()))
            .arg(qRound(plannedRow.value(u"windFrom"_s).toDouble())%360)
            .arg(qRound(plannedRow.value(u"windKt"_s).toDouble()));
        m_remainingRouteInfo = rri;
        return;
    }
    QStringList complaints;
    if (!m_aircraft.value().cruiseSpeed().isFinite())
    {
        complaints += tr("Cruise speed not specified.");
    }
    if (!m_wind.speed().isFinite())
    {
        complaints += tr("Wind speed not specified.");
    }
    if (!m_wind.directionFrom().isFinite())
    {
        complaints += tr("Wind direction not specified.");
    }
    if (!complaints.isEmpty())
    {
        rri.note = tr("Computation incomplete. %1").arg(complaints.join(QStringLiteral(" ")));
    }

    m_remainingRouteInfo = rri;
}


bool Navigation::Navigator::computeHasAviationMapForCurrentLocation()
{
    // Register a dependency on the map list generation, see Navigator.h
    (void)m_aviationMapsGeneration.value();

    auto coordinate = GlobalObject::positionProvider()->approximateLastValidCoordinate();
    auto aviationMaps = GlobalObject::dataManager()->aviationMaps()->downloadables();
    for(auto* map : std::as_const(aviationMaps))
    {
        if (map->hasFile() && map->boundingBox().contains(coordinate))
        {
            return true;
        }
    }
    return false;
}
