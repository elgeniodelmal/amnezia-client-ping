#include "serverLatencyController.h"

#include <QJsonDocument>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QDir>
#include <QTimeZone>
#include <QRegularExpression>
#include "core/controllers/logsController.h"
#include <QDebug>


#include "core/controllers/connectionController.h"
#include "core/controllers/serversController.h"
#include "core/controllers/settingsController.h"
#include "core/protocols/protocolUtils.h"

using namespace amnezia;

ServerLatencyController::ServerLatencyController(ServersController *serversController,
                                                 SettingsController *settingsController,
                                                 ConnectionController *connectionController, QObject *parent)
    : QObject(parent),
      m_serversController(serversController),
      m_settingsController(settingsController),
      m_connectionController(connectionController)
{
    qInfo() << "[PingV43] Native bridge isolated";
}

void ServerLatencyController::testAllServers()
{
    if (m_connectionController->isConnected()) return;

    for (const ServerDescription &server :
         m_serversController->buildServerDescriptions(m_settingsController->isAmneziaDnsEnabled())) {
        startProbe(server);
    }
}

void ServerLatencyController::testDefaultServer()
{
    if (m_connectionController->isConnected()) return;
    const QString defaultServerId = m_serversController->getDefaultServerId();
    for (const ServerDescription &server :
         m_serversController->buildServerDescriptions(m_settingsController->isAmneziaDnsEnabled())) {
        if (server.serverId == defaultServerId) {
            startProbe(server);
            return;
        }
    }
}

bool ServerLatencyController::isTesting() const
{
    return !m_activeProbes.isEmpty();
}

bool ServerLatencyController::isTesting(const QString &serverId) const
{
    return m_activeProbes.contains(serverId);
}

std::optional<LatencyResult> ServerLatencyController::result(const QString &serverId) const
{
    const auto it = m_results.constFind(serverId);
    if (it == m_results.constEnd()) {
        return std::nullopt;
    }
    return it.value();
}

void ServerLatencyController::startProbe(const ServerDescription &server)
{
    if (m_activeProbes.contains(server.serverId)) {
        return;
    }

    const std::optional<LatencyEndpoint> endpoint = endpointFor(server);
    if (!endpoint.has_value()) {
        return;
    }

    const bool wasTesting = isTesting();
    auto *probe = new LatencyProbe(endpoint.value(), this);
    m_activeProbes.insert(server.serverId, probe);

    connect(probe, &LatencyProbe::finished, this, [this, probe, serverId = server.serverId](const LatencyResult &result) {
        m_activeProbes.remove(serverId);
        probe->deleteLater();
        m_results.insert(serverId, result);
        emit serverLatencyChanged(serverId);
        if (!isTesting()) {
            emit testingChanged();
        }
    });

    if (!wasTesting) {
        emit testingChanged();
    }
    emit serverLatencyChanged(server.serverId);
    probe->start();
}

std::optional<LatencyEndpoint> ServerLatencyController::endpointFor(const ServerDescription &server) const
{
    if (server.hostName.isEmpty()) {
        return std::nullopt;
    }

    const ContainerConfig containerConfig =
            m_serversController->getContainerConfig(server.serverId, server.defaultContainer);

    QString port = containerConfig.protocolConfig.port();
    QString transportProto = containerConfig.protocolConfig.transportProto();

    const OpenVpnProtocolConfig *openVpnConfig = containerConfig.getOpenVpnProtocolConfig();
    if (port.isEmpty() && openVpnConfig && openVpnConfig->hasClientConfig()) {
        port = openVpnConfig->clientConfig->remotePort();
        transportProto = openVpnConfig->clientConfig->remoteTransportProto();
    }

    const XrayProtocolConfig *xrayConfig = containerConfig.getXrayProtocolConfig();
    if (port.isEmpty() && xrayConfig && xrayConfig->hasClientConfig()) {
        const QJsonObject nativeConfig =
                QJsonDocument::fromJson(xrayConfig->clientConfig->nativeConfig.toUtf8()).object();
        port = XrayClientConfig::serverPortFromNativeJson(nativeConfig);
    }

    const TransportProto transport = transportProto.isEmpty()
            ? ProtocolUtils::defaultTransportProto(containerConfig.getProtocolType())
            : ProtocolUtils::transportProtoFromString(transportProto);

    return LatencyEndpoint { server.hostName, port.toUShort(), transport == TransportProto::Tcp };
}


int ServerLatencyController::handshakeRttMs() const
{
#ifdef Q_OS_ANDROID
    if (!m_connectionController->isConnected())
        return -1;

    QString log;
    const QStringList paths =
        LogsController::files(LogsController::Stream::Tunnel);

    if (!paths.isEmpty()) {
        const QDir dir = QFileInfo(paths.last()).absoluteDir();
        QFile file(dir.filePath(QStringLiteral("ping-v45.log")));

        if (file.open(QIODevice::ReadOnly)) {
            log = QString::fromUtf8(file.read(65536));
        }
    }

    static const QRegularExpression pattern(
        QStringLiteral(
            R"((\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3})\s+\+0000\s+(\d+)\s+\d+\s+\w\s+AmneziaWG/([^:]+):\s+peer\(([^)]+)\)\s+-\s+(Sending handshake initiation|Received handshake response))"
        )
    );

    QHash<QString, QDateTime> pending;
    int latest = -1;

    const QDateTime now = QDateTime::currentDateTimeUtc();
    const int year = now.date().year();

    auto matches = pattern.globalMatch(log);

    while (matches.hasNext()) {
        const auto match = matches.next();

        QDateTime stamp = QDateTime::fromString(
            QString::number(year) + "-" + match.captured(1),
            QStringLiteral("yyyy-MM-dd HH:mm:ss.zzz")
        );

        stamp.setTimeZone(QTimeZone::utc());

        if (!stamp.isValid())
            continue;

        if (stamp > now.addSecs(60))
            stamp = stamp.addYears(-1);

        const QString key =
            match.captured(2) + "/" +
            match.captured(3) + "/" +
            match.captured(4);

        if (match.captured(5).startsWith("Sending")) {
            pending.insert(key, stamp);
            continue;
        }

        if (!pending.contains(key))
            continue;

        const qint64 ms = pending.take(key).msecsTo(stamp);
        const qint64 age = stamp.msecsTo(now);

        if (ms > 0 && ms < 5000 &&
            age >= 0 && age < 180000) {
            latest = static_cast<int>(ms);
        }
    }

    return latest;
#else
    return -1;
#endif
}
