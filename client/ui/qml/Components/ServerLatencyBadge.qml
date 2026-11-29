import QtQuick
import QtQuick.Layouts

import ServerQuality 1.0
import "../Controls2"
import "../Controls2/TextTypes"

RowLayout {
    id: root

    property int latencyMs: -1
    property int quality: ServerQuality.Unknown
    property bool testing: false

    visible: testing || quality !== ServerQuality.Unknown

    SpinnerType {
        visible: root.testing
        running: visible
        size: SpinnerType.Small
    }

    CaptionTextType {
        visible: !root.testing
        text: root.latencyMs >= 0 ? qsTr("%1 ms").arg(root.latencyMs) : qsTr("No reply")
        color: root.latencyMs < 0 ? "#999999" : root.latencyMs < 150 ? "#4CAF50" : root.latencyMs < 250 ? "#FFC107" : root.latencyMs < 350 ? "#FF9800" : "#F44336"
        wrapMode: Text.NoWrap
    }
}
