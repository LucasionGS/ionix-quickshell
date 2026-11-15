// The phone's home screen: a search field over every installed app as large tiles.
//
// The tiles are a GridView, so a flick scrolls and only the ones in view exist, and the
// column count follows the width: a 400px cover gets 3, a 600px portrait 5, a landscape
// 1100px 10, with the icon sized to the tile. Tapping a tile opens the app on this
// phone's monitor (PhoneScreen.launch). Typing filters at once and Enter opens the first
// match, the way the all-apps overlay does, with the same ranking.
//
// Nothing here depends on hover, and the search field only takes the keyboard once it has
// been tapped (PhoneScreen.searching).

import QtQuick
import Quickshell.Widgets
import qs.config
import qs.services

Item {
    id: root

    required property var phone

    readonly property int pad: Theme.sp5
    readonly property int fieldHeight: 48
    readonly property int columns: Math.max(3, Math.floor(root.width / Config.phone.tileWidth))
    readonly property int cellWidth: Math.floor(root.width / root.columns)
    readonly property int iconSize: Math.max(40, Math.min(72, Math.round(root.cellWidth * 0.56)))
    readonly property int cellHeight: root.iconSize + Theme.sp7 + Theme.sp5

    readonly property var apps: {
        const q = root.phone.query.trim();
        if (q === "")
            return Apps.list;
        return Apps.list.map(entry => ({
                    entry,
                    score: Apps.score(entry, q)
                })).filter(row => row.score > 0).sort((a, b) => b.score - a.score).map(row => row.entry);
    }

    // ── Search ──────────────────────────────────────────────────────────────
    Rectangle {
        id: searchBox
        x: root.pad
        y: root.pad
        width: root.width - root.pad * 2
        height: root.fieldHeight
        radius: Theme.rPill
        color: Theme.fieldFill
        border.width: 1
        border.color: root.phone.searching ? Theme.accentBright : Theme.controlStroke

        Text {
            id: magnifier
            x: Theme.sp4
            anchors.verticalCenter: parent.verticalCenter
            text: Icons.search
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fsIconLg
            color: Theme.muted
        }

        Text {
            anchors.left: magnifier.right
            anchors.leftMargin: Theme.sp3
            anchors.verticalCenter: parent.verticalCenter
            visible: root.phone.query === ""
            text: "Search apps"
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fsXl
            color: Theme.muted
        }

        TextInput {
            id: field
            anchors.left: magnifier.right
            anchors.leftMargin: Theme.sp3
            anchors.right: clear.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.phone.query
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fsXl
            color: Theme.textBright
            selectionColor: Theme.accent
            clip: true
            onTextEdited: root.phone.query = text
            onActiveFocusChanged: {
                if (!activeFocus)
                    root.phone.searching = false;
            }

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape)
                    root.phone.back();
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                    root.phone.launch(root.apps[0]);
                else
                    return;
                event.accepted = true;
            }
        }

        // Taps anywhere in the box that the clear button does not cover.
        MouseArea {
            anchors.fill: parent
            anchors.rightMargin: clear.width
            onClicked: {
                root.phone.searching = true;
                field.forceActiveFocus();
            }
        }

        Item {
            id: clear
            anchors.right: parent.right
            width: root.phone.query !== "" ? root.fieldHeight : Theme.sp4
            height: parent.height

            Text {
                anchors.centerIn: parent
                visible: root.phone.query !== ""
                text: Icons.close
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsIcon
                color: Theme.textBright
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.phone.query !== ""
                onClicked: root.phone.query = ""
            }
        }
    }

    // Leaving the field by flicking the list puts the keyboard back where it was.
    onVisibleChanged: {
        if (!visible)
            field.focus = false;
    }

    // ── Apps ────────────────────────────────────────────────────────────────
    GridView {
        id: grid
        anchors.top: searchBox.bottom
        anchors.topMargin: root.pad
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        cellWidth: root.cellWidth
        cellHeight: root.cellHeight
        clip: true
        model: root.apps
        boundsBehavior: Flickable.StopAtBounds

        onMovementStarted: {
            // A flick means the finger is looking for an app, not typing.
            field.focus = false;
            root.phone.searching = false;
        }

        delegate: Item {
            id: tile

            required property var modelData

            readonly property string iconSource: Apps.iconSource(tile.modelData)

            width: grid.cellWidth
            height: grid.cellHeight

            Rectangle {
                x: (parent.width - width) / 2
                y: Theme.sp2
                width: Math.min(tile.width - Theme.sp3, root.iconSize + Theme.sp6)
                height: tile.height - Theme.sp3
                radius: Theme.rPanel
                color: touch.pressed ? Theme.subtleHover : "transparent"
            }

            IconImage {
                x: (parent.width - width) / 2
                y: Theme.sp5
                width: root.iconSize
                height: root.iconSize
                visible: tile.iconSource !== ""
                source: tile.iconSource
                asynchronous: true
                scale: touch.pressed ? 0.92 : 1

                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.durFast
                    }
                }
            }

            // First letter when the app has no themed icon.
            Rectangle {
                x: (parent.width - width) / 2
                y: Theme.sp5
                width: root.iconSize
                height: root.iconSize
                visible: tile.iconSource === ""
                radius: Theme.rPanel
                color: Theme.controlFill
                scale: touch.pressed ? 0.92 : 1

                Text {
                    anchors.centerIn: parent
                    text: (tile.modelData.name ?? "?").charAt(0).toUpperCase()
                    font.family: Theme.fontFamily
                    font.pixelSize: root.iconSize / 2
                    font.weight: Font.DemiBold
                    color: Theme.textBright
                }
            }

            Text {
                x: Theme.sp2
                y: Theme.sp5 + root.iconSize + Theme.sp3
                width: parent.width - Theme.sp2 * 2
                horizontalAlignment: Text.AlignHCenter
                text: tile.modelData.name ?? ""
                elide: Text.ElideRight
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsBase
                color: Theme.textBright
            }

            MouseArea {
                id: touch
                anchors.fill: parent
                onClicked: root.phone.launch(tile.modelData)
            }
        }
    }

    // A sibling of the grid, since a child of a Flickable lands in its content.
    Text {
        anchors.centerIn: grid
        visible: root.apps.length === 0
        text: `No apps match “${root.phone.query}”`
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fsXl
        color: Theme.textBright
    }
}
