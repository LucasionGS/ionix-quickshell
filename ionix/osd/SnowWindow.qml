// Snow on the desktop: components/Snowfall.qml on a full-screen layer surface between
// the wallpaper and the windows, so it falls on the desktop and in the gaps and never
// over anything you are working in. One per screen, created only while snow.enabled
// and snow.desktop are on.
//
// The namespace is deliberately not `ionix-*`: hyprland.lua blurs every `ionix-.*`
// layer, and a blur re-run under a few hundred moving flakes every frame would cost
// more than the snow itself.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.components
import qs.config

PanelWindow {
    id: root

    required property var modelData
    screen: root.modelData

    WlrLayershell.namespace: "snowfall"
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    focusable: false
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    // Every click goes through to the desktop underneath.
    mask: Region {}

    // Nothing of this shows past a fullscreen window, so it stops drawing behind one.
    readonly property var monitor: Hyprland.monitorFor(root.screen)
    readonly property bool covered: root.monitor?.activeWorkspace?.hasFullscreen ?? false

    Snowfall {
        anchors.fill: parent
        running: !root.covered
    }
}
