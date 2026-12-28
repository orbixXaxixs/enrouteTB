// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QNetworkAccessManager>
#include <QTimer>
#include <QVariantList>
#include <QDate>
#include <QLockFile>
#include <QSettings>
#include <functional>
#include <memory>

#include "flightlog/VereinsfliegerProtocol.h"

namespace Flightlog {

class VereinsfliegerClient : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool configured READ configured NOTIFY changed)
    Q_PROPERTY(bool secureStorageAvailable READ secureStorageAvailable CONSTANT)
    Q_PROPERTY(int savedClub READ savedClub NOTIFY changed)
    Q_PROPERTY(QString savedUser READ savedUser NOTIFY changed)
    Q_PROPERTY(bool readOnly READ readOnly CONSTANT)
    Q_PROPERTY(QVariantMap airfieldAliases READ airfieldAliases NOTIFY changed)
    Q_PROPERTY(bool connected READ connected NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(bool needsTwoFactor READ needsTwoFactor NOTIFY changed)
    Q_PROPERTY(QString accountName READ accountName NOTIFY changed)
    Q_PROPERTY(int clubId READ clubId NOTIFY changed)
    Q_PROPERTY(QString message READ message NOTIFY changed)
    Q_PROPERTY(QVariantList ownFlights READ ownFlights NOTIFY ownFlightsChanged)
    Q_PROPERTY(QString matchingRemoteId READ matchingRemoteId NOTIFY changed)
    Q_PROPERTY(QString matchingLocalUuid READ matchingLocalUuid NOTIFY changed)
public:
    // The test transport sees exactly the method, documented endpoint and
    // form fields; production uses a fixed HTTPS origin. No real API is needed
    // by regression tests.
    struct Response {
        int status = 0;
        bool complete = false;
        QByteArray body;
        [[nodiscard]] bool ok() const { return complete && status == 200; }
    };
    using Callback = std::function<void(Response)>;
    using Transport = std::function<void(const QByteArray&, const QString&, const VF::Form&, Callback)>;

    explicit VereinsfliegerClient(QObject* parent = nullptr);
    VereinsfliegerClient(Transport transport, QString journalFile, QObject* parent = nullptr, bool readOnly = false);

    struct CredentialStore {
        std::function<QString()> load;
        std::function<bool(const QString&)> save;
        std::function<bool()> erase;
    };
    void setCredentialStore(CredentialStore store) { m_credentials = std::move(store); }
    [[nodiscard]] bool configured() const { return m_savedClub > 0 && !m_savedUser.isEmpty(); }
    [[nodiscard]] bool secureStorageAvailable() const { return bool(m_credentials.save); }
    [[nodiscard]] int savedClub() const { return m_savedClub; }
    [[nodiscard]] QString savedUser() const { return m_savedUser; }
    Q_INVOKABLE void restoreProfile();
    Q_INVOKABLE void ensureConnected(const QString& otp = QString());
    Q_INVOKABLE void configure(const QString& username, const QString& password, const QString& appKey,
                               int cid, const QString& otp);
    Q_INVOKABLE void disconnectProfile();
    [[nodiscard]] bool readOnly() const { return m_readOnly; }

    [[nodiscard]] bool connected() const { return m_uid > 0 && !m_token.isEmpty(); }
    [[nodiscard]] bool busy() const { return m_busy; }
    [[nodiscard]] bool needsTwoFactor() const { return m_needsTwoFactor; }
    [[nodiscard]] QString accountName() const { return m_accountName; }
    [[nodiscard]] int clubId() const { return m_cid; }
    [[nodiscard]] QString message() const { return m_message; }
    [[nodiscard]] QVariantList ownFlights() const { return m_ownFlights; }
    [[nodiscard]] QString matchingRemoteId() const { return m_matchId > 0 ? QString::number(m_matchId) : QString(); }
    [[nodiscard]] QString matchingLocalUuid() const { return m_matchUuid; }

    Q_INVOKABLE void login(const QString& username, const QString& password, const QString& appKey,
                           int cid, const QString& otp);
    Q_INVOKABLE void logout();
    [[nodiscard]] QVariantMap airfieldAliases() const;
    Q_INVOKABLE QString mappedAirfield(const QString& source) const;
    Q_INVOKABLE QString saveAirfieldAlias(const QString& source, const QString& target);
    Q_INVOKABLE QString removeAirfieldAlias(const QString& source);
    Q_INVOKABLE void preflightFlight(const QVariantMap& entry, int chargeMode, bool omitMeters);
    Q_INVOKABLE void submitFlight(const QVariantMap& entry, int chargeMode, bool omitMeters, bool confirmed);
    Q_INVOKABLE void checkExisting(const QVariantMap& entry);
    Q_INVOKABLE void linkExisting(const QVariantMap& entry, bool confirmed);
    Q_INVOKABLE QString transferStatus(const QString& uuid) const;
    Q_INVOKABLE void fetchOwnFlights(int count);
    Q_INVOKABLE bool noteImported(int index);

signals:
    void changed();
    void profileSaved();
    void ownFlightsChanged();

private:
    void request(const QByteArray& method, const QString& path, const VF::Form& fields, Callback callback);
    void finish(const QString& message);
    void clearAccount();
    void signoutToken(const QString& token, Callback callback);
    [[nodiscard]] QString errorMessage(const Response& response) const;
    void readDates(const VF::Draft& draft, const QList<QDate>& dates, int index, const QJsonArray& rows,
                   std::function<void(std::optional<QJsonArray>, QString)> callback);
    void checkFlight(const QVariantMap& entry, int chargeMode, bool omitMeters, bool confirmed, bool send);
    void sendAfterCheck(const VF::Draft& draft, int chargeMode);
    [[nodiscard]] QString airfieldAliasKey() const;
    [[nodiscard]] QVariantMap mappedEntry(const QVariantMap& entry) const;
    [[nodiscard]] QString journalKey(const QString& uuid) const;
    [[nodiscard]] std::unique_ptr<QSettings> journal() const;
    [[nodiscard]] QString journalLockPath() const;
    [[nodiscard]] bool acquireLock();
    [[nodiscard]] bool record(const QString& uuid, const QString& state, qint64 remoteId = -1);
    [[nodiscard]] bool removeRecord(const QString& uuid);
    [[nodiscard]] QString scope() const;
    void begin(const QString& message);
    void clearMatch();
    [[nodiscard]] bool correctJournalScope(const QString& uuid) const;

    CredentialStore m_credentials;
    QString m_pendingProfile;
    int m_savedClub = 0;
    QString m_savedUser;
    const bool m_readOnly;
    QNetworkAccessManager m_network;
    QTimer m_idle;
    Transport m_transport;
    QString m_journalFile;
    std::unique_ptr<QLockFile> m_lock;
    QString m_token;
    int m_cid = 0;
    qint64 m_uid = -1;
    QString m_accountName;
    QString m_message;
    bool m_busy = false;
    bool m_needsTwoFactor = false;
    QVariantList m_ownFlights;
    qint64 m_matchId = -1;
    QString m_matchUuid;
    QByteArray m_matchFingerprint;
};
} // namespace Flightlog
