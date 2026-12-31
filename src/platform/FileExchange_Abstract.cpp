/***************************************************************************
 *   Copyright (C) 2019-2025 by Stefan Kebekus                             *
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

#include <QImage>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonValue>
#include <QStringDecoder>
#include <QMimeDatabase>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QUrl>

#include "GlobalSettings.h"
#include "fileFormats/CUB.h"
#include "fileFormats/CUP.h"
#include "fileFormats/FPL.h"
#include "fileFormats/GeoTIFF.h"
#include "fileFormats/MBTILES.h"
#include "fileFormats/MapURL.h"
#include "fileFormats/OpenAir.h"
#include "fileFormats/PLN.h"
#include "fileFormats/TripKit.h"
#include "flightlog/FlightLogExportJSON.h"
#include "geomaps/GeoJSON.h"
#include "geomaps/VAC.h"
#include "platform/FileExchange_Abstract.h"
#include "traffic/TrafficDataProvider.h"
#include "traffic/TrafficDataSource_File.h"

using namespace Qt::Literals::StringLiterals;


Platform::FileExchange_Abstract::FileExchange_Abstract(QObject *parent)
    : GlobalObject(parent)
{
}



//
// Methods
//

void Platform::FileExchange_Abstract::saveContent(const QByteArray& content, const QString& mimeType, const QString& fileNameSuffix, const QString& fileNameTemplate)
{
    Q_UNUSED(content)
    Q_UNUSED(mimeType)
    Q_UNUSED(fileNameSuffix)
    Q_UNUSED(fileNameTemplate)
}


void Platform::FileExchange_Abstract::exportAircraftProfiles(const QString& document)
{
    const QByteArray content = document.toUtf8();
    if (content.isEmpty() || content.size() > 256 * 1024)
    {
        emit saveContentResult(tr("Aircraft profile document exceeds the maximum size."));
        return;
    }
    const auto mime = u"application/json"_s;
    const auto suffix = u"json"_s;
    const auto name = u"Enroute-Flugzeugprofile.enroute-aircraft"_s;
#if defined(Q_OS_ANDROID)
    saveContent(content, mime, suffix, name);
#else
    const auto result = shareContent(content, mime, suffix, name);
#if defined(Q_OS_IOS)
    if (!result.isEmpty())
        emit saveContentResult(result);
#else
    emit saveContentResult(result);
#endif
#endif
}


void Platform::FileExchange_Abstract::processAircraftProfileFile(const QString& path)
{
    const auto content = FileFormats::DataFileAbstract::readFileURLBounded(path, 256 * 1024);
    const auto json = QJsonDocument::fromJson(content);
    const auto object=json.object();
    const auto format=object.value(u"format"_s).toString();
    if (!json.isObject() || (format!=u"enroute-aircraft-profiles"_s && format!=u"enroute-aircraft-library"_s
                             && object.value(u"content"_s).toString()!=u"aircraft"_s))
    {
        emit importError(tr("Invalid, unreadable or oversized aircraft profile document."));
        return;
    }
    // The QML validator checks the complete schema and previews before storage.
    emit aircraftProfilesReceived(QString::fromUtf8(content));
}


void Platform::FileExchange_Abstract::processFileOpenRequest(const QByteArray& path)
{
    if (path.isEmpty())
    {
        return;
    }
    processFileOpenRequest(QString::fromUtf8(path).simplified(), {});
}


void Platform::FileExchange_Abstract::processFileOpenRequest(const QString& path)
{
    if (path.isEmpty())
    {
        return;
    }
    processFileOpenRequest(path.simplified(), {});
}

void Platform::FileExchange_Abstract::processFileOpenRequest(const QString& path, const QString& unmingledFilename)
{
    /*
     * Check for location MapURLs
     */
    FileFormats::MapURL const mapURL(path);
    if (mapURL.isValid())
    {
        emit openWaypointRequest(mapURL.waypoint());
        return;
    }


    // Recognize the dedicated file suffix before the generic importer (which
    // also reads routes, maps and flight logs). The Android profile picker uses
    // processAircraftProfileFile directly, even for renamed JSON documents.
    if (path.endsWith(u".enroute-aircraft.json"_s, Qt::CaseInsensitive)
        || unmingledFilename.endsWith(u".enroute-aircraft.json"_s, Qt::CaseInsensitive))
    {
        processAircraftProfileFile(path);
        return;
    }

    if (path.endsWith(u".json"_s,Qt::CaseInsensitive) || unmingledFilename.endsWith(u".json"_s,Qt::CaseInsensitive))
    {
        // The Android content URI must be opened through the bounded, permission-
        // preserving reader, not via a second QFile/QUrl conversion in QML.
        // Obstacle files may be much larger than the aircraft-profile limit.
        const auto content=FileFormats::DataFileAbstract::readFileURLBounded(path,8*1024*1024);
        const auto json=QJsonDocument::fromJson(content);
        const auto object=json.object();
        const auto format=object.value(u"format"_s).toString();
        if (json.isObject() && format==u"enroute-obstacles-v1"_s)
        {
            QStringDecoder decoder(QStringDecoder::Utf8);
            const QString document=decoder(content);
            if (decoder.hasError())
                emit importError(tr("Invalid UTF-8 obstacle catalogue."));
            else
                emit openFileRequest(path, document, ObstacleCatalogue);
            return;
        }
        if (path.endsWith(u".enroute-obstacles.json"_s,Qt::CaseInsensitive)
            || unmingledFilename.endsWith(u".enroute-obstacles.json"_s,Qt::CaseInsensitive))
        {
            emit importError(tr("Invalid, unreadable or oversized obstacle catalogue."));
            return;
        }
        if (content.size()<=256*1024 && json.isObject() && (format==u"enroute-aircraft-profiles"_s || format==u"enroute-aircraft-library"_s
                               || object.value(u"content"_s).toString()==u"aircraft"_s))
        {
            emit aircraftProfilesReceived(QString::fromUtf8(content));
            return;
        }
    }

    auto file = FileFormats::DataFileAbstract::openFileURL(path);
    const QString myPath = file->fileName();

    /*
     * Get MIME Type
     */

    QMimeDatabase const dataBase;
    auto mimeType = dataBase.mimeTypeForData(file.data());


    /*
     * Check for various possible file formats/contents
     */

    // Flight Route in GPX format
    if ((mimeType.inherits(QStringLiteral("application/xml"))) || (mimeType.name() == u"application/x-gpx+xml"))
    {
        const FileFormats::PLN pln(path);
        if (pln.isValid())
        {
            emit openFileRequest(path, {}, FlightRoute);
            return;
        }
        const FileFormats::FPL fpl(path);
        if (fpl.isValid())
        {
            emit openFileRequest(path, {}, FlightRoute);
            return;
        }
        emit openFileRequest(path, {}, FlightRouteOrWaypointLibrary);
        return;
    }

    // GeoJSON file
    auto fileContent = GeoMaps::GeoJSON::inspect(myPath);
    if (fileContent == GeoMaps::GeoJSON::flightRoute)
    {
        emit openFileRequest(path, {}, FlightRoute);
        return;
    }
    if (fileContent == GeoMaps::GeoJSON::waypointLibrary)
    {
        emit openFileRequest(path, {}, WaypointLibrary);
        return;
    }
    if (fileContent == GeoMaps::GeoJSON::valid)
    {
        emit openFileRequest(path, {}, FlightRouteOrWaypointLibrary);
        return;
    }

    // FLARM Simulator file
    if (Traffic::TrafficDataSource_File::containsFLARMSimulationData(myPath))
    {
        auto* source = new Traffic::TrafficDataSource_File(false, myPath, GlobalObject::trafficDataProvider());
        GlobalObject::trafficDataProvider()->addDataSource(source); // Will take ownership of source
        source->connectToTrafficReceiver();
        return;
    }

    // MBTiles containing a vector map
    FileFormats::MBTILES mbtiles(myPath);
    if (mbtiles.format() == FileFormats::MBTILES::Vector)
    {
        emit openFileRequest(path, {}, VectorMap);
        return;
    }

    // MBTiles containing a raster map
    if (mbtiles.format() == FileFormats::MBTILES::Raster)
    {
        emit openFileRequest(path, {}, RasterMap);
        return;
    }

    // Flight log JSON (Enroute's own export format). Builds without the flight
    // log do not offer the import, because it would store flights that the
    // user cannot see. This check comes before the check for CUP files: a
    // flight log can be written on a single line, and a text file of a single
    // line counts as a CUP file without waypoints.
    if (GlobalObject::globalSettings()->flightLogEnabled() && Flightlog::FlightLogExportJSON::isValid(myPath))
    {
        emit openFileRequest(path, {}, FlightLogJSON);
        return;
    }

    // CUP file
    if (FileFormats::CUP::mimeTypes().contains(mimeType.name()))
    {
        FileFormats::CUP const cup(myPath);
        if (cup.isValid())
        {
            emit openFileRequest(path, {}, WaypointLibrary);
            return;
        }
    }

    // VAC
    if (GeoMaps::VAC::mimeTypes().contains(mimeType.name()))
    {
        const GeoMaps::VAC vac(path, unmingledFilename);
        if (vac.isValid())
        {
            emit openVACRequest(vac);
            return;
        }
        // VAC could not be loaded even though we have one of the supported MIME types.
        // If the file is in GeoTIFF format, then it could be that the geographic projection
        // is unsupported. In that case, issue a more detailed error message here.
        if (FileFormats::GeoTIFF::mimeTypes().contains(mimeType.name()))
        {
            FileFormats::GeoTIFF const geoTIFF(path);
            if (!geoTIFF.error().isEmpty())
            {
                emit importError(tr("Unable to extract georeferencing information from the file. %1").arg(geoTIFF.error()));
                return;
            }
        }
        emit importError(tr("Unable to extract georeferencing information from the file."));
        return;
    }

    // Image
    if (mimeType.name().startsWith(u"image"_s))
    {
        QImage const img(myPath);
        if (!img.isNull())
        {
            emit openFileRequest(path, {}, Image);
            return;
        }
    }

    // TripKits
    if (FileFormats::TripKit::mimeTypes().contains(mimeType.name()))
    {
        FileFormats::TripKit const tripKit(myPath);
        if (tripKit.isValid())
        {
            emit openFileRequest(path, tripKit.name(), TripKit);
            return;
        }
    }

    // ZipFiles
    if (FileFormats::ZipFile::mimeTypes().contains(mimeType.name()))
    {
        FileFormats::ZipFile const zipFile(myPath);
        if (zipFile.isValid())
        {
            emit openFileRequest(path, {}, ZipFile);
            return;
        }
    }

    // CUB
    QString info;
    if (FileFormats::CUB::isValid(myPath, &info))
    {
        emit openFileRequest(path, info, Cub);
        return;
    }

    // OpenAir
    if (FileFormats::OpenAir::isValid(myPath, &info))
    {
        emit openFileRequest(path, info, OpenAir);
        return;
    }

    emit openFileRequest(path, {}, UnknownFunction);
}


void Platform::FileExchange_Abstract::processText(const QString& text)
{
    FileFormats::MapURL const mapURL(text);
    if (mapURL.isValid())
    {
        emit openWaypointRequest(mapURL.waypoint());
        return;
    }
    emit unableToProcessText(text);
}

