// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QDateTime>
#include <QJsonArray>
#include <QJsonObject>
#include <QMap>
#include <QString>
#include <QVariantMap>
#include <optional>

namespace Flightlog::VF {

using Form = QMap<QString, QString>;

struct Draft {
    QString uuid, callsign, departure, arrival, launch, pilot, comment;
    QDateTime start, end, offBlock, onBlock;
    int landings = 0;
    int engineMinutes = -1;
    int meterStart = -1;
    int meterEnd = -1;
};

// URI encoding for application/x-www-form-urlencoded. In particular a literal
// '+' in a password, callsign, or remark is never decoded as a space.
QByteArray encodeForm(const Form& fields);
std::optional<Draft> parseDraft(const QVariantMap& entry);
QString validateUpload(const Draft& draft, int chargeMode, bool omitMeters);
Form flightForm(const Draft& draft, qint64 uid, int chargeMode);
qint64 integer(const QJsonValue& value);
std::optional<QJsonArray> flightList(const QByteArray& response);
std::optional<QJsonObject> object(const QByteArray& response);
bool possibleDuplicate(const Draft& local, const QJsonObject& remote);
bool sameFlight(const Draft& local, const QJsonObject& remote, qint64 uid);
bool matchesSubmission(const Draft& local, const QJsonObject& remote, qint64 uid, int chargeMode);
bool localOverlap(const Draft& first, const Draft& second);
QDateTime departure(const QJsonObject& remote);
QDateTime arrival(const QJsonObject& remote);
std::optional<QVariantMap> importEntry(const QJsonObject& remote, qint64 uid, int cid);

} // namespace Flightlog::VF
