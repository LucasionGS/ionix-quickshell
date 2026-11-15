// The one window between a phone's status strip and navigation bar that holds the home
// screen, the overview and the status panel.
//
// A single surface rather than one per view: they have to stack in a fixed order (the
// panel over the overview over the home screen) and Wayland only gives that order
// between layer surfaces by when they were mapped. It stays unmapped while the app is
// showing, so nothing is in the way of the window underneath. It is anchored to every
// edge with no exclusive zone of its own, which makes the compositor fit it between the
// strip's and the bar's zones, and so follow the monitor as it is resized or folded.
//
// The keyboard is asked for (OnDemand, so a tap anywhere on the surface gets it) for as long
// as the home screen is up, because that is when the search field may be tapped, and a
// request that only starts once the field is tapped comes too late: Hyprland decides at the
// tap whether the layer takes the keyboard. Held past a launch, though, the layer's focus
// makes the app that maps meanwhile open unfocused (see ShellFocus), so PhoneScreen drops
// the request the moment an app is launched.

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.services

PanelWindow {
    id: root

    required property var phone
    screen: root.phone.modelData

    readonly property bool up: root.phone.shown !== "" || root.phone.panelOpen

    WlrLayershell.namespace: "ionix-phone"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: root.phone.wantsKeyboard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    visible: root.up || fadeHold.running
    focusable: root.phone.wantsKeyboard
    exclusionMode: ExclusionMode.Normal
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    Timer {
        id: fadeHold
        interval: Theme.durSlide
    }

    onUpChanged: {
        if (!root.up)
            fadeHold.restart();
    }

    // Tinted with the deep background rather than solid, so the wallpaper or the app
    // underneath still shows a little (the glass convention), and blurred where the
    // compositor's rule for ionix-* surfaces says so. The views fade out under the status
    // panel rather than showing through its glass, which a flat theme makes very thin.
    Rectangle {
        anchors.fill: parent
        color: Theme.alpha(Theme.bgDeep, 0.95)
        opacity: root.up ? 1 : 0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durSlide
            }
        }
    }

    PhoneHome {
        anchors.fill: parent
        phone: root.phone
        opacity: root.phone.shown === "home" && !root.phone.panelOpen ? 1 : 0
        enabled: root.phone.shown === "home" && !root.phone.panelOpen
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durSlide
            }
        }
    }

    PhoneOverview {
        anchors.fill: parent
        phone: root.phone
        opacity: root.phone.shown === "overview" && !root.phone.panelOpen ? 1 : 0
        enabled: root.phone.shown === "overview" && !root.phone.panelOpen
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durSlide
            }
        }
    }

    PhonePanel {
        anchors.fill: parent
        phone: root.phone
        opacity: root.phone.panelOpen ? 1 : 0
        enabled: root.phone.panelOpen
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durSlide
            }
        }
    }
}
