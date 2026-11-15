// The navigation bar along the bottom of a phone's screen: Back, Home and Overview.
//
// Each button is a third of the width and as tall as the bar, so a thumb cannot miss it
// whatever the glyph's size. They do what `qs -c ionix ipc call phone ...` does, which is
// the same controller methods; PhoneScreen says what Back means.

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

PanelWindow {
    id: root

    required property var phone
    screen: root.phone.modelData

    WlrLayershell.namespace: "ionix-phone-nav"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        bottom: true
        left: true
        right: true
    }

    implicitHeight: Config.phone.navHeight
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: Config.phone.navHeight
    color: "transparent"

    Rectangle {
        anchors.fill: parent
        color: Theme.barFill

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.divider
        }
    }

    Row {
        anchors.fill: parent

        NavButton {
            glyph: Icons.chevronLeft
            onClicked: root.phone.back()
        }

        NavButton {
            glyph: Icons.home
            active: root.phone.shown === "home"
            onClicked: root.phone.openHome()
        }

        NavButton {
            glyph: Icons.overview
            active: root.phone.shown === "overview"
            onClicked: root.phone.toggleOverview()
        }
    }

    // One touch target. The highlight is a pill inside it, so what lights up is smaller
    // than what answers.
    component NavButton: Item {
        id: button

        property string glyph: ""
        property bool active: false

        signal clicked

        width: parent.width / 3
        height: parent.height

        Rectangle {
            anchors.centerIn: parent
            width: Math.min(button.width - Theme.sp4, 88)
            height: Math.min(button.height - Theme.sp3, 36)
            radius: Theme.rRound
            color: touch.pressed ? Theme.subtleHover : (button.active ? Theme.subtlePressed : "transparent")
            border.width: button.active && Theme.flat ? 1 : 0
            border.color: Theme.controlStroke

            Behavior on color {
                ColorAnimation {
                    duration: Theme.durFast
                }
            }
        }

        Text {
            anchors.centerIn: parent
            text: button.glyph
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fsTitle
            color: button.active || touch.pressed ? Theme.textBright : Theme.text
        }

        MouseArea {
            id: touch
            anchors.fill: parent
            onClicked: button.clicked()
        }
    }
}
