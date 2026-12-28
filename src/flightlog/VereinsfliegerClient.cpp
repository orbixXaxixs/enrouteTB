// SPDX-License-Identifier: GPL-3.0-or-later
#include "flightlog/VereinsfliegerClient.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#ifdef Q_OS_ANDROID
#include <QJniObject>
#endif
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QSet>
#include <QUrl>
#include <QUuid>

using namespace Qt::Literals::StringLiterals;
namespace Flightlog {
namespace {
constexpr qsizetype maxResponse = 16 * 1024 * 1024;
constexpr qsizetype maxAirfieldAliases = 200;
QString airfieldKey(const QString& value) {
    return value.trimmed().toCaseFolded();
}
bool validAirfieldName(const QString& value) {
    if (value.isEmpty() || value.size() > 120) return false;
    for (const auto ch : value) {
        if (!ch.isPrint()) return false;
    }
    return true;
}
QString resolveAirfield(const QString& source, const QVariantMap& aliases) {
    const auto trimmed = source.trimmed();
    const auto target = aliases.value(airfieldKey(trimmed)).toString().trimmed();
    return validAirfieldName(target) ? target : trimmed;
}
bool bodySuccess(const QJsonObject& obj) {
    return !obj.contains(u"httpstatuscode"_s) || VF::integer(obj.value(u"httpstatuscode"_s)) == 200;
}
// Only structural information; never expose keys/values from the club's
// records, session token, names, aircraft identifiers, or raw server body.
QString listShape(const QByteArray& body) {
    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(body, &error);
    if (error.error != QJsonParseError::NoError) return u"JSON ungültig/leer"_s;
    const auto shape = [](const QJsonValue& value) -> QString {
        if (value.isArray()) return u"Liste (%1)"_s.arg(value.toArray().size());
        if (value.isObject()) return u"Objekt (%1 Felder)"_s.arg(value.toObject().size());
        if (value.isNull()) return u"null"_s;
        return u"Skalar"_s;
    };
    if (doc.isArray()) return shape(QJsonValue(doc.array()));
    if (doc.isObject()) {
        const auto obj = doc.object();
        for (const auto& key : {u"flights"_s, u"data"_s}) {
            if (obj.contains(key)) return key + u": "_s + shape(obj.value(key));
        }
        return shape(QJsonValue(obj)) + (obj.contains(u"httpstatuscode"_s) ? u", API-Status vorhanden"_s : QString());
    }
    return u"kein JSON-Container"_s;
}
bool validToken(const QString& token) {
    // The token is also a URL path segment for the documented signout call.
    static const QRegularExpression allowed(u"^[A-Za-z0-9._~-]{1,512}$"_s);
    return allowed.match(token).hasMatch() && token != u"."_s && token != u".."_s;
}
QString apiError(const VereinsfliegerClient::Response& response) {
    if (response.status == 429) return u"Vereinsflieger-Anfragelimit erreicht; später erneut verbinden."_s;
    if (response.status == 401) return u"Anmeldung abgelaufen oder fehlende Berechtigung."_s;
    if (response.status == 403) return u"Anmeldung oder Berechtigung abgelehnt."_s;
    if (response.status == 400) return u"Vereinsflieger hat die Anfrage abgelehnt (400). Daten und Berechtigungen prüfen."_s;
    if (!response.complete) return u"Keine vollständige HTTPS-Antwort erhalten. Internetverbindung prüfen."_s;
    return u"Vereinsflieger-Anfrage nicht erfolgreich (HTTP %1)."_s.arg(response.status);
}
}
VereinsfliegerClient::VereinsfliegerClient(QObject* parent)
    : VereinsfliegerClient({}, {}, parent,
#ifdef ENROUTE_VF_UPLOAD_ENABLED
                           false
#else
                           true
#endif
                           ) {
#ifdef Q_OS_ANDROID
    constexpr auto activity = "de/akaflieg_freiburg/enroute/MobileAdaptor";
    setCredentialStore({
        [=] { return QJniObject::callStaticObjectMethod(activity, "vfLoadCredentials", "()Ljava/lang/String;").toString(); },
        [=](const QString& json) {
            return QJniObject::callStaticMethod<jboolean>(activity, "vfSaveCredentials", "(Ljava/lang/String;)Z",
                QJniObject::fromString(json).object<jstring>());
        },
        [=] { return QJniObject::callStaticMethod<jboolean>(activity, "vfDeleteCredentials", "()Z"); }
    });
#endif
}
VereinsfliegerClient::VereinsfliegerClient(Transport transport, QString journalFile, QObject* parent, bool readOnly)
    : QObject(parent), m_readOnly(readOnly), m_transport(std::move(transport)), m_journalFile(std::move(journalFile)) {
    m_idle.setSingleShot(true);
    m_idle.setInterval(15 * 60 * 1000);
    connect(&m_idle, &QTimer::timeout, this, [this] { if (connected() && !busy()) logout(); });
}
void VereinsfliegerClient::request(const QByteArray& method, const QString& path,
                                 const VF::Form& fields, Callback callback) {
    // Defense in depth: only authentication and documented read operations
    // are permitted when the build is read-only.
    if (m_readOnly && !((method == "GET" && path == u"auth/accesstoken"_s)
        || (method == "DELETE" && path.startsWith(u"auth/signout/"_s))
        || (method == "POST" && (path == u"auth/signin"_s || path == u"auth/getuser"_s
            || path == u"flight/list/myflights"_s || path == u"flight/list/date"_s
            || path == u"flight/list/daterange"_s
            || path.startsWith(u"flight/get/"_s))))) {
        callback({});
        return;
    }
    if (m_transport) { m_transport(method, path, fields, std::move(callback)); return; }
    // Paths are exclusively built by this class using the documented REST
    // endpoints and validated session tokens. Never redirect credentials.
    QNetworkRequest req(QUrl(u"https://www.vereinsflieger.de/interface/rest/"_s + path));
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    req.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    req.setAttribute(QNetworkRequest::CacheSaveControlAttribute, false);
    req.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    req.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    req.setTransferTimeout(15000);
    req.setHeader(QNetworkRequest::ContentTypeHeader, u"application/x-www-form-urlencoded"_s);
    req.setRawHeader("Accept", "application/json");
    QNetworkReply* reply = method == "GET" ? m_network.get(req)
        : method == "DELETE" ? m_network.deleteResource(req)
        : m_network.post(req, VF::encodeForm(fields));
    auto data = std::make_shared<QByteArray>();
    auto tooLarge = std::make_shared<bool>(false);
    auto timedOut = std::make_shared<bool>(false);
    connect(reply, &QIODevice::readyRead, this, [reply, data, tooLarge] {
        data->append(reply->readAll());
        if (data->size() > maxResponse) {
            *tooLarge = true;
            data->clear();
            reply->abort();
        }
    });
    QTimer::singleShot(30000, reply, [reply, timedOut] {
        if (reply->isRunning()) { *timedOut = true; reply->abort(); }
    });
    connect(reply, &QNetworkReply::finished, this, [reply, data, tooLarge, timedOut, callback = std::move(callback)] {
        data->append(reply->readAll());
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const int error = static_cast<int>(reply->error());
        // HTTP application-level errors are distinct from transport errors;
        // never treat a timeout, redirect, TLS or socket failure as a rejection.
        const bool complete = !*tooLarge && !*timedOut && data->size() <= maxResponse
            && (error == QNetworkReply::NoError || (status >= 400 && error >= 200 && error < 500));
        Response response{status, complete, complete ? *data : QByteArray()};
        reply->deleteLater();
        callback(std::move(response));
    });
}
namespace {
QJsonObject profileObject(const QString& raw) {
    return QJsonDocument::fromJson(raw.toUtf8()).object();
}
bool validProfile(const QJsonObject& p) {
    return p.value(u"cid"_s).toInt() > 0
        && !p.value(u"user"_s).toString().trimmed().isEmpty()
        && !p.value(u"password"_s).toString().isEmpty()
        && !p.value(u"appkey"_s).toString().trimmed().isEmpty();
}
}
void VereinsfliegerClient::restoreProfile() {
    if (busy() || !m_credentials.load) return;
    const auto raw = m_credentials.load();
    const auto p = profileObject(raw);
    m_savedClub = validProfile(p) ? p.value(u"cid"_s).toInt() : 0;
    m_savedUser = m_savedClub > 0 ? p.value(u"user"_s).toString() : QString();
    if (!raw.isEmpty() && !validProfile(p)) m_message = tr("Gespeicherte Zugangsdaten nicht lesbar. Bitte neu einrichten.");
    emit changed();
}
void VereinsfliegerClient::ensureConnected(const QString& otp) {
    if (busy() || connected() || !m_credentials.load) return;
    const auto p = profileObject(m_credentials.load());
    if (!validProfile(p)) { restoreProfile(); return; }
    login(p.value(u"user"_s).toString(), p.value(u"password"_s).toString(),
          p.value(u"appkey"_s).toString(), p.value(u"cid"_s).toInt(), otp);
}
void VereinsfliegerClient::configure(const QString& username, const QString& password, const QString& appKey,
                                    int cid, const QString& otp) {
    if (busy()) return;
    const auto old = m_credentials.load ? profileObject(m_credentials.load()) : QJsonObject();
    const auto user = username.trimmed();
    const bool sameClub = cid == old.value(u"cid"_s).toInt();
    const bool sameUser = sameClub && user == old.value(u"user"_s).toString();
    const auto pw = password.isEmpty() && sameUser ? old.value(u"password"_s).toString() : password;
    const auto key = appKey.trimmed().isEmpty() && sameClub ? old.value(u"appkey"_s).toString() : appKey.trimmed();
    const QJsonObject p{{u"cid"_s, cid}, {u"user"_s, user}, {u"password"_s, pw}, {u"appkey"_s, key}};
    if (!validProfile(p)) { finish(tr("Vereins-ID, Benutzername, Passwort und App-Key erforderlich.")); return; }
    m_pendingProfile = QString::fromUtf8(QJsonDocument(p).toJson(QJsonDocument::Compact));
    if (connected()) {
        const auto token = m_token;
        begin(tr("Verbindung wird geändert …")); clearAccount(); emit changed();
        signoutToken(token, [this, user, pw, key, cid, otp](Response) {
            m_busy = false; login(user, pw, key, cid, otp);
        });
    } else login(user, pw, key, cid, otp);
}
void VereinsfliegerClient::disconnectProfile() {
    if (busy()) return;
    if (m_credentials.erase && !m_credentials.erase()) {
        finish(tr("Zugangsdaten konnten nicht sicher entfernt werden.")); return;
    }
    m_savedClub = 0; m_savedUser.clear(); m_needsTwoFactor = false;
    if (connected()) logout();
    else finish(tr("Verbindung getrennt. Zugangsdaten entfernt."));
}
void VereinsfliegerClient::begin(const QString& message) {
    m_idle.stop(); clearMatch();
    m_busy = true; m_message = message; emit changed();
}
void VereinsfliegerClient::finish(const QString& message) {
    m_busy = false; m_message = message; m_lock.reset();
    bool saved = false;
    if (!m_pendingProfile.isEmpty()) {
        if (connected()) {
            const auto p = profileObject(m_pendingProfile);
            if (!m_credentials.save || m_credentials.save(m_pendingProfile)) {
                m_savedClub = p.value(u"cid"_s).toInt(); m_savedUser = p.value(u"user"_s).toString();
                saved = true;
                m_message = m_credentials.save ? tr("Verbindung eingerichtet.") : tr("Verbunden (nur für diese Sitzung).");
            } else {
                clearAccount();
                m_message = tr("Sichere Speicherung fehlgeschlagen. Zugangsdaten nicht übernommen.");
            }
        }
        m_pendingProfile.clear();
    }
    if (connected()) m_idle.start();
    emit changed();
    if (saved) emit profileSaved();
}
void VereinsfliegerClient::clearAccount() {
    m_idle.stop();
    m_token.clear(); m_uid = -1; m_cid = 0; m_accountName.clear(); clearMatch();
    if (!m_credentials.load) { m_savedClub = 0; m_savedUser.clear(); }
    m_ownFlights.clear(); emit ownFlightsChanged();
}
void VereinsfliegerClient::signoutToken(const QString& token, Callback callback) {
    if (!validToken(token)) { callback({}); return; }
    request("DELETE", u"auth/signout/"_s + token, {}, std::move(callback));
}
QString VereinsfliegerClient::errorMessage(const Response& response) const {
    // Never echo arbitrary response bodies: they may contain a token, member
    // data, or sensitive raw parameters. No credentials in application logs.
    return apiError(response);
}
void VereinsfliegerClient::login(const QString& username, const QString& password, const QString& appKey,
                                int cid, const QString& otp) {
    if (busy() || connected()) return;
    if (username.trimmed().isEmpty() || password.isEmpty() || appKey.trimmed().isEmpty() || cid < 1) {
        finish(tr("Benutzer, Passwort, Vereins-AppKey und Vereins-ID erforderlich."));
        return;
    }
    clearAccount(); m_needsTwoFactor = false;
    // The provider requires MD5(password) over TLS (§2.2); this hash is still
    // a credential. It is not stored, not logged and never sent outside TLS.
    VF::Form form {{u"username"_s, username.trimmed()},
                   {u"password"_s, QString::fromLatin1(QCryptographicHash::hash(password.toUtf8(), QCryptographicHash::Md5).toHex())},
                   {u"appkey"_s, appKey.trimmed()}, {u"cid"_s, QString::number(cid)}};
    if (!otp.trimmed().isEmpty()) form.insert(u"auth_secret"_s, otp.trimmed());
    begin(tr("Vereinsflieger-Anmeldung …"));
    request("GET", u"auth/accesstoken"_s, {}, [this, cid, form = std::move(form)](Response response) mutable {
        const auto obj = VF::object(response.body);
        const auto token = obj ? obj->value(u"accesstoken"_s).toString() : QString();
        if (!response.ok() || !obj || !bodySuccess(*obj) || !validToken(token)) {
            finish(response.ok() ? tr("Ungültige Sitzungsschlüssel-Antwort.") : errorMessage(response)); return;
        }
        m_token = token; form.insert(u"accesstoken"_s, token);
        request("POST", u"auth/signin"_s, form, [this, cid](Response signin) {
            if (!signin.ok()) {
                const auto detail = VF::object(signin.body);
                m_needsTwoFactor = detail && VF::integer(detail->value(u"need_2fa"_s)) == 1;
                const auto msg = m_needsTwoFactor ? tr("Zwei-Faktor-Code erforderlich. Bitte erneut anmelden.") : errorMessage(signin);
                const auto token = m_token; clearAccount();
                signoutToken(token, [this, msg](Response) { finish(msg); });
                return;
            }
            request("POST", u"auth/getuser"_s, {{u"accesstoken"_s, m_token}}, [this, cid](Response user) {
                const auto obj = VF::object(user.body);
                const auto uid = obj ? VF::integer(obj->value(u"uid"_s)) : -1;
                const auto name = obj ? (obj->value(u"firstname"_s).toString() + u" "_s +
                                          obj->value(u"lastname"_s).toString()).simplified() : QString();
                if (!user.ok() || !obj || !bodySuccess(*obj) || uid <= 0 || name.isEmpty()) {
                    const auto msg = user.ok() ? tr("Benutzeridentität nicht eindeutig.") : errorMessage(user);
                    const auto token = m_token; clearAccount();
                    signoutToken(token, [this, msg](Response) { finish(msg); });
                    return;
                }
                m_uid = uid; m_cid = cid; m_accountName = name; m_needsTwoFactor = false;
                finish(tr("Verbunden."));
            });
        });
        form.clear();
    });
}
void VereinsfliegerClient::logout() {
    if (busy() || !connected()) return;
    const auto token = m_token;
    begin(tr("Abmelden …")); clearAccount(); emit changed();
    signoutToken(token, [this](Response response) {
        finish(response.ok() ? tr("Abgemeldet.") : tr("Lokale Sitzung beendet; Server-Abmeldung nicht bestätigt."));
    });
}
QString VereinsfliegerClient::airfieldAliasKey() const {
    // Mappings belong to a club, not to an individual account or an app key.
    return u"Vereinsflieger/airfieldAliases/"_s + QString::number(m_cid);
}
QVariantMap VereinsfliegerClient::airfieldAliases() const {
    // The local club confirmed that the remote system needs this exact name.
    // Unknown names, ICAO codes and coordinates keep their original spelling.
    QVariantMap aliases {{u"meiersberg"_s, u"Meiersberg"_s}};
    if (!connected()) return aliases;
    auto settings = journal();
    settings->sync();
    if (settings->status() != QSettings::NoError) return aliases;
    const auto custom = settings->value(airfieldAliasKey()).toMap();
    for (auto it = custom.cbegin(); it != custom.cend(); ++it) {
        const auto key = airfieldKey(it.key());
        const auto target = it.value().toString().trimmed();
        if (validAirfieldName(key) && validAirfieldName(target)) aliases.insert(key, target);
    }
    return aliases;
}
QString VereinsfliegerClient::mappedAirfield(const QString& source) const {
    return resolveAirfield(source, airfieldAliases());
}
QVariantMap VereinsfliegerClient::mappedEntry(const QVariantMap& entry) const {
    // Resolve once using the same settings snapshot for both endpoints.
    const auto aliases = airfieldAliases();
    auto mapped = entry;
    for (const auto& field : {u"departure"_s, u"arrival"_s})
        mapped.insert(field, resolveAirfield(entry.value(field).toString(), aliases));
    return mapped;
}
QString VereinsfliegerClient::saveAirfieldAlias(const QString& source, const QString& target) {
    if (!connected() || busy()) return tr("Bitte anmelden und laufende Anfragen abwarten.");
    const auto key = airfieldKey(source);
    const auto exact = target.trimmed();
    if (!validAirfieldName(key) || !validAirfieldName(exact))
        return tr("Bitte beide Flugplatznamen eingeben (max. 120 Zeichen, keine Steuerzeichen).");
    if (!acquireLock()) return tr("Lokale Einstellungen sind gerade gesperrt.");
    auto settings = journal();
    settings->sync();
    const auto settingsKey = airfieldAliasKey();
    auto custom = settings->value(settingsKey).toMap();
    QString error;
    if (settings->status() != QSettings::NoError) error = tr("Lokale Einstellungen nicht lesbar.");
    else if (!custom.contains(key) && custom.size() >= maxAirfieldAliases)
        error = tr("Maximal 200 eigene Zuordnungen pro Verein.");
    else {
        custom.insert(key, exact);
        settings->setAtomicSyncRequired(true);
        settings->setValue(settingsKey, custom);
        settings->sync();
        if (settings->status() != QSettings::NoError || settings->value(settingsKey).toMap() != custom)
            error = tr("Zuordnung konnte nicht dauerhaft gespeichert werden.");
    }
    m_lock.reset();
    clearMatch();
    emit changed();
    return error;
}
QString VereinsfliegerClient::removeAirfieldAlias(const QString& source) {
    if (!connected() || busy()) return tr("Bitte anmelden und laufende Anfragen abwarten.");
    const auto key = airfieldKey(source);
    if (!validAirfieldName(key)) return tr("Bitte Flugplatznamen eingeben.");
    if (!acquireLock()) return tr("Lokale Einstellungen sind gerade gesperrt.");
    auto settings = journal();
    settings->sync();
    const auto settingsKey = airfieldAliasKey();
    auto custom = settings->value(settingsKey).toMap();
    QString error;
    if (settings->status() != QSettings::NoError) error = tr("Lokale Einstellungen nicht lesbar.");
    else {
        custom.remove(key);
        settings->setAtomicSyncRequired(true);
        if (custom.isEmpty()) settings->remove(settingsKey);
        else settings->setValue(settingsKey, custom);
        settings->sync();
        if (settings->status() != QSettings::NoError || settings->value(settingsKey).toMap() != custom)
            error = tr("Zuordnung konnte nicht dauerhaft entfernt werden.");
    }
    m_lock.reset();
    clearMatch();
    emit changed();
    return error;
}
QString VereinsfliegerClient::journalKey(const QString& uuid) const {
    const auto id = QUuid::fromString(uuid);
    return id.isNull() ? QString() : u"Vereinsflieger/transfers/"_s + id.toString(QUuid::WithoutBraces);
}
std::unique_ptr<QSettings> VereinsfliegerClient::journal() const {
    if (!m_journalFile.isEmpty()) return std::make_unique<QSettings>(m_journalFile, QSettings::IniFormat);
    return std::make_unique<QSettings>();
}
QString VereinsfliegerClient::journalLockPath() const {
    if (!m_journalFile.isEmpty()) return m_journalFile + u".lock-vf"_s;
    const auto path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    if (path.isEmpty() || !QDir().mkpath(path)) return {};
    return QDir(path).filePath(u"vereinsflieger-transfer.lock"_s);
}
bool VereinsfliegerClient::acquireLock() {
    const auto path = journalLockPath();
    if (path.isEmpty()) return false;
    m_lock = std::make_unique<QLockFile>(path);
    m_lock->setStaleLockTime(0);
    if (!m_lock->tryLock(0)) { m_lock.reset(); return false; }
    return true;
}
void VereinsfliegerClient::clearMatch() { m_matchId = -1; m_matchUuid.clear(); m_matchFingerprint.clear(); }
bool VereinsfliegerClient::correctJournalScope(const QString& uuid) const {
    const auto key = journalKey(uuid);
    if (key.isEmpty()) return false;
    auto settings = journal(); settings->sync();
    return settings->status() == QSettings::NoError && (!settings->contains(key) ||
           settings->value(key).toMap().value(u"scope"_s).toString() == scope());
}
QString VereinsfliegerClient::scope() const {
    // No password, appkey, token, or flight content in persistent journal.
    return QString::number(m_cid) + u":"_s + QString::number(m_uid);
}
QString VereinsfliegerClient::transferStatus(const QString& uuid) const {
    const auto key = journalKey(uuid);
    if (key.isEmpty()) return u"invalid"_s;
    auto settings = journal(); settings->sync();
    if (settings->status() != QSettings::NoError) return u"unavailable"_s;
    if (!settings->contains(key)) return {};
    const auto status = settings->value(key).toMap();
    if (status.value(u"state"_s).toString() == u"confirmed"_s)
        return u"confirmed"_s;
    return u"pending"_s;
}
bool VereinsfliegerClient::record(const QString& uuid, const QString& state, qint64 remoteId) {
    const auto key = journalKey(uuid);
    if (key.isEmpty()) return false;
    const QVariantMap value {{u"state"_s, state}, {u"scope"_s, scope()},
                            {u"remoteId"_s, remoteId}};
    auto settings = journal(); settings->setAtomicSyncRequired(true);
    settings->setValue(key, value); settings->sync();
    return settings->status() == QSettings::NoError && settings->value(key).toMap() == value;
}
bool VereinsfliegerClient::removeRecord(const QString& uuid) {
    const auto key = journalKey(uuid);
    if (key.isEmpty()) return false;
    auto settings = journal(); settings->remove(key); settings->sync();
    return settings->status() == QSettings::NoError && !settings->contains(key);
}
void VereinsfliegerClient::readDates(const VF::Draft& draft, const QList<QDate>& dates, int index,
                                   const QJsonArray& rows,
                                   std::function<void(std::optional<QJsonArray>, QString)> callback) {
    if (index >= dates.size()) { callback(rows, {}); return; }
    request("POST", u"flight/list/date"_s, {{u"accesstoken"_s, m_token},
             {u"dateparam"_s, dates.at(index).toString(Qt::ISODate)}},
           [this, draft, dates, index, rows, callback = std::move(callback)](Response response) mutable {
        if (!response.ok()) {
            if (response.status == 401) clearAccount();
            callback({}, errorMessage(response)); return;
        }
        const auto parsed = VF::flightList(response.body);
        if (parsed) {
            auto all = rows; for (const auto& entry : *parsed) all.append(entry);
            readDates(draft, dates, index + 1, all, std::move(callback));
            return;
        }
        // Section 3.12 provides another complete club-wide read. Surround
        // the date, so even exclusive range bounds cannot omit the day.
        // Never substitute a personal or count-limited list for this check.
        const auto shape = listShape(response.body);
        const auto date = dates.at(index);
        m_message = tr("Tagesliste nicht lesbar – prüfe alternativ den Flugzeitraum …"); emit changed();
        request("POST", u"flight/list/daterange"_s, {{u"accesstoken"_s, m_token},
                 {u"datefrom"_s, date.addDays(-1).toString(Qt::ISODate)},
                 {u"dateto"_s, date.addDays(1).toString(Qt::ISODate)}},
               [this, draft, dates, index, rows, shape, callback = std::move(callback)](Response alternative) mutable {
            if (!alternative.ok()) {
                if (alternative.status == 401) clearAccount();
                callback({}, tr("Doppeleintragsprüfung fehlgeschlagen: Tagesliste (%1), Zeitraumabfrage: %2 Keine Übertragung.")
                    .arg(shape, errorMessage(alternative)));
                return;
            }
            const auto verified = VF::flightList(alternative.body);
            if (!verified) {
                callback({}, tr("Unbekanntes Antwortformat – keine Übertragung. Tagesliste: %1; Zeitraum: %2.")
                    .arg(shape, listShape(alternative.body)));
                return;
            }
            auto all = rows; for (const auto& entry : *verified) all.append(entry);
            readDates(draft, dates, index + 1, all, std::move(callback));
        });
    });
}
void VereinsfliegerClient::preflightFlight(const QVariantMap& entry, int chargeMode, bool omitMeters) {
    checkFlight(entry, chargeMode, omitMeters, true, false);
}
void VereinsfliegerClient::submitFlight(const QVariantMap& entry, int chargeMode, bool omitMeters, bool confirmed) {
    checkFlight(entry, chargeMode, omitMeters, confirmed, true);
}
void VereinsfliegerClient::checkFlight(const QVariantMap& entry, int chargeMode, bool omitMeters, bool confirmed, bool send) {
    if (busy()) return;
    if (send && m_readOnly) { finish(tr("Testversion: Flugübertragung ist gesperrt.")); return; }
    if (!connected() || !confirmed) { finish(tr("Bitte anmelden und Pilot, Verein und Abrechnung bestätigen.")); return; }
    const auto draft = VF::parseDraft(mappedEntry(entry));
    if (!draft) { finish(tr("Ungültiger lokaler Flugentwurf.")); return; }
    const auto validation = VF::validateUpload(*draft, chargeMode, omitMeters);
    if (!validation.isEmpty()) { finish(validation); return; }
    if (!acquireLock()) { finish(tr("Eine Übertragung läuft bereits oder das lokale Übertragungsjournal ist nicht verfügbar.")); return; }
    if (!transferStatus(draft->uuid).isEmpty()) {
        finish(tr("Flug wurde bereits übertragen oder der Status ist unklar. Nicht erneut senden; vorhandenen Flug prüfen.")); return;
    }
    begin(tr("Prüfe die Vereinsflieger-Tagesliste auf mögliche Doppeleinträge …"));
    QList<QDate> dates{draft->start.date()};
    if (draft->end.date() != draft->start.date()) dates.append(draft->end.date());
    readDates(*draft, dates, 0, {}, [this, draft = *draft, chargeMode, send](std::optional<QJsonArray> rows, QString error) {
        if (!rows) { finish(error); return; }
        for (const auto& row : *rows) {
            if (VF::possibleDuplicate(draft, row.toObject())) {
                finish(tr("Möglicher Doppeleintrag für dieses Luftfahrzeug (Flugnummer %1). Kein Flug übertragen.")
                    .arg(VF::integer(row.toObject().value(u"flid"_s)))); return;
            }
        }
        if (!send) {
            finish(tr("Vorprüfung bestanden: keine möglichen Doppeleinträge gefunden. Kein Flug übertragen. Vor dem Senden wird erneut geprüft."));
            return;
        }
        sendAfterCheck(draft, chargeMode);
    });
}
void VereinsfliegerClient::sendAfterCheck(const VF::Draft& draft, int chargeMode) {
    // Persist BEFORE any side effect. A crash or uncertain reply cannot cause
    // an automatic or accidental second POST, even after app restart.
    if (!record(draft.uuid, u"pending"_s)) {
        finish(tr("Übertragungsjournal nicht sicher gespeichert; kein Flug übertragen.")); return;
    }
    auto fields = VF::flightForm(draft, m_uid, chargeMode);
    fields.insert(u"accesstoken"_s, m_token);
    m_message = tr("Übertrage bestätigten Flug …"); emit changed();
    request("POST", u"flight/add"_s, fields, [this, draft, chargeMode](Response response) {
        const auto uuid = draft.uuid;
        const auto obj = VF::object(response.body);
        const auto remoteId = obj ? VF::integer(obj->value(u"flid"_s)) : -1;
        if (response.complete && (response.status == 400 || response.status == 401)) {
            // The specification defines these as explicit rejections, not a
            // successful creation. A subsequent attempt still needs a fresh
            // duplicate check and explicit user confirmation.
            const bool removed = removeRecord(uuid);
            if (response.status == 401) clearAccount();
            finish(removed ? errorMessage(response) : tr("Ablehnung erhalten, Journal aber nicht freigegeben. Flug manuell prüfen."));
            return;
        }
        if (response.ok() && remoteId > 0 && obj && bodySuccess(*obj)) {
            // A creation reply (even one echoing all fields) is not proof of
            // persistence. Always independently read the assigned flight ID.
            // Never POST add again.
            (void)record(uuid, u"pending"_s, remoteId);
            m_message = tr("Prüfe bestätigte Flugnummer im Flugbuch …"); emit changed();
            request("POST", u"flight/get/"_s + QString::number(remoteId), {{u"accesstoken"_s, m_token}},
                [this, draft, chargeMode, remoteId](Response readback) {
                    const auto saved = VF::object(readback.body);
                    if (readback.ok() && saved && bodySuccess(*saved) && VF::integer(saved->value(u"flid"_s)) == remoteId &&
                        VF::matchesSubmission(draft, *saved, m_uid, chargeMode) && record(draft.uuid, u"confirmed"_s, remoteId)) {
                        finish(tr("Flug übertragen und zurückgelesen. Vereinsflieger-Flugnummer: %1.").arg(remoteId));
                    } else {
                        if (readback.status == 401) clearAccount();
                        const auto detail = !readback.ok() ? errorMessage(readback)
                            : tr("Rückdaten stimmen nicht eindeutig überein oder das Journal konnte nicht bestätigt werden.");
                        finish(tr("Server meldet Flugnummer %1, Speicherung nicht verifiziert: %2 Im Flugbuch prüfen, nicht erneut senden.").arg(remoteId).arg(detail));
                    }
                });
            return;
        }
        // No documented idempotency key. Never retry a write with unknown
        // result, including 200 with an unexpected or missing flight ID.
        const auto detail = !response.ok() ? errorMessage(response)
            : obj && !bodySuccess(*obj) ? tr("Vereinsflieger meldet einen API-Fehler.")
            : tr("Serverantwort enthält keine gültige Flugnummer.");
        finish(tr("Übertragung nicht eindeutig bestätigt: %1 Status bleibt gesperrt. Bitte im Vereinsflieger prüfen; kein automatischer Neuversuch.").arg(detail));
    });
}
void VereinsfliegerClient::checkExisting(const QVariantMap& entry) {
    if (busy() || !connected()) return;
    const auto mapped = mappedEntry(entry);
    const auto draft = VF::parseDraft(mapped);
    if (!draft || draft->callsign.isEmpty() || !draft->start.isValid() || !draft->end.isValid()
        || draft->end < draft->start) { finish(tr("Flugdaten für Abgleich fehlen.")); return; }
    if (!correctJournalScope(draft->uuid)) { finish(tr("Der Übertragungsstatus gehört zu einem anderen Verein/Piloten oder ist nicht lesbar.")); return; }
    begin(tr("Prüfe vorhandene Flüge (nur lesend) …"));
    QList<QDate> dates{draft->start.date()};
    if (draft->end.date() != draft->start.date()) dates.append(draft->end.date());
    const auto fingerprint = QCryptographicHash::hash(QJsonDocument::fromVariant(mapped).toJson(QJsonDocument::Compact), QCryptographicHash::Sha256);
    readDates(*draft, dates, 0, {}, [this, draft = *draft, fingerprint](std::optional<QJsonArray> rows, QString error) {
        if (!rows) { finish(error); return; }
        QStringList ids;
        QSet<qint64> exact;
        for (const auto& row : *rows) {
            const auto flight = row.toObject();
            const auto id = VF::integer(flight.value(u"flid"_s));
            if (VF::possibleDuplicate(draft, flight)) ids << QString::number(id);
            if (VF::sameFlight(draft, flight, m_uid)) exact.insert(id);
        }
        ids.removeDuplicates();
        if (exact.size() == 1 && transferStatus(draft.uuid) != u"confirmed"_s) {
            m_matchId = *exact.constBegin(); m_matchUuid = draft.uuid; m_matchFingerprint = fingerprint;
        }
        finish(ids.isEmpty()
            ? tr("Kein möglicher Treffer in der Tagesliste. Eine unklare frühere Übertragung bleibt gesperrt; im Vereinsflieger prüfen.")
            : tr("Mögliche vorhandene Flugnummer(n): %1. Im Vereinsflieger prüfen; keine Änderung vorgenommen.").arg(ids.join(u", "_s)));
    });
}
void VereinsfliegerClient::linkExisting(const QVariantMap& entry, bool confirmed) {
    const auto uuid = entry.value(u"uuid"_s).toString();
    if (!confirmed || busy() || !connected() || m_matchId <= 0 || uuid != m_matchUuid) return;
    const auto fingerprint = QCryptographicHash::hash(QJsonDocument::fromVariant(mappedEntry(entry)).toJson(QJsonDocument::Compact), QCryptographicHash::Sha256);
    if (fingerprint != m_matchFingerprint) { clearMatch(); finish(tr("Flugdaten wurden geändert. Bitte erneut abgleichen.")); return; }
    if (!acquireLock() || !correctJournalScope(uuid)) {
        finish(tr("Zuordnung nicht gespeichert: Übertragungsjournal nicht verfügbar oder anderer Verein.")); return;
    }
    const auto remoteId = m_matchId; clearMatch();
    if (record(uuid, u"confirmed"_s, remoteId)) finish(tr("Vorhandener Flug %1 lokal zugeordnet. Keine Serveränderung.").arg(remoteId));
    else finish(tr("Zuordnung nicht dauerhaft gespeichert."));
}
void VereinsfliegerClient::fetchOwnFlights(int count) {
    if (busy() || !connected()) return;
    if (count < 1 || count > 1000) { finish(tr("Anzahl der Flüge muss zwischen 1 und 1000 liegen.")); return; }
    m_ownFlights.clear(); emit ownFlightsChanged();
    begin(tr("Lese eigene Vereinsflieger-Flüge …"));
    request("POST", u"flight/list/myflights"_s, {{u"accesstoken"_s, m_token},
        {u"count"_s, QString::number(count)}}, [this](Response response) {
        if (!response.ok()) {
            if (response.status == 401) clearAccount();
            finish(errorMessage(response)); return;
        }
        const auto rows = VF::flightList(response.body);
        if (!rows) { finish(tr("Unbekanntes Antwortformat der Flugliste.")); return; }
        int skipped = 0;
        for (const auto& row : *rows) {
            const auto imported = VF::importEntry(row.toObject(), m_uid, m_cid);
            if (imported) m_ownFlights.append(*imported);
            else ++skipped;
        }
        emit ownFlightsChanged();
        finish(tr("%1 eigene, importierbare Flüge gefunden (%2 nicht übernommen: z. B. FI-Flug, unvollständiger Datensatz).")
            .arg(m_ownFlights.size()).arg(skipped));
    });
}
bool VereinsfliegerClient::noteImported(int index) {
    if (!connected() || busy() || index < 0 || index >= m_ownFlights.size() || !acquireLock()) return false;
    const auto entry = m_ownFlights.at(index).toMap();
    const auto uuid = entry.value(u"uuid"_s).toString();
    const auto id = entry.value(u"remoteId"_s).toString().toLongLong();
    const bool success = id > 0 && (transferStatus(uuid) == u"confirmed"_s || record(uuid, u"confirmed"_s, id));
    m_lock.reset(); emit changed(); return success;
}
} // namespace Flightlog
