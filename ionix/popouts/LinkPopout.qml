// The paired phones: who is connected, how charged they are, and the things to
// do with one — ring it, send it the clipboard, unpair it. Pairing a new phone
// opens the pairing dialog (osd/LinkPairOverlay), which is not anchored to the
// bar so it works before any phone, and so any bar module, exists.

import QtQuick
import qs.config
import qs.components
import qs.services

Popout {
    id: root

    panelWidth: 360

    // The device whose Unpair button has been pressed once.
    property string unpairArmed: ""

    onShouldOpenChanged: root.unpairArmed = ""

    Timer {
        interval: 4000
        running: root.unpairArmed !== ""
        onTriggered: root.unpairArmed = ""
    }

    Column {
        width: parent.width
        spacing: Theme.sp3

        // ── Header ──────────────────────────────────────────────────────────
        Item {
            width: parent.width
            height: 26

            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Phone"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsBase
                font.weight: Font.DemiBold
                color: Theme.textBright
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: Link.running ? "Ionix Link" : "Ionix Link is not running"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsXs
                color: Link.running ? Theme.muted : Theme.orange
            }
        }

        Flickable {
            width: parent.width
            height: Math.min(phoneColumn.implicitHeight, root.maxContentHeight)
            contentHeight: phoneColumn.implicitHeight
            contentWidth: width
            interactive: contentHeight > height
            clip: interactive
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: phoneColumn
                width: parent.width
                spacing: Theme.sp3

                Repeater {
                    model: Link.devices

                    delegate: Column {
                        id: phone
                        required property var modelData

                        readonly property bool connected: phone.modelData.connected === true
                        readonly property string battery: Link.batteryText(phone.modelData)

                        width: phoneColumn.width
                        spacing: Theme.sp2

                        ListRow {
                            width: parent.width
                            icon: Icons.phone
                            iconColour: phone.connected ? Theme.accentLight : Theme.muted
                            title: phone.modelData.name
                            selected: phone.connected
                            subtitle: {
                                const model = phone.modelData.model ?? "";
                                const state = phone.connected ? "Connected" : `Last seen ${Link.lastSeenText(phone.modelData.lastSeen)}`;
                                const parts = [state];
                                if (phone.battery !== "")
                                    parts.push(phone.battery);
                                if (model !== "" && model !== phone.modelData.name)
                                    parts.push(model);
                                return parts.join("  ·  ");
                            }
                        }

                        Row {
                            x: Theme.sp3
                            spacing: Theme.sp2

                            TextButton {
                                label: "Ring"
                                glyph: Icons.bell
                                enabled: phone.connected
                                onClicked: Link.ring(phone.modelData)
                            }

                            TextButton {
                                label: "Send clipboard"
                                glyph: Icons.copy
                                enabled: phone.connected
                                onClicked: Link.sendClipboard(phone.modelData)
                            }

                            TextButton {
                                label: root.unpairArmed === phone.modelData.id ? "Sure?" : "Unpair"
                                danger: true
                                onClicked: {
                                    if (root.unpairArmed === phone.modelData.id) {
                                        root.unpairArmed = "";
                                        Link.unpair(phone.modelData);
                                    } else {
                                        root.unpairArmed = phone.modelData.id;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.divider
        }

        // ── Footer ──────────────────────────────────────────────────────────
        Item {
            width: parent.width
            height: 30

            Text {
                anchors.left: parent.left
                anchors.right: addButton.left
                anchors.rightMargin: Theme.sp3
                anchors.verticalCenter: parent.verticalCenter
                text: Link.notice.text
                textFormat: Text.PlainText  // names phones, which name themselves
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsXs
                color: Link.notice.ok ? Theme.green : Theme.red
            }

            TextButton {
                id: addButton
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                label: "Pair a phone"
                glyph: Icons.plus
                onClicked: {
                    Popouts.close();
                    Link.openPairing();
                }
            }
        }
    }
}
