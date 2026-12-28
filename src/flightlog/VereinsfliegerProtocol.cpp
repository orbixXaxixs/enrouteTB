// SPDX-License-Identifier: GPL-3.0-or-later
#include "flightlog/VereinsfliegerProtocol.h"

#include <QJsonDocument>
#include <QJsonValue>
#include <QTimeZone>
#include <QUrl>
#include <QUuid>
#include <cmath>

#include "flightlog/EngineTime.h"

using namespace Qt::Literals::StringLiterals;
namespace Flightlog::VF {
namespace {
QString text(const QJsonObject& row, const QString& key) {
    return row.value(key).toString().trimmed();
}
QString normalizedCallsign(const QString& value) {
    return value.trimmed().toUpper();
}
QDateTime utcIso(const QVariant& value) {
    auto s = value.toString();
    if (!s.endsWith(u'Z')) return {};
    return QDateTime::fromString(s, Qt::ISODateWithMs).toUTC();
}
QTime parseClock(const QString& value) {
    auto result = QTime::fromString(value, u"HH:mm:ss"_s);
    if (!result.isValid()) result = QTime::fromString(value, u"HH:mm"_s);
    return result;
}
QDateTime dateClock(const QDate& date, const QString& clock) {
    const auto t = parseClock(clock);
    if (!date.isValid() || !t.isValid()) return {};
    return QDateTime(date, t, QTimeZone::UTC);
}
QString utcDateTime(const QDateTime& value) {
    return value.toUTC().toString(u"yyyy-MM-dd HH:mm"_s);
}
int readMinutes(const QJsonValue& value) {
    if (value.isUndefined() || value.isNull()) return EngineTime::unknown;
    bool ok = false;
    double hours = value.isDouble() ? value.toDouble() : value.toString().toDouble(&ok);
    if (value.isDouble()) ok = true;
    if (!ok || !std::isfinite(hours) || hours < 0 || hours > EngineTime::maximum / 60.0 + 1e-5)
        return EngineTime::invalid;
    return static_cast<int>(std::lround(hours * 60));
}
bool intervalsClose(const QDateTime& a, const QDateTime& b,
                    const QDateTime& c, const QDateTime& d) {
    if (!a.isValid() || !b.isValid() || !c.isValid() || !d.isValid() || b < a || d < c) return true;
    return qAbs(a.secsTo(c)) <= 600 || (a.addSecs(-300) <= d && c <= b.addSecs(300));
}
bool listRow(const QJsonValue& value) {
    return value.isObject() && !text(value.toObject(), u"callsign"_s).isEmpty()
        && integer(value.toObject().value(u"flid"_s)) > 0;
}
}
QByteArray encodeForm(const Form& fields) {
    QByteArray result;
    for (auto it = fields.cbegin(); it != fields.cend(); ++it) {
        if (!result.isEmpty()) result += '&';
        result += QUrl::toPercentEncoding(it.key()) + '=' + QUrl::toPercentEncoding(it.value());
    }
    return result;
}
std::optional<Draft> parseDraft(const QVariantMap& entry) {
    Draft d;
    d.uuid = entry.value(u"uuid"_s).toString();
    if (QUuid::fromString(d.uuid).isNull()) return {};
    d.uuid = QUuid::fromString(d.uuid).toString(QUuid::WithoutBraces);
    d.callsign = normalizedCallsign(entry.value(u"callsign"_s).toString());
    d.departure = entry.value(u"departure"_s).toString().trimmed();
    d.arrival = entry.value(u"arrival"_s).toString().trimmed();
    d.launch = entry.value(u"launch"_s).toString();
    d.pilot = entry.value(u"pilot"_s).toString();
    d.comment = entry.value(u"comment"_s).toString();
    d.start = utcIso(entry.value(u"start"_s));
    d.end = utcIso(entry.value(u"end"_s));
    d.offBlock = utcIso(entry.value(u"offBlock"_s));
    d.onBlock = utcIso(entry.value(u"onBlock"_s));
    const auto readInt = [&entry](const QString& name, int fallback) {
        if (!entry.contains(name)) return fallback;
        bool ok = false;
        int n = entry.value(name).toInt(&ok);
        return ok ? n : EngineTime::invalid;
    };
    d.landings = readInt(u"landings"_s, 0);
    d.engineMinutes = readInt(u"engineMinutes"_s, -1);
    d.meterStart = readInt(u"meterStart"_s, -1);
    d.meterEnd = readInt(u"meterEnd"_s, -1);
    if ((!d.offBlock.isValid() && !entry.value(u"offBlock"_s).toString().isEmpty())
        || (!d.onBlock.isValid() && !entry.value(u"onBlock"_s).toString().isEmpty())) return {};
    return d;
}
QString validateUpload(const Draft& d, int chargeMode, bool omitMeters) {
    if (d.callsign.isEmpty() || d.departure.isEmpty() || d.arrival.isEmpty() ||
        !d.start.isValid() || !d.end.isValid() || d.end < d.start ||
        d.end > QDateTime::currentDateTimeUtc() || d.start.secsTo(d.end) > 86400 ||
        d.landings < 1 || d.landings > 99)
        return u"Kennzeichen, Flugplätze, abgeschlossener Flug (UTC) und Landungszahl prüfen."_s;
    if (d.launch != u"self"_s)
        return u"Die direkte Übertragung ist derzeit nur für Eigenstart/Motorflug freigegeben."_s;
    if (chargeMode != 1 && chargeMode != 2)
        return u"Bitte Abrechnungsmodus ausdrücklich wählen."_s;
    if (d.offBlock.isValid() != d.onBlock.isValid() ||
        (d.offBlock.isValid() && (d.offBlock > d.start || d.onBlock < d.end ||
         d.offBlock.date() != d.start.date() || d.onBlock.date() != d.end.date())))
        return u"Blockzeiten fehlen, sind widersprüchlich oder liegen auf einem anderen UTC-Tag als Start/Landung. Bitte im Flugbuch prüfen."_s;
    const EngineTime engine{d.engineMinutes, d.meterStart, d.meterEnd};
    if (!engine.valid()) return u"Motorzeit und Zählerstände prüfen."_s;
    if (engine.duration() >= 0 && engine.resolvedStart() < 0 && !omitMeters)
        return u"Motorlaufzeit allein ist kein Vereinsflieger-Zählerstand. Zählerstand ergänzen oder Übertragung ohne Motorzähler ausdrücklich wählen."_s;
    return {};
}
Form flightForm(const Draft& d, qint64 uid, int chargeMode) {
    Form fields {
        {u"callsign"_s, d.callsign}, {u"uidpilot"_s, QString::number(uid)},
        {u"starttype"_s, u"E"_s}, {u"departuretime"_s, utcDateTime(d.start)},
        {u"arrivaltime"_s, utcDateTime(d.end)}, {u"departurelocation"_s, d.departure},
        {u"arrivallocation"_s, d.arrival}, {u"landingcount"_s, QString::number(d.landings)},
        {u"ftid"_s, u"10"_s}, {u"chargemode"_s, QString::number(chargeMode)},
    };
    if (!d.comment.isEmpty()) fields.insert(u"comment"_s, d.comment);
    if (d.offBlock.isValid() && d.onBlock.isValid()) {
        fields.insert(u"offblock"_s, d.offBlock.toUTC().toString(u"HH:mm"_s));
        fields.insert(u"onblock"_s, d.onBlock.toUTC().toString(u"HH:mm"_s));
    }
    const EngineTime engine{d.engineMinutes, d.meterStart, d.meterEnd};
    // REST §3.1 accepts industrial hours with up to five decimal places.
    if (engine.valid() && engine.resolvedStart() >= 0 && engine.resolvedEnd() >= 0) {
        fields.insert(u"motorstart"_s, QString::number(engine.resolvedStart() / 60.0, 'f', 5));
        fields.insert(u"motorend"_s, QString::number(engine.resolvedEnd() / 60.0, 'f', 5));
    }
    return fields;
}
qint64 integer(const QJsonValue& value) {
    if (value.isDouble()) return value.toInteger(-1);
    bool ok = false;
    const auto result = value.toString().toLongLong(&ok);
    return ok ? result : -1;
}
std::optional<QJsonObject> object(const QByteArray& response) {
    QJsonParseError err;
    const auto doc = QJsonDocument::fromJson(response, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) return {};
    return doc.object();
}
std::optional<QJsonArray> flightList(const QByteArray& response) {
    QJsonParseError err;
    const auto doc = QJsonDocument::fromJson(response, &err);
    if (err.error != QJsonParseError::NoError) return {};
    QJsonArray rows;
    if (doc.isArray()) rows = doc.array();
    else if (doc.isObject()) {
        const auto obj = doc.object();
        // PHP lists can be arrays or integer-keyed objects. The specification
        // does not define an envelope. Reject unrecognized shapes, never
        // interpret an arbitrary object as an empty list.
        if (obj.contains(u"httpstatuscode"_s) && integer(obj.value(u"httpstatuscode"_s)) != 200) return {};
        if (obj.contains(u"error"_s)) return {};
        if (obj.size() == 1 && obj.contains(u"httpstatuscode"_s)) return {};
        const auto wrapper = obj.contains(u"flights"_s) ? u"flights"_s : obj.contains(u"data"_s) ? u"data"_s : QString();
        if (!wrapper.isEmpty()) {
            if (!obj.value(wrapper).isArray() || obj.size() != (obj.contains(u"httpstatuscode"_s) ? 2 : 1)) return {};
            rows = obj.value(wrapper).toArray();
            for (const auto& row : rows) if (!listRow(row)) return {};
            return rows;
        }
        for (auto it = obj.begin(); it != obj.end(); ++it) {
            if (it.key() == u"httpstatuscode"_s) continue;
            bool ok = false;
            const auto key = it.key().toLongLong(&ok);
            if (!ok || key < 0 || !listRow(it.value())) return {};
            rows.append(it.value());
        }
        // An empty object can be an empty keyed PHP list, but is ambiguous;
        // fail closed until the provider confirms the shape.
        if (rows.isEmpty()) return {};
    } else return {};
    for (const auto& row : rows)
        if (!listRow(row)) return {};
    return rows;
}
QDateTime departure(const QJsonObject& remote) {
    return dateClock(QDate::fromString(text(remote, u"dateofflight"_s), Qt::ISODate),
                     text(remote, u"departuretime"_s));
}
QDateTime arrival(const QJsonObject& remote) {
    const auto start = departure(remote);
    auto end = dateClock(start.date(), text(remote, u"arrivaltime"_s));
    if (start.isValid() && end.isValid() && end < start) end = end.addDays(1);
    return end;
}
bool possibleDuplicate(const Draft& local, const QJsonObject& remote) {
    if (normalizedCallsign(text(remote, u"callsign"_s)) != local.callsign) return false;
    // A partially logged or malformed flight for this aircraft is also a
    // potential duplicate. Do not rely on pilot name/UID: the start-list
    // operator may not have assigned the pilot yet.
    return intervalsClose(local.start, local.end, departure(remote), arrival(remote));
}
bool sameFlight(const Draft& local, const QJsonObject& remote, qint64 uid) {
    const auto start = departure(remote);
    const auto end = arrival(remote);
    return uid > 0 && integer(remote.value(u"uidpilot"_s)) == uid &&
        normalizedCallsign(text(remote, u"callsign"_s)) == local.callsign &&
        start.isValid() && end.isValid() &&
        utcDateTime(start) == utcDateTime(local.start) && utcDateTime(end) == utcDateTime(local.end) &&
        text(remote, u"departurelocation"_s).compare(local.departure, Qt::CaseInsensitive) == 0 &&
        text(remote, u"arrivallocation"_s).compare(local.arrival, Qt::CaseInsensitive) == 0 &&
        integer(remote.value(u"landingcount"_s)) == local.landings;
}
bool matchesSubmission(const Draft& local, const QJsonObject& remote, qint64 uid, int chargeMode) {
    if (!sameFlight(local, remote, uid) || integer(remote.value(u"chargemode"_s)) != chargeMode ||
        integer(remote.value(u"ftid"_s)) != 10 || integer(remote.value(u"starttype"_s)) != 1) return false;
    if (local.offBlock.isValid() && (parseClock(text(remote, u"offblock"_s)).toString(u"HH:mm"_s) != local.offBlock.toString(u"HH:mm"_s) ||
        parseClock(text(remote, u"onblock"_s)).toString(u"HH:mm"_s) != local.onBlock.toString(u"HH:mm"_s))) return false;
    const EngineTime engine{local.engineMinutes, local.meterStart, local.meterEnd};
    if (engine.resolvedStart() >= 0 && (readMinutes(remote.value(u"motorstart"_s)) != engine.resolvedStart() ||
        readMinutes(remote.value(u"motorend"_s)) != engine.resolvedEnd())) return false;
    return true;
}
bool localOverlap(const Draft& first, const Draft& second) {
    if (normalizedCallsign(first.callsign) != normalizedCallsign(second.callsign)) return false;
    if (first.start.isValid() && second.start.isValid() && (!first.end.isValid() || !second.end.isValid())
        && qAbs(first.start.secsTo(second.start)) > 86400) return false;
    return intervalsClose(first.start, first.end, second.start, second.end);
}
std::optional<QVariantMap> importEntry(const QJsonObject& row, qint64 uid, int cid) {
    const auto id = integer(row.value(u"flid"_s));
    if (id <= 0 || uid <= 0 || cid <= 0 || integer(row.value(u"uidpilot"_s)) != uid) return {};
    const auto start = departure(row);
    const auto end = arrival(row);
    if (!start.isValid() || !end.isValid() || end > QDateTime::currentDateTimeUtc()) return {};
    const auto declared = integer(row.value(u"flighttime"_s));
    if (declared >= 0 && qAbs(start.secsTo(end) / 60 - declared) > 1) return {};
    const auto landings = integer(row.value(u"landingcount"_s));
    if (landings < 1 || landings > 99) return {};
    const auto callsign = normalizedCallsign(text(row, u"callsign"_s));
    const auto from = text(row, u"departurelocation"_s);
    const auto to = text(row, u"arrivallocation"_s);
    if (callsign.isEmpty() || from.isEmpty() || to.isEmpty()) return {};
    QString launch;
    switch (integer(row.value(u"starttype"_s))) {
    case 1: launch = u"self"_s; break;
    case 3: launch = u"aerotow"_s; break;
    case 5: launch = u"winch"_s; break;
    default: break; // an uncommon launch method is not invented
    }
    auto off = dateClock(start.date(), text(row, u"offblock"_s));
    auto on = dateClock(end.date(), text(row, u"onblock"_s));
    if (off.isValid() && off > start) off = off.addDays(-1);
    if (on.isValid() && on < end) on = on.addDays(1);
    const auto mStart = readMinutes(row.value(u"motorstart"_s));
    const auto mEnd = readMinutes(row.value(u"motorend"_s));
    const EngineTime engine{-1, mStart, mEnd};
    if (!engine.valid()) return {};
    const auto uuid = QUuid::createUuidV5(QUuid(u"{dcd41a65-cd11-4ea6-8405-e70878b2cf45}"_s),
                        (QString::number(cid) + u":"_s + QString::number(uid) + u":"_s + QString::number(id)).toUtf8());
    const auto iso = [](const QDateTime& time) { return time.isValid() ? time.toUTC().toString(Qt::ISODateWithMs) : QString(); };
    return QVariantMap {
        {u"uuid"_s, uuid.toString(QUuid::WithoutBraces)}, {u"remoteId"_s, QString::number(id)},
        {u"callsign"_s, callsign}, {u"departure"_s, from}, {u"arrival"_s, to},
        {u"start"_s, iso(start)}, {u"end"_s, iso(end)}, {u"offBlock"_s, iso(off)}, {u"onBlock"_s, iso(on)},
        {u"landings"_s, static_cast<int>(landings)}, {u"launch"_s, launch}, {u"pilot"_s, text(row, u"pilotname"_s)},
        {u"comment"_s, text(row, u"comment"_s)}, {u"engineMinutes"_s, engine.duration()},
        {u"meterStart"_s, mStart}, {u"meterEnd"_s, mEnd},
        {u"label"_s, start.toString(u"yyyy-MM-dd HH:mm"_s) + u" UTC · "_s + callsign + u" · "_s + from + u" → "_s + to}
    };
}
} // namespace Flightlog::VF
