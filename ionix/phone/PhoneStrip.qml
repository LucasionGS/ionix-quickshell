// The status strip along the top of a phone's screen: the time on the left, and on the
// right what is worth a glance — notifications, network, volume and battery.
//
// It reads the same services the bar's indicators do. All of it is one touch target:
// a tap, or a pull down, opens the status panel, which has the controls the glyphs stand
// for. The strip is only as tall as Config.phone.stripHeight, so it is a landmark more
// than a button, and the panel can be reached from Back's and Home's neighbours too.

import QtQuick
import Quickshell
import Quickshell.Networking
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.config
import qs.services

PanelWindow {
    id: root

    required property var phone
    screen: root.phone.modelData

    readonly property var wifiDevice: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var wiredDevice: Networking.devices.values.find(d => d.type === DeviceType.Wired) ?? null
    readonly property var activeWifi: root.wifiDevice?.networks?.values?.find(n => n.connected) ?? null
    readonly property bool wiredUp: !!root.wiredDevice?.connected
    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: !!root.battery?.isLaptopBattery
    readonly property real percent: (root.battery?.percentage ?? 0) * 100
    readonly property bool charging: root.battery?.state === UPowerDeviceState.Charging || root.battery?.state === UPowerDeviceState.FullyCharged

    readonly property string networkGlyph: {
        if (root.wiredUp)
            return Icons.ethernet;
        if (!Networking.wifiEnabled)
            return Icons.wifiOff;
        if (root.activeWifi)
            return Icons.wifi(root.activeWifi.signalStrength);
        return Icons.disconnected;
    }

    WlrLayershell.namespace: "ionix-phone-strip"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: true
        left: true
        right: true
    }

    implicitHeight: Config.phone.stripHeight
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: Config.phone.stripHeight
    color: "transparent"

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.barFill

        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Theme.divider
        }
    }

    Text {
        anchors.left: parent.left
        anchors.leftMargin: Theme.sp4
        anchors.verticalCenter: parent.verticalCenter
        text: Qt.formatTime(clock.date, Config.clock.format)
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fsBase
        font.weight: Font.DemiBold
        color: Theme.textBright
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: Theme.sp4
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.sp4

        Row {
            visible: Notifications.count > 0 || Notifications.dnd
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.sp2

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Notifications.dnd ? Icons.bellDnd : Icons.bell
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsIcon
                color: Notifications.hasCritical ? Theme.red : Theme.textBright
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: Notifications.count > 0
                text: Notifications.count
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsSm
                font.weight: Font.DemiBold
                color: Theme.textBright
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: Config.network.enabled
            text: root.networkGlyph
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fsIcon
            color: Theme.textBright
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Icons.volume(Audio.volume, Audio.muted, Audio.portType)
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fsIcon
            color: Theme.textBright
        }

        Row {
            visible: root.hasBattery
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.sp2

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Icons.battery(root.percent, root.charging)
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsIcon
                color: root.charging || Theme.flat && root.percent > Config.battery.warnAt ? Theme.textBright : Theme.levelColour(root.percent / 100)
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: `${Math.round(root.percent)}%`
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsSm
                color: Theme.textBright
            }
        }
    }

    // A tap, or a pull downwards like the shade on any phone. The drag handler takes
    // over from the tap once the finger has moved, so the two cannot both fire.
    MouseArea {
        anchors.fill: parent
        onClicked: root.phone.togglePanel()
    }

    DragHandler {
        id: pull
        target: null
        xAxis.enabled: false
        onActiveTranslationChanged: {
            if (active && pull.activeTranslation.y > 16)
                root.phone.panelOpen = true;
        }
    }
}
