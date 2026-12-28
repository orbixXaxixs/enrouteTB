// SPDX-License-Identifier: GPL-3.0-or-later
#include <QTest>
#include <QJsonDocument>
#include <QQueue>
#include <QTemporaryDir>
#include "flightlog/VereinsfliegerClient.h"

using namespace Qt::Literals::StringLiterals;
using Flightlog::VereinsfliegerClient;
namespace VF = Flightlog::VF;

namespace {
QVariantMap sample() {
    return {{u"uuid"_s, u"8dc1a50e-7dc5-4c64-a186-cfdb7dd97ec2"_s},
            {u"callsign"_s, u"D-TEST"_s}, {u"pilot"_s, u"Test Pilot"_s},
            {u"departure"_s, u"EDTF"_s}, {u"arrival"_s, u"EDTL"_s},
            {u"start"_s, u"2025-11-20T10:00:12.000Z"_s}, {u"end"_s, u"2025-11-20T10:40:50.000Z"_s},
            {u"offBlock"_s, u"2025-11-20T09:55:00.000Z"_s}, {u"onBlock"_s, u"2025-11-20T10:45:00.000Z"_s},
            {u"launch"_s, u"self"_s}, {u"landings"_s, 2}, {u"comment"_s, u"Test + Prüfung"_s},
            {u"engineMinutes"_s, 45}, {u"meterStart"_s, 74055}, {u"meterEnd"_s, -1}};
}
QJsonObject remote() {
    return {{u"flid"_s, 8123}, {u"callsign"_s, u"D-TEST"_s}, {u"uidpilot"_s, 12},
            {u"pilotname"_s, u"Test Pilot"_s}, {u"dateofflight"_s, u"2025-11-20"_s},
            {u"departuretime"_s, u"10:00"_s}, {u"arrivaltime"_s, u"10:40"_s},
            {u"departurelocation"_s, u"EDTF"_s}, {u"arrivallocation"_s, u"EDTL"_s},
            {u"offblock"_s, u"09:55"_s}, {u"onblock"_s, u"10:45"_s}, {u"flighttime"_s, 40},
            {u"starttype"_s, 1}, {u"ftid"_s, 10}, {u"chargemode"_s, 2},
            {u"landingcount"_s, 2}, {u"motorstart"_s, 1234.25}, {u"motorend"_s, 1235.0}};
}
QByteArray json(const QJsonObject& row) { return QJsonDocument(row).toJson(QJsonDocument::Compact); }
QByteArray list(const QJsonObject& row) { return QJsonDocument(QJsonArray{row}).toJson(QJsonDocument::Compact); }
struct Request { QByteArray method; QString path; VF::Form fields; };
struct Fake {
    QList<Request> requests;
    QQueue<VereinsfliegerClient::Response> responses;
    VereinsfliegerClient::Transport transport() {
        return [this](const QByteArray& m, const QString& p, const VF::Form& f, VereinsfliegerClient::Callback cb) {
            requests.append({m,p,f});
            if (responses.isEmpty()) qFatal("Unexpected mocked request");
            cb(responses.dequeue());
        };
    }
    void loginResponses() {
        responses.enqueue({200, true, R"({"httpstatuscode":200,"accesstoken":"fake-session"})"});
        responses.enqueue({200, true, {}});
        responses.enqueue({200, true, R"({"uid":12,"firstname":"Test","lastname":"Pilot"})"});
    }
    void login(VereinsfliegerClient& client) {
        loginResponses();
        client.login(u"fake-user"_s, u"abc"_s, u"app+key"_s, 23, {});
    }
};
}
class tst_Vereinsflieger : public QObject {
    Q_OBJECT
private slots:
    void formEncoding();
    void uploadContract();
    void noInventedMeter();
    void responseValidation();
    void loginAndUpload();
    void duplicatesAndConsent();
    void ambiguousWriteAndReconcile();
    void unknownListBlocks();
    void alternativeDayList();
    void alternativeDayListDuplicate();
    void twoFactor();
    void ownReadImport();
    void readOnlyTrial();
    void dryRunDoesNotWrite();
    void meiersbergExactSpelling();
    void clubAirfieldAliases();
    void verifiedRejectionCanRetry();
    void minimalSuccessReadback();
    void fullResponseRequiresReadback();
    void unsuccessfulApiResponseBlocksRetry();
    void savedProfileLifecycle();
    void failedProfileSave();
    void profileEditAndTwoFactor();
};
void tst_Vereinsflieger::savedProfileLifecycle() {
    QTemporaryDir dir; QVERIFY(dir.isValid());
    QString saved; int writes = 0;
    VereinsfliegerClient::CredentialStore store{
        [&] { return saved; },
        [&](const QString& profile) { saved = profile; ++writes; return true; },
        [&] { saved.clear(); return true; }
    };
    const auto journal = dir.filePath(u"journal.ini"_s);
    {
        Fake fake; VereinsfliegerClient client(fake.transport(), journal);
        client.setCredentialStore(store);
        fake.loginResponses();
        client.configure(u"fake-user"_s, u"abc"_s, u"app+key"_s, 23, {});
        QVERIFY(client.configured()); QVERIFY(client.connected());
        QCOMPARE(writes, 1);
        fake.responses.enqueue({200,true,"[]"});
        fake.responses.enqueue({200,true,json(remote())});
        fake.responses.enqueue({200,true,json(remote())});
        client.submitFlight(sample(),2,false,true);
        QCOMPARE(client.transferStatus(sample().value(u"uuid"_s).toString()), u"confirmed"_s);
    }
    {
        Fake fake; VereinsfliegerClient client(fake.transport(), journal);
        client.setCredentialStore(store);
        client.restoreProfile(); QVERIFY(client.configured()); QCOMPARE(client.savedClub(),23);
        QVERIFY(!client.connected()); QCOMPARE(fake.requests.size(),0);
        fake.responses.enqueue({0,false,{}});
        client.ensureConnected({}); QVERIFY(!client.connected()); QVERIFY(client.configured());
        fake.loginResponses(); client.ensureConnected({}); QVERIFY(client.connected());
        QCOMPARE(writes,1);
        QCOMPARE(fake.requests.last().path,u"auth/getuser"_s);
        const auto n = fake.requests.size();
        client.submitFlight(sample(),2,false,true);
        QCOMPARE(fake.requests.size(),n);
        fake.responses.enqueue({200,true,{}});
        client.disconnectProfile();
        QVERIFY(!client.configured()); QVERIFY(saved.isEmpty());
        QCOMPARE(client.transferStatus(sample().value(u"uuid"_s).toString()),u"confirmed"_s);
    }
}
void tst_Vereinsflieger::failedProfileSave() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    client.setCredentialStore({[] {return QString();}, [](const QString&) {return false;}, [] {return true;}});
    fake.loginResponses();
    client.configure(u"fake-user"_s,u"abc"_s,u"app+key"_s,23,{});
    QVERIFY(!client.configured()); QVERIFY(!client.connected());
    QCOMPARE(fake.requests.size(),3);
}
void tst_Vereinsflieger::profileEditAndTwoFactor() {
    QTemporaryDir dir; Fake fake; QString stored;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    client.setCredentialStore({[&] {return stored;}, [&](const QString& data) {stored=data; return true;}, [&] {stored.clear(); return true;}});
    fake.loginResponses();
    client.configure(u"fake-user"_s,u"abc"_s,u"app+key"_s,23,u"654321"_s);
    QVERIFY(client.configured()); QVERIFY(!stored.contains(u"654321"_s));
    const auto original = stored;
    fake.responses.enqueue({200,true,{}}); // signout before editing
    fake.responses.enqueue({0,false,{}}); // offline login; do not overwrite verified profile
    client.configure(u"fake-user"_s,u"new-password"_s,{},23,{});
    QCOMPARE(stored,original); QVERIFY(client.configured()); QVERIFY(!client.connected());
    fake.loginResponses();
    client.configure(u"fake-user"_s,{}, {},23,{});
    QVERIFY(client.connected());
    QCOMPARE(stored,original);
}
void tst_Vereinsflieger::formEncoding() {
    QCOMPARE(VF::encodeForm({{u"test"_s, u"a+b & c"_s}}), QByteArray("test=a%2Bb%20%26%20c"));
}
void tst_Vereinsflieger::uploadContract() {
    const auto d = VF::parseDraft(sample());
    QVERIFY(d.has_value());
    QVERIFY(VF::validateUpload(*d, 2, false).isEmpty());
    const auto form = VF::flightForm(*d, 12, 2);
    QCOMPARE(form.value(u"uidpilot"_s), u"12"_s);
    QCOMPARE(form.value(u"departuretime"_s), u"2025-11-20 10:00"_s);
    QCOMPARE(form.value(u"arrivaltime"_s), u"2025-11-20 10:40"_s);
    QCOMPARE(form.value(u"offblock"_s), u"09:55"_s);
    QCOMPARE(form.value(u"landingcount"_s), u"2"_s);
    QCOMPARE(form.value(u"motorstart"_s), u"1234.25000"_s);
    QCOMPARE(form.value(u"motorend"_s), u"1235.00000"_s);
    QCOMPARE(form.value(u"starttype"_s), u"E"_s);
    QCOMPARE(form.value(u"ftid"_s), u"10"_s);
    QCOMPARE(form.value(u"chargemode"_s), u"2"_s);
    QVERIFY(!form.contains(u"km"_s)); // no estimate from mere endpoint distance
    QVERIFY(!form.contains(u"pilotname"_s)); // authenticated uid is authoritative
    QVERIFY(VF::matchesSubmission(*d, remote(), 12, 2));
}
void tst_Vereinsflieger::noInventedMeter() {
    auto entry = sample(); entry[u"meterStart"_s] = -1;
    const auto d = VF::parseDraft(entry); QVERIFY(d.has_value());
    QVERIFY(!VF::validateUpload(*d, 2, false).isEmpty());
    QVERIFY(VF::validateUpload(*d, 2, true).isEmpty());
    const auto form = VF::flightForm(*d, 12, 2);
    QVERIFY(!form.contains(u"motorstart"_s)); QVERIFY(!form.contains(u"motorend"_s));
    QVERIFY(!VF::validateUpload(*d, 0, true).isEmpty());
    entry[u"launch"_s] = u"aerotow"_s;
    const auto glider = VF::parseDraft(entry); QVERIFY(glider.has_value());
    QVERIFY(!VF::validateUpload(*glider, 2, true).isEmpty());
}
void tst_Vereinsflieger::responseValidation() {
    QVERIFY(VF::flightList("[]").has_value());
    QVERIFY(!VF::flightList(R"({"httpstatuscode":200})").has_value());
    QVERIFY(!VF::flightList(R"({"unexpected":[]})").has_value());
    QVERIFY(!VF::flightList("{}").has_value());
    QVERIFY(!VF::flightList(R"({"data":null})").has_value());
    QVERIFY(!VF::flightList(R"({"httpstatuscode":401,"data":{}})").has_value());
    QVERIFY(!VF::flightList(R"({"data":{},"error":"denied"})").has_value());
    QVERIFY(VF::flightList(R"({"flights":{}})").has_value());
    QVERIFY(VF::flightList(R"({"httpstatuscode":200,"data":{}})").has_value());
    const QJsonObject keyed{{u"8123"_s, remote()}};
    const auto wrapped = VF::flightList(json(QJsonObject{{u"data"_s, keyed}}));
    QVERIFY(wrapped.has_value()); QCOMPARE(wrapped->size(), 1);
    QVERIFY(!VF::flightList(R"({"data":{"1":{"flid":1}}})").has_value());
    QVERIFY(!VF::flightList(R"([{"flid":1}])").has_value());
    QVERIFY(VF::flightList(list(remote())).has_value());
    auto d = VF::parseDraft(sample()); QVERIFY(d.has_value());
    auto row = remote(); row[u"uidpilot"_s] = 45;
    QVERIFY(VF::possibleDuplicate(*d, row)); // independent of pilot
    QVERIFY(!VF::sameFlight(*d, row, 12));
    row = remote(); row[u"motorend"_s] = 1235.5;
    QVERIFY(!VF::matchesSubmission(*d, row, 12, 2));
    row = remote(); row[u"departuretime"_s] = u"23:55"_s; row[u"arrivaltime"_s] = u"00:05"_s;
    QCOMPARE(VF::arrival(row).date(), QDate(2025, 11, 21));
}
void tst_Vereinsflieger::loginAndUpload() {
    QTemporaryDir dir; QVERIFY(dir.isValid()); Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client); QVERIFY(client.connected());
    QCOMPARE(fake.requests.size(), 3);
    QCOMPARE(fake.requests[0].method, QByteArray("GET"));
    QCOMPARE(fake.requests[0].path, u"auth/accesstoken"_s);
    QCOMPARE(fake.requests[1].path, u"auth/signin"_s);
    QCOMPARE(fake.requests[1].fields.value(u"password"_s), u"900150983cd24fb0d6963f7d28e17f72"_s);
    QCOMPARE(fake.requests[1].fields.value(u"cid"_s), u"23"_s);
    QCOMPARE(fake.requests[2].path, u"auth/getuser"_s);
    fake.responses.enqueue({200, true, "[]"});
    fake.responses.enqueue({200, true, json(remote())});
    fake.responses.enqueue({200, true, json(remote())});
    client.submitFlight(sample(), 2, false, true);
    QCOMPARE(fake.requests[3].path, u"flight/list/date"_s);
    QCOMPARE(fake.requests[3].fields.value(u"dateparam"_s), u"2025-11-20"_s);
    QCOMPARE(fake.requests[4].path, u"flight/add"_s);
    QCOMPARE(fake.requests[4].fields.value(u"accesstoken"_s), u"fake-session"_s);
    QCOMPARE(fake.requests[5].path, u"flight/get/8123"_s);
    QVERIFY(client.message().contains(u"8123"_s));
    QCOMPARE(client.transferStatus(sample().value(u"uuid"_s).toString()), u"confirmed"_s);
    client.submitFlight(sample(), 2, false, true);
    QCOMPARE(fake.requests.size(), 6);
    fake.responses.enqueue({200,true,{}});
    client.logout();
    QCOMPARE(fake.requests.last().method, QByteArray("DELETE"));
    QCOMPARE(fake.requests.last().path, u"auth/signout/fake-session"_s);
    QVERIFY(!client.connected());
}
void tst_Vereinsflieger::duplicatesAndConsent() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client);
    client.submitFlight(sample(), 2, false, false);
    QCOMPARE(fake.requests.size(), 3);
    auto row = remote(); row[u"uidpilot"_s] = 42;
    fake.responses.enqueue({200,true,list(row)});
    client.submitFlight(sample(), 2, false, true);
    QCOMPARE(fake.requests.size(), 4);
    QVERIFY(client.transferStatus(sample().value(u"uuid"_s).toString()).isEmpty());
}
void tst_Vereinsflieger::ambiguousWriteAndReconcile() {
    QTemporaryDir dir; Fake fake;
    const auto journal = dir.filePath(u"journal.ini"_s);
    const auto uuid = sample().value(u"uuid"_s).toString();
    {
        VereinsfliegerClient client(fake.transport(), journal);
        fake.login(client);
        fake.responses.enqueue({200, true, "[]"});
        fake.responses.enqueue({0,false,{}});
        client.submitFlight(sample(), 2, false, true);
        QCOMPARE(client.transferStatus(uuid), u"pending"_s);
    }
    Fake next;
    VereinsfliegerClient reopened(next.transport(), journal);
    next.login(reopened);
    reopened.submitFlight(sample(), 2, false, true);
    QCOMPARE(next.requests.size(), 3);
    next.responses.enqueue({200,true,list(remote())});
    reopened.checkExisting(sample());
    QCOMPARE(reopened.matchingRemoteId(), u"8123"_s);
    reopened.linkExisting(sample(), false);
    QCOMPARE(reopened.transferStatus(uuid), u"pending"_s);
    reopened.linkExisting(sample(), true);
    QCOMPARE(reopened.transferStatus(uuid), u"confirmed"_s);
    QCOMPARE(next.requests.size(), 4); // no duplicate write
}
void tst_Vereinsflieger::unknownListBlocks() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client);
    fake.responses.enqueue({200,true,R"({"unknown":[]})"});
    fake.responses.enqueue({200,true,R"({"httpstatuscode":200})"});
    client.submitFlight(sample(), 2, false, true);
    QCOMPARE(fake.requests.size(), 5);
    QCOMPARE(fake.requests.last().path, u"flight/list/daterange"_s);
    QVERIFY(client.message().contains(u"keine Übertragung"_s));
    QVERIFY(client.message().contains(u"Tagesliste:"_s));
    QVERIFY(client.transferStatus(sample().value(u"uuid"_s).toString()).isEmpty());
}
void tst_Vereinsflieger::alternativeDayList() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client);
    fake.responses.enqueue({200,true,"{}"});
    fake.responses.enqueue({200,true,R"({"data":{}})"});
    fake.responses.enqueue({200,true,json(remote())});
    fake.responses.enqueue({200,true,json(remote())});
    client.submitFlight(sample(), 2, false, true);
    QCOMPARE(fake.requests.size(), 7);
    QCOMPARE(fake.requests[3].path, u"flight/list/date"_s);
    QCOMPARE(fake.requests[4].path, u"flight/list/daterange"_s);
    QCOMPARE(fake.requests[4].fields.value(u"datefrom"_s), u"2025-11-19"_s);
    QCOMPARE(fake.requests[4].fields.value(u"dateto"_s), u"2025-11-21"_s);
    QCOMPARE(fake.requests[5].path, u"flight/add"_s);
    QCOMPARE(fake.requests[6].path, u"flight/get/8123"_s);
    QCOMPARE(client.transferStatus(sample().value(u"uuid"_s).toString()),u"confirmed"_s);
}
void tst_Vereinsflieger::alternativeDayListDuplicate() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client);
    fake.responses.enqueue({200,true,"{}"});
    auto row = remote(); row[u"uidpilot"_s] = 45;
    fake.responses.enqueue({200,true,json(QJsonObject{{u"flights"_s,QJsonObject{{u"8123"_s,row}}}})});
    client.submitFlight(sample(), 2, false, true);
    QCOMPARE(fake.requests.size(), 5);
    QVERIFY(client.message().contains(u"Doppeleintrag"_s));
    QVERIFY(client.transferStatus(sample().value(u"uuid"_s).toString()).isEmpty());
}
void tst_Vereinsflieger::twoFactor() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.responses.enqueue({200,true,R"({"accesstoken":"token"})"});
    fake.responses.enqueue({403,true,R"({"need_2fa":1})"});
    fake.responses.enqueue({200,true,{}});
    client.login(u"test"_s,u"pass"_s,u"fake-key"_s,23,{});
    QVERIFY(client.needsTwoFactor());
    QVERIFY(!client.connected());
    fake.loginResponses();
    client.login(u"test"_s,u"pass"_s,u"fake-key"_s,23,u"123456"_s);
    QCOMPARE(fake.requests[4].fields.value(u"auth_secret"_s), u"123456"_s);
    QVERIFY(client.connected());
}
void tst_Vereinsflieger::ownReadImport() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client);
    auto fi = remote(); fi[u"uidpilot"_s] = 50; fi[u"flid"_s] = 8124;
    fake.responses.enqueue({200,true,QJsonDocument(QJsonArray{remote(),fi}).toJson()});
    client.fetchOwnFlights(100);
    QCOMPARE(fake.requests.last().path, u"flight/list/myflights"_s);
    QCOMPARE(client.ownFlights().size(), 1);
    const auto entry = client.ownFlights().at(0).toMap();
    QCOMPARE(entry.value(u"engineMinutes"_s).toInt(), 45);
    QCOMPARE(entry.value(u"meterStart"_s).toInt(), 74055);
    QCOMPARE(entry.value(u"meterEnd"_s).toInt(), 74100);
    QVERIFY(client.noteImported(0));
    QCOMPARE(client.transferStatus(entry.value(u"uuid"_s).toString()), u"confirmed"_s);
}
void tst_Vereinsflieger::readOnlyTrial() {
    QTemporaryDir dir; QVERIFY(dir.isValid()); Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s), nullptr, true);
    QVERIFY(client.readOnly());
    fake.login(client); QVERIFY(client.connected());
    fake.responses.enqueue({200,true,list(remote())});
    client.fetchOwnFlights(100);
    QCOMPARE(client.ownFlights().size(), 1);
    QCOMPARE(fake.requests.last().path, u"flight/list/myflights"_s);
    client.submitFlight(sample(), 2, false, true);
    QCOMPARE(fake.requests.size(), 4);
    QVERIFY(client.transferStatus(sample().value(u"uuid"_s).toString()).isEmpty());
    fake.responses.enqueue({200,true,{}});
    client.logout();
    QCOMPARE(fake.requests.last().method, QByteArray("DELETE"));
    QVERIFY(!client.connected());
}
void tst_Vereinsflieger::dryRunDoesNotWrite() {
    QTemporaryDir dir; QVERIFY(dir.isValid()); Fake fake;
    VereinsfliegerClient defaultClient;
    QVERIFY(defaultClient.readOnly()); // no dedicated upload build definition
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client); QVERIFY(client.connected());
    fake.responses.enqueue({200,true,"[]"});
    client.preflightFlight(sample(), 2, false);
    QCOMPARE(fake.requests.size(), 4);
    QCOMPARE(fake.requests.last().path, u"flight/list/date"_s);
    QVERIFY(client.transferStatus(sample().value(u"uuid"_s).toString()).isEmpty());
    // The following submission must perform its own fresh duplicate check.
    fake.responses.enqueue({200,true,list(remote())});
    client.submitFlight(sample(), 2, false, true);
    QCOMPARE(fake.requests.size(), 5);
    QCOMPARE(fake.requests.last().path, u"flight/list/date"_s);
    QVERIFY(client.transferStatus(sample().value(u"uuid"_s).toString()).isEmpty());
}
void tst_Vereinsflieger::meiersbergExactSpelling() {
    QTemporaryDir dir; QVERIFY(dir.isValid()); Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    QCOMPARE(client.mappedAirfield(u" MEIERSBERG "_s), u"Meiersberg"_s);
    QCOMPARE(client.mappedAirfield(u"meiersberg"_s), u"Meiersberg"_s);
    QCOMPARE(client.mappedAirfield(u"Meiersberg"_s), u"Meiersberg"_s);
    QCOMPARE(client.mappedAirfield(u"MEIERSBERG WEST"_s), u"MEIERSBERG WEST"_s);
    QCOMPARE(client.mappedAirfield(u"EDTL"_s), u"EDTL"_s);
    QVERIFY(!client.saveAirfieldAlias(u"ALT"_s, u"New"_s).isEmpty());
    fake.login(client); QVERIFY(client.connected());
    auto entry = sample();
    entry[u"departure"_s] = u"MEIERSBERG"_s; entry[u"arrival"_s] = u"mEiErSbErG"_s;
    auto row = remote(); row[u"departurelocation"_s] = u"Meiersberg"_s; row[u"arrivallocation"_s] = u"Meiersberg"_s;
    fake.responses.enqueue({200,true,"[]"});
    fake.responses.enqueue({200,true,json(row)});
    fake.responses.enqueue({200,true,json(row)});
    client.submitFlight(entry, 2, false, true);
    QCOMPARE(fake.requests.last().path, u"flight/get/8123"_s);
    QCOMPARE(fake.requests[4].fields.value(u"departurelocation"_s), u"Meiersberg"_s);
    QCOMPARE(fake.requests[4].fields.value(u"arrivallocation"_s), u"Meiersberg"_s);
    QCOMPARE(client.transferStatus(entry.value(u"uuid"_s).toString()), u"confirmed"_s);
}
void tst_Vereinsflieger::clubAirfieldAliases() {
    QTemporaryDir dir; QVERIFY(dir.isValid());
    const auto file = dir.filePath(u"journal.ini"_s);
    {
        Fake fake;
        VereinsfliegerClient client(fake.transport(), file);
        fake.login(client);
        QVERIFY(client.saveAirfieldAlias(u" TESTPLATZ "_s, u"Testplatz am See"_s).isEmpty());
        QVERIFY(client.saveAirfieldAlias(u"Testplatz"_s, u"Testplatz Nord"_s).isEmpty());
        QVERIFY(!client.saveAirfieldAlias(u"test"_s, u""_s).isEmpty());
        QCOMPARE(client.mappedAirfield(u"TESTPLATZ"_s), u"Testplatz Nord"_s);
        QCOMPARE(client.mappedAirfield(u"EDTF"_s), u"EDTF"_s);
        QCOMPARE(fake.requests.size(), 3); // settings changes are local only
    }
    {
        Fake fake;
        VereinsfliegerClient client(fake.transport(), file);
        fake.login(client);
        QCOMPARE(client.mappedAirfield(u"testplatz"_s), u"Testplatz Nord"_s);
        auto entry = sample(); entry[u"departure"_s] = u"TESTPLATZ"_s;
        entry[u"arrival"_s] = u"EDTL"_s;
        auto row = remote(); row[u"departurelocation"_s] = u"Testplatz Nord"_s;
        fake.responses.enqueue({200,true,"[]"});
        fake.responses.enqueue({200,true,json(row)});
        fake.responses.enqueue({200,true,json(row)});
        client.submitFlight(entry, 2, false, true);
        QCOMPARE(fake.requests[4].fields.value(u"departurelocation"_s), u"Testplatz Nord"_s);
        QCOMPARE(fake.requests[4].fields.value(u"arrivallocation"_s), u"EDTL"_s);
        QCOMPARE(client.transferStatus(entry.value(u"uuid"_s).toString()), u"confirmed"_s);
        QVERIFY(client.removeAirfieldAlias(u"testplatz"_s).isEmpty());
        QCOMPARE(client.mappedAirfield(u"TESTPLATZ"_s), u"TESTPLATZ"_s);
        QCOMPARE(client.mappedAirfield(u"MEIERSBERG"_s), u"Meiersberg"_s);
        QVERIFY(client.saveAirfieldAlias(u"MEIERSBERG"_s, u"Meiersberg Club A"_s).isEmpty());
        QCOMPARE(client.mappedAirfield(u"meiersberg"_s), u"Meiersberg Club A"_s);
    }
    {
        Fake fake;
        VereinsfliegerClient client(fake.transport(), file);
        fake.loginResponses();
        client.login(u"fake-user"_s, u"abc"_s, u"app+key"_s, 24, {});
        QCOMPARE(client.clubId(), 24);
        QCOMPARE(client.mappedAirfield(u"MEIERSBERG"_s), u"Meiersberg"_s);
        QCOMPARE(client.mappedAirfield(u"TESTPLATZ"_s), u"TESTPLATZ"_s);
    }
    {
        Fake fake;
        VereinsfliegerClient client(fake.transport(), file);
        fake.login(client);
        QCOMPARE(client.mappedAirfield(u"MEIERSBERG"_s), u"Meiersberg Club A"_s);
        QVERIFY(client.removeAirfieldAlias(u"MEIERSBERG"_s).isEmpty());
        QCOMPARE(client.mappedAirfield(u"MEIERSBERG"_s), u"Meiersberg"_s);
    }
}
void tst_Vereinsflieger::verifiedRejectionCanRetry() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client);
    fake.responses.enqueue({200,true,"[]"});
    fake.responses.enqueue({400,true,{}});
    client.submitFlight(sample(),2,false,true);
    QVERIFY(client.transferStatus(sample().value(u"uuid"_s).toString()).isEmpty());
    fake.responses.enqueue({200,true,"[]"});
    fake.responses.enqueue({200,true,json(remote())});
    fake.responses.enqueue({200,true,json(remote())});
    client.submitFlight(sample(),2,false,true);
    QCOMPARE(client.transferStatus(sample().value(u"uuid"_s).toString()),u"confirmed"_s);
}
void tst_Vereinsflieger::minimalSuccessReadback() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client);
    fake.responses.enqueue({200,true,"[]"});
    fake.responses.enqueue({200,true,R"({"flid":8123})"});
    fake.responses.enqueue({200,true,json(remote())});
    client.submitFlight(sample(),2,false,true);
    QCOMPARE(fake.requests.last().method, QByteArray("POST"));
    QCOMPARE(fake.requests.last().path, u"flight/get/8123"_s);
    QCOMPARE(client.transferStatus(sample().value(u"uuid"_s).toString()),u"confirmed"_s);
}
void tst_Vereinsflieger::fullResponseRequiresReadback() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client);
    fake.responses.enqueue({200,true,"[]"});
    fake.responses.enqueue({200,true,json(remote())});
    auto mismatched = remote(); mismatched[u"callsign"_s] = u"D-OTHER"_s;
    fake.responses.enqueue({200,true,json(mismatched)});
    client.submitFlight(sample(),2,false,true);
    QCOMPARE(fake.requests.size(), 6);
    QCOMPARE(fake.requests.last().path, u"flight/get/8123"_s);
    QCOMPARE(client.transferStatus(sample().value(u"uuid"_s).toString()),u"pending"_s);
    QVERIFY(client.message().contains(u"nicht eindeutig"_s));
    client.submitFlight(sample(),2,false,true);
    QCOMPARE(fake.requests.size(), 6);
}
void tst_Vereinsflieger::unsuccessfulApiResponseBlocksRetry() {
    QTemporaryDir dir; Fake fake;
    VereinsfliegerClient client(fake.transport(), dir.filePath(u"journal.ini"_s));
    fake.login(client);
    fake.responses.enqueue({200,true,"[]"});
    fake.responses.enqueue({200,true,R"({"httpstatuscode":500,"flid":8123})"});
    client.submitFlight(sample(),2,false,true);
    QCOMPARE(fake.requests.size(), 5);
    QCOMPARE(client.transferStatus(sample().value(u"uuid"_s).toString()),u"pending"_s);
    QVERIFY(client.message().contains(u"API-Fehler"_s));
    client.submitFlight(sample(),2,false,true);
    QCOMPARE(fake.requests.size(), 5);
}
QTEST_GUILESS_MAIN(tst_Vereinsflieger)
#include "tst_Vereinsflieger.moc"
