// A small labelled button, for the actions in a panel's body (Ring, Accept,
// Cancel). `primary` fills it with the accent for the one action a view is
// really about; `danger` tints the label for the destructive one.

import QtQuick
import qs.config

Rectangle {
    id: root

    property string label: ""
    property string glyph: ""
    property bool primary: false
    property bool danger: false

    readonly property bool hovered: mouse.containsMouse

    signal clicked

    implicitWidth: row.implicitWidth + Theme.sp5 * 2
    implicitHeight: 28
    radius: Theme.rSm
    opacity: root.enabled ? 1 : 0.45
    color: {
        if (root.primary)
            return mouse.pressed ? Theme.accent : (root.hovered ? Theme.accentBright : Theme.accent);
        return mouse.pressed ? Theme.subtlePressed : (root.hovered ? Theme.subtleHover : Theme.controlFill);
    }
    border.width: root.primary ? 0 : 1
    border.color: Theme.controlStroke

    Behavior on color {
        ColorAnimation {
            duration: Theme.durFast
        }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.sp2

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: root.glyph !== ""
            text: root.glyph
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fsBase
            color: root.primary ? Theme.onAccent : (root.danger ? Theme.red : Theme.accentLight)
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fsSm
            font.weight: Font.Medium
            color: root.primary ? Theme.onAccent : (root.danger ? Theme.red : Theme.textBright)
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
