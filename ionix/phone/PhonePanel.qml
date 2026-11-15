// The phone's status panel: quick toggles, the brightness and volume sliders, and the
// notifications, in one column you flick through. Opened from the status strip.
//
// This is QuickSettings and NotificationCentre made for a finger rather than a pointer:
// those are popouts anchored to a bar item and sized for one, so what is reused is what
// they are made of, the services behind every control, the NotificationCard, the slider
// and the tile colours. The tiles are 56px tall, the sliders have a full-height touch
// area, and the whole thing is one Flickable, so there is nothing to hover and nothing
// that scrolls separately inside something else that scrolls.

import QtQuick
import Quickshell.Bluetooth
import Quickshell.Networking
import qs.components
import qs.config
import qs.services

Item {
    id: root

    required property var phone

    readonly property int pad: Theme.sp5
    readonly property int gap: Theme.sp3
    readonly property int columns: root.width >= 700 ? 4 : 2
    readonly property int tileWidth: Math.floor((root.width - root.pad * 2 - root.gap * (root.columns - 1)) / root.columns)
    readonly property var adapter: Bluetooth.defaultAdapter

    Rectangle {
        anchors.fill: parent
        color: Theme.panelFill
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight + root.pad * 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: column
            x: root.pad
            y: root.pad
            width: root.width - root.pad * 2
            spacing: Theme.sp5

            Text {
                text: Qt.formatDate(new Date(), "dddd d MMMM")
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsTitle
                font.weight: Font.DemiBold
                color: Theme.textBright
            }

            // ── Toggles ─────────────────────────────────────────────────────
            Flow {
                width: parent.width
                spacing: root.gap

                Tile {
                    glyph: Networking.wifiEnabled ? Icons.wifi(1) : Icons.wifiOff
                    label: "Wi-Fi"
                    on: Networking.wifiEnabled
                    onToggled: Networking.wifiEnabled = !Networking.wifiEnabled
                }

                Tile {
                    visible: Config.bluetooth.enabled && !!root.adapter
                    glyph: Icons.bluetooth(root.adapter?.enabled ?? false, 0)
                    label: "Bluetooth"
                    on: root.adapter?.enabled ?? false
                    onToggled: root.adapter.enabled = !root.adapter.enabled
                }

                Tile {
                    glyph: Notifications.dnd ? Icons.bellDnd : Icons.bell
                    label: "Do not disturb"
                    on: Notifications.dnd
                    onToggled: Notifications.toggleDnd()
                }

                Tile {
                    glyph: Icons.volume(Audio.volume, Audio.muted, Audio.portType)
                    label: Audio.muted ? "Muted" : "Sound"
                    on: !Audio.muted
                    onToggled: Audio.toggleMute()
                }
            }

            // ── Sliders ─────────────────────────────────────────────────────
            Row {
                width: parent.width
                height: 48
                spacing: Theme.sp4
                visible: Brightness.available

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    horizontalAlignment: Text.AlignHCenter
                    text: Icons.brightness
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsIconLg
                    color: Theme.textBright
                }

                StyledSlider {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 28 - Theme.sp4
                    height: parent.height
                    value: Brightness.value
                    onMoved: value => Brightness.set(value)
                }
            }

            Row {
                width: parent.width
                height: 48
                spacing: Theme.sp4

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    horizontalAlignment: Text.AlignHCenter
                    text: Icons.volume(Audio.volume, Audio.muted, Audio.portType)
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsIconLg
                    color: Theme.textBright
                }

                StyledSlider {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 28 - Theme.sp4
                    height: parent.height
                    value: Audio.volume / Math.max(0.01, Audio.maxVolume)
                    onMoved: value => Audio.setVolume(value * Audio.maxVolume)
                }
            }

            // ── Notifications ───────────────────────────────────────────────
            Item {
                width: parent.width
                height: 48

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Notifications.count > 0 ? `Notifications · ${Notifications.count}` : "Notifications"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsXl
                    font.weight: Font.DemiBold
                    color: Theme.textBright
                }

                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Notifications.count > 0
                    width: clearLabel.implicitWidth + Theme.sp6 * 2
                    height: 40
                    radius: Theme.rRound
                    color: clearTouch.pressed ? Theme.subtleHover : Theme.controlFill
                    border.width: 1
                    border.color: Theme.controlStroke

                    Text {
                        id: clearLabel
                        anchors.centerIn: parent
                        text: "Clear all"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fsBase
                        color: Theme.textBright
                    }

                    MouseArea {
                        id: clearTouch
                        anchors.fill: parent
                        onClicked: Notifications.clearAll()
                    }
                }
            }

            Text {
                visible: Notifications.count === 0
                text: "No notifications"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsBase
                color: Theme.muted
            }

            Column {
                width: parent.width
                spacing: Theme.sp3

                Repeater {
                    model: Notifications.list

                    // The card's own close button is small for a finger, so a card also
                    // goes when it is flicked sideways far enough.
                    delegate: NotificationCard {
                        id: card

                        required property var modelData

                        property real swipe: 0

                        width: parent.width
                        x: card.swipe
                        opacity: 1 - Math.min(1, Math.abs(card.swipe) / card.width)
                        notification: modelData
                        bodyLines: 4

                        DragHandler {
                            target: null
                            yAxis.enabled: false
                            onActiveTranslationChanged: {
                                if (active)
                                    card.swipe = activeTranslation.x;
                            }
                            onActiveChanged: {
                                if (active)
                                    return;
                                if (Math.abs(card.swipe) > card.width * 0.35)
                                    Notifications.dismiss(card.notification);
                                card.swipe = 0;
                            }
                        }
                    }
                }
            }
        }
    }

    // One toggle: the glyph and its name side by side, accent-filled while on. Tall
    // enough for a thumb, and the whole rectangle answers.
    component Tile: Rectangle {
        id: tile

        property string glyph: ""
        property string label: ""
        property bool on: false

        signal toggled

        width: root.tileWidth
        height: 56
        radius: Theme.rPill
        color: tile.on ? (touch.pressed ? Theme.alpha(Theme.accentBright, 0.8) : Theme.accentBright) : (touch.pressed ? Theme.subtleHover : Theme.controlFill)
        border.width: tile.on ? 0 : 1
        border.color: Theme.controlStroke

        Row {
            anchors.left: parent.left
            anchors.leftMargin: Theme.sp4
            anchors.right: parent.right
            anchors.rightMargin: Theme.sp3
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.sp3

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: tile.glyph
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsIconLg
                color: tile.on ? Theme.onAccent : Theme.textBright
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Theme.fsIconLg - Theme.sp3
                text: tile.label
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsBase
                color: tile.on ? Theme.onAccent : Theme.textBright
            }
        }

        MouseArea {
            id: touch
            anchors.fill: parent
            onClicked: tile.toggled()
        }
    }
}
