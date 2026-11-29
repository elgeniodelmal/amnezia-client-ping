import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import SortFilterProxyModel 0.2

import PageEnum 1.0
import ContainerProps 1.0
import ContainersModelFilters 1.0
import Style 1.0

import "./"
import "../Controls2"
import "../Controls2/TextTypes"
import "../Config"
import "../Components"

PageType {
    id: root

    property var apiAvailableProtocols: []
    property string apiCurrentProtocol: ""

    readonly property bool isApiProtocolSelectionVisible: ServersUiController.isDefaultServerFromApi && root.apiAvailableProtocols.length > 0
    readonly property bool isOutdatedAwgWarningVisible: ServersUiController.defaultServerHasOutdatedAwgContainer

    function updateApiProtocolState() {
        if (ServersUiController.isDefaultServerFromApi) {
            root.apiAvailableProtocols = SubscriptionUiController.availableProtocols(ServersUiController.defaultServerId)
            root.apiCurrentProtocol = SubscriptionUiController.currentProtocol(ServersUiController.defaultServerId)
        } else {
            root.apiAvailableProtocols = []
            root.apiCurrentProtocol = ""
        }
    }

    function openServerInfo() {
        ServersUiController.setProcessedServerId(ServersUiController.defaultServerId)

        if (ServersUiController.isServerFromApi(ServersUiController.processedServerId)) {
            if (ServersUiController.isServerCountrySelectionAvailable(ServersUiController.processedServerId)) {
                PageController.goToPage(PageEnum.PageSettingsApiAvailableCountries)
            } else {
                PageController.showBusyIndicator(true)
                let result = SubscriptionUiController.getAccountInfo(ServersUiController.processedServerId, false)
                PageController.showBusyIndicator(false)
                if (!result) {
                    return
                }

                PageController.goToPage(PageEnum.PageSettingsApiServerInfo)
            }
        } else {
            PageController.goToPage(PageEnum.PageSettingsServerInfo)
        }
    }

    function openProtocolSelection() {
        if (ConnectionController.isConnectionInProgress) {
            PageController.showNotificationMessage(qsTr("Unable change protocol while trying to make an active connection"))
            return
        }
        if (ConnectionController.isConnected) {
            PageController.showNotificationMessage(qsTr("Cannot change protocol during active connection"))
            return
        }
        protocolSelectionDrawer.open()
    }

    function protocolDisplayName(protocol) {
        switch (protocol) {
        case "awg": return "AmneziaWG"
        case "vless": return "VLESS"
        default: return protocol || ""
        }
    }

    Component.onCompleted: {
        root.updateApiProtocolState()
    }

    Connections {
        target: ServersUiController

        function onDefaultServerIdChanged() {
            root.updateApiProtocolState()
        }
    }

    Connections {
        target: PageController

        function onRestorePageHomeState(isContainerInstalled) {
            drawer.open()
            if (isContainerInstalled) {
                containersSheet.open()
            }
        }
    }

    Item {
        anchors.fill: parent
        anchors.bottomMargin: collapsedBar.height

        ColumnLayout {
            anchors.fill: parent
            anchors.topMargin: PageController.safeAreaTopMargin
            anchors.bottomMargin: 12

            spacing: 0

            HomeInfoButton {
                id: loggingButton

                property bool isLoggingEnabled: SettingsController.isLoggingEnabled

                Layout.alignment: Qt.AlignHCenter

                visible: isLoggingEnabled ? true : false
                largeText: true
                text: qsTr("Logging enabled")

                onClicked: {
                    PageController.goToPage(PageEnum.PageSettingsLogging)
                }
            }

            HomeInfoButton {
                id: devGatewayButton

                property bool isDevGatewayEnabled: SettingsController.isDevGatewayEnv

                Layout.alignment: Qt.AlignHCenter

                visible: SettingsController.isDevModeEnabled && isDevGatewayEnabled
                largeText: true
                text: qsTr("Dev gateway enabled")

                onClicked: {
                    PageController.goToPage(PageEnum.PageDevMenu)
                }
            }

            Item {
                id: connectButtonArea

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 140
                Layout.topMargin: 16
                Layout.bottomMargin: 28

                ConnectButton {
                    id: connectButton

                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width, parent.height)
                    height: width
                }
            }


            Item {
                id: httpsLatencyV3

                Layout.fillWidth: true
                Layout.preferredHeight: 36

                property int latency: -1
                property bool testing: false
                property bool attempted: false
                property var request: null
                property double startedAt: 0
                property bool initialized: false
                property bool autoEnabled: ServerLatencyController.httpsIntervalSeconds > 0
                readonly property bool canProbe: root.visible && visible
                    && Qt.application.state === Qt.ApplicationActive
                    && !ConnectionController.isConnectionInProgress
                onCanProbeChanged: {
                    if (!initialized) return
                    if (!canProbe) cancelTest()
                    else if (autoEnabled) testLatency()
                }
                onAutoEnabledChanged: {
                    if (initialized && autoEnabled && canProbe) testLatency()
                }

                function cancelTest() {
                    var oldRequest = request
                    request = null
                    testing = false
                    timeoutTimer.stop()

                    if (oldRequest !== null)
                        oldRequest.abort()
                }

                function testLatency() {
                    if (!initialized || testing || !canProbe)
                        return

                    testing = true
                    attempted = true

                    const serverId = ServersUiController.defaultServerId
                    const countryCode = ServerLatencyController.defaultCountryCode()
                    const protocol = root.apiCurrentProtocol
                    const connected = ConnectionController.isConnected
                    const fullTunnel = !IpSplitTunnelingController.isSplitTunnelingEnabled
                        && !AppSplitTunnelingController.isSplitTunnelingEnabled
                        && !ServersUiController.isDefaultServerDefaultContainerHasSplitTunneling
                    var xhr = new XMLHttpRequest()
                    request = xhr

                    xhr.onreadystatechange = function() {
                        if (request !== xhr)
                            return

                        if (xhr.readyState !== XMLHttpRequest.DONE)
                            return

                        timeoutTimer.stop()

                        if (xhr.status === 204) {
                            latency = Math.max(
                                1, Date.now() - startedAt
                            )
                            if (fullTunnel && connected && ConnectionController.isConnected
                                    && serverId === ServersUiController.defaultServerId
                                    && countryCode === ServerLatencyController.defaultCountryCode()
                                    && protocol === root.apiCurrentProtocol
                                    && countryCode !== "" && protocol !== ""
                                    && !IpSplitTunnelingController.isSplitTunnelingEnabled
                                    && !AppSplitTunnelingController.isSplitTunnelingEnabled
                                    && !ServersUiController.isDefaultServerDefaultContainerHasSplitTunneling) {
                                ApiCountryListModel.recordHttpsLatency(serverId, countryCode, protocol, latency)
                            }
                        } else {
                            latency = -1
                        }

                        request = null
                        testing = false

                        console.log(
                            "[PingV3] HTTPS:",
                            latency,
                            "ms, status:",
                            xhr.status
                        )
                    }

                    try {
                        xhr.open(
                            "GET",
                            "https://www.gstatic.com/generate_204?t="
                            + Date.now()
                        )

                        xhr.setRequestHeader(
                            "Cache-Control", "no-cache"
                        )

                        startedAt = Date.now()
                        timeoutTimer.restart()
                        xhr.send()
                    } catch (error) {
                        cancelTest()
                        latency = -1
                        console.log("[PingV3]", error)
                    }
                }

                Timer {
                    id: timeoutTimer
                    interval: 8000
                    repeat: false

                    onTriggered: {
                        httpsLatencyV3.cancelTest()
                        httpsLatencyV3.latency = -1
                        console.log("[PingV3] HTTPS timeout")
                    }
                }

                Timer {
                    interval: Math.max(1, ServerLatencyController.httpsIntervalSeconds) * 1000
                    repeat: true
                    running: httpsLatencyV3.canProbe && httpsLatencyV3.autoEnabled

                    onTriggered: httpsLatencyV3.testLatency()
                }

                Text {
                    anchors.centerIn: parent
                    font.pixelSize: 15

                    text: {
                        if (httpsLatencyV3.testing)
                            return "HTTPS: ..."

                        if (!httpsLatencyV3.attempted)
                            return "HTTPS: нажмите для теста"

                        if (httpsLatencyV3.latency < 0)
                            return "HTTPS: нет ответа"

                        return "HTTPS: "
                            + httpsLatencyV3.latency
                            + " мс"
                    }

                    color: {
                        var ms = httpsLatencyV3.latency

                        if (ms < 0 || httpsLatencyV3.testing)
                            return "#999999"

                        if (ms < 100)
                            return "#4CAF50"

                        if (ms < 200)
                            return "#FFC107"

                        if (ms < 300)
                            return "#FF9800"

                        return "#F44336"
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: httpsLatencyV3.testLatency()
                }


                Connections {
                    id: httpsResetV44
                    target: ConnectionController

                    function onConnectionStateChanged() {
                        if (!httpsLatencyV3.initialized) return
                        httpsLatencyV3.cancelTest()
                        httpsLatencyV3.latency = -1
                        if (httpsLatencyV3.autoEnabled && httpsLatencyV3.canProbe)
                            httpsLatencyV3.testLatency()
                    }
                }

                Connections {
                    target: ServersUiController
                    function onDefaultServerIdChanged() {
                        if (!httpsLatencyV3.initialized) return
                        httpsLatencyV3.cancelTest()
                        httpsLatencyV3.latency = -1
                    }
                }
                Component.onCompleted: {
                    initialized = true
                    if (autoEnabled && canProbe) testLatency()
                }
                Component.onDestruction: cancelTest()
            }


            Item {
                id: handshakeV44

                Layout.fillWidth: true
                Layout.preferredHeight: 30

                visible: ConnectionController.isConnected

                property int rtt: -1
                property int lastLogged: -2

                function refresh() {
                    if (!visible) {
                        rtt = -1
                        lastLogged = -2
                        return
                    }

                    rtt = ServerLatencyController.handshakeRttMs()

                    if (rtt !== lastLogged) {
                        console.log("[PingV45] Handshake RTT:", rtt)
                        lastLogged = rtt
                    }
                }

                onVisibleChanged: refresh()

                Timer {
                    interval: 2000
                    repeat: true
                    running: handshakeV44.visible
                    onTriggered: handshakeV44.refresh()
                }

                Text {
                    anchors.centerIn: parent
                    font.pixelSize: 15

                    text: handshakeV44.rtt > 0
                        ? "AWG RTT: " + handshakeV44.rtt + " мс"
                        : "AWG RTT: ожидание"

                    color: {
                        var ms = handshakeV44.rtt
                        if (ms < 0) return "#999999"
                        if (ms < 100) return "#4CAF50"
                        if (ms < 200) return "#FFC107"
                        if (ms < 300) return "#FF9800"
                        return "#F44336"
                    }
                }
            }

            ServerLatencyBadge {
                visible: !ConnectionController.isConnected && root.apiCurrentProtocol !== "awg"
                         && (testing || quality !== 0)
                latencyMs: ServerLatencyController.defaultServerLatencyMs
                quality: ServerLatencyController.defaultServerQuality
                testing: ServerLatencyController.isDefaultServerTesting
                Layout.alignment: Qt.AlignHCenter
                Layout.bottomMargin: 16
            }

            HomeInfoButton {
                id: splitTunnelingButton

                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: parent.width - 32

                property bool isSplitTunnelingEnabled: IpSplitTunnelingController.isSplitTunnelingEnabled || AppSplitTunnelingController.isSplitTunnelingEnabled ||
                                                       ServersUiController.isDefaultServerDefaultContainerHasSplitTunneling

                text: isSplitTunnelingEnabled ? qsTr("Split tunneling enabled") : qsTr("Split tunneling disabled")

                leftImageSource: "qrc:/images/controls/split-tunneling.svg"
                rightImageSource: "qrc:/images/controls/chevron-down.svg"

                onClicked: {
                    homeSplitTunnelingDrawer.open()
                }

                HomeSplitTunnelingDrawer {
                    id: homeSplitTunnelingDrawer

                    parent: root
                }
            }

            PromoBanner {
                id: promoBanner

                Layout.fillWidth: true
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                Layout.topMargin: 12

                visible: ServersUiController.isAdVisible
                text: ServersUiController.adHeader
                subtitle: ServersUiController.adDescription

                onClicked: Qt.openUrlExternally(ServersUiController.serverAdEndpoint(ServersUiController.defaultServerId))
            }
        }
    }

    Item {
        id: collapsedBar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        height: drawer.contentTopOffset + collapsedSummary.height

        Rectangle {
            anchors.fill: parent
            anchors.bottomMargin: -border.width

            topLeftRadius: 16
            topRightRadius: 16
            color: drawer.defaultColor
            border.color: drawer.borderColor
            border.width: 1
        }

        SheetGrabberType {
            anchors.top: parent.top
            anchors.topMargin: 16
            anchors.horizontalCenter: parent.horizontalCenter
        }

        MouseArea {
            id: collapsedBarMouseArea

            property real pressY: 0
            property bool dragStarted: false

            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            preventStealing: true

            onPressed: function(mouse) {
                pressY = mouse.y
                dragStarted = false
            }
            onPositionChanged: function(mouse) {
                if (!pressed) {
                    return
                }
                if (!dragStarted && pressY - mouse.y > Application.styleHints.startDragDistance) {
                    dragStarted = true
                    drawer.beginDrag()
                }
                if (dragStarted) {
                    drawer.dragTo(drawer.closedY + mouse.y - pressY)
                }
            }
            onReleased: {
                if (dragStarted) {
                    drawer.endDrag()
                }
            }
            onClicked: {
                if (!dragStarted) {
                    drawer.open()
                }
            }
        }

        HomeServerSummary {
            id: collapsedSummary

            anchors.top: parent.top
            anchors.topMargin: drawer.contentTopOffset
            anchors.left: parent.left
            anchors.right: parent.right

            expanded: false
            pressed: collapsedBarMouseArea.pressed
            outdatedWarningVisible: root.isOutdatedAwgWarningVisible
            protocolSelectionVisible: root.isApiProtocolSelectionVisible
            protocolSelectable: root.apiAvailableProtocols.length > 1
            protocolText: root.protocolDisplayName(root.apiAvailableProtocols.length > 1 ? root.apiCurrentProtocol : root.apiAvailableProtocols[0])

            onExpandRequested: drawer.open()
            onServerInfoRequested: root.openServerInfo()
            onProtocolSelectionRequested: root.openProtocolSelection()
        }
    }

    SheetType {
        id: drawer

        bottomY: root.height
        closedY: root.height - collapsedBar.height
        borderColor: AmneziaStyle.color.borderSoft
        grabberTopMargin: 16
        expandedHeight: Qt.platform.os !== "ios" ? root.height * 0.9 : screen.height * 0.77

        onAboutToShow: {
            if (!ConnectionController.isConnected && !ConnectionController.isConnectionInProgress)
                ServerLatencyController.testAllServers()
        }

        Item {
            anchors.fill: parent

            HomeServerSummary {
                id: expandedSummary

                anchors.left: parent.left
                anchors.right: parent.right

                expanded: true
                protocolSelectionVisible: root.isApiProtocolSelectionVisible
                protocolSelectable: root.apiAvailableProtocols.length > 1
                protocolText: root.protocolDisplayName(root.apiAvailableProtocols.length > 1 ? root.apiCurrentProtocol : root.apiAvailableProtocols[0])

                onServerInfoRequested: root.openServerInfo()
                onProtocolSelectionRequested: root.openProtocolSelection()
            }

            ColumnLayout {
                id: serversMenuHeader

                anchors.top: expandedSummary.bottom
                anchors.right: parent.right
                anchors.left: parent.left

                spacing: 0

                ButtonType {
                    id: containersDropDown

                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: parent.width - 32
                    Layout.topMargin: 16

                    visible: !ServersUiController.isDefaultServerFromApi

                    text: ServersUiController.defaultServerDefaultContainerName
                    rightImageSource: "qrc:/images/controls/chevron-down.svg"

                    onClicked: containersSheet.open()
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: containersDropDown.visible ? 18 : 10
                    Layout.leftMargin: 16
                    Layout.rightMargin: 22

                    BodyTextType {
                        Layout.fillWidth: true

                        text: qsTr("Servers")
                        color: AmneziaStyle.color.textTertiary
                    }

                    IconButtonType {
                        size: IconButtonType.Small
                        icon.source: "qrc:/images/controls/refresh-cw.svg"
                        enabled: !ServerLatencyController.isTesting && !ConnectionController.isConnected
                                 && !ConnectionController.isConnectionInProgress
                        Accessible.name: qsTr("Test server ping")

                        onClicked: ServerLatencyController.testAllServers()
                    }
                }
            }

            ServersListView {
                id: serversMenuContent

                anchors.top: serversMenuHeader.bottom
                anchors.right: parent.right
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.topMargin: 12

                onServerSettingsOpened: drawer.close()
            }
        }
    }

    SheetType {
        id: containersSheet

        expandedHeight: windowHeight * 0.9

        ColumnLayout {
            anchors.fill: parent

            spacing: 0

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 48

                IconButtonType {
                    x: 4
                    y: 0
                    icon.source: "qrc:/images/controls/arrow-left.svg"
                    Accessible.name: qsTr("Back")

                    onClicked: containersSheet.close()
                }
            }

            SectionHeaderType {
                Layout.fillWidth: true
                Layout.topMargin: 16
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                Layout.bottomMargin: 32

                headerText: qsTr("VPN protocol")
                descriptionText: qsTr("Select an installed protocol or add a new one")
            }

            HomeContainersListView {
                id: containersListView

                Layout.fillWidth: true
                Layout.fillHeight: true

                bottomMargin: 16 + PageController.safeAreaBottomMargin

                onActivated: containersSheet.close()

                Connections {
                    target: ServersUiController

                    function onDefaultServerIdChanged() {
                        containersListView.updateContainersModelFilters()
                    }
                }

                function updateContainersModelFilters() {
                    if (ServersUiController.isServerHasWriteAccess(ServersUiController.defaultServerId)) {
                        proxyDefaultServerContainersModel.filters = ContainersModelFilters.getWriteAccessProtocolsListFilters()
                    } else {
                        proxyDefaultServerContainersModel.filters = ContainersModelFilters.getReadAccessProtocolsListFilters()
                    }
                }

                model: SortFilterProxyModel {
                    id: proxyDefaultServerContainersModel
                    sourceModel: DefaultServerContainersModel

                    sorters: [
                        RoleSorter { roleName: "isInstalled"; sortOrder: Qt.DescendingOrder }
                    ]
                }

                Component.onCompleted: updateContainersModelFilters()
            }
        }
    }

    SheetType {
        id: protocolSelectionDrawer

        expandedHeight: Math.min(windowHeight * 0.9,
                                 48 + 16 + protocolDrawerHeader.implicitHeight + 32
                                 + protocolDrawerListView.contentHeight + protocolDrawerListView.bottomMargin)

        ColumnLayout {
            id: protocolDrawerContainer

            anchors.fill: parent

            spacing: 0

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 48

                IconButtonType {
                    id: protocolDrawerBackButton

                    x: 4
                    y: 0
                    icon.source: "qrc:/images/controls/arrow-left.svg"
                    Accessible.name: qsTr("Back")

                    onClicked: protocolSelectionDrawer.close()
                }
            }

            SectionHeaderType {
                id: protocolDrawerHeader

                Layout.fillWidth: true
                Layout.topMargin: 16
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                Layout.bottomMargin: 32

                headerText: qsTr("VPN protocol")
            }

            ListViewType {
                id: protocolDrawerListView

                Layout.fillWidth: true
                Layout.fillHeight: true

                leftMargin: 16
                rightMargin: 16
                bottomMargin: 16 + PageController.safeAreaBottomMargin

                model: root.apiAvailableProtocols

                delegate: RadioItemType {
                    id: protocolDrawerRadioButton

                    width: protocolDrawerListView.width - protocolDrawerListView.leftMargin - protocolDrawerListView.rightMargin

                    showSeparator: index < protocolDrawerListView.count - 1

                    text: root.protocolDisplayName(modelData)

                    checked: modelData === root.apiCurrentProtocol

                    onClicked: {
                        protocolSelectionDrawer.close()

                        if (modelData === root.apiCurrentProtocol) {
                            return
                        }

                        if (ConnectionController.isConnected) {
                            PageController.showNotificationMessage(qsTr("Cannot change protocol during active connection"))
                            return
                        }

                        PageController.showBusyIndicator(true)
                        ServersUiController.setProcessedServerId(ServersUiController.defaultServerId)
                        SubscriptionUiController.setCurrentProtocol(ServersUiController.defaultServerId, modelData)
                        if (!SubscriptionUiController.updateServiceFromGateway(ServersUiController.defaultServerId, "", "", true)) {
                            SubscriptionUiController.setCurrentProtocol(ServersUiController.defaultServerId, root.apiCurrentProtocol)
                        }
                        root.updateApiProtocolState()
                        PageController.showBusyIndicator(false)
                    }
                }
            }
        }
    }
}
