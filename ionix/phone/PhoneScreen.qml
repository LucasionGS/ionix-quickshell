// The phone layout of one monitor: a status strip, a navigation bar, and one surface
// that holds the home screen, the overview and the status panel.
//
// Instantiated by shell.qml for every monitor Ionix Link made for a phone
// (Config.isPhoneScreen), which are the only monitors without a bar. It owns the
// monitor's state so that the buttons and `qs ipc call phone ...` do exactly the same.
//
// What is on screen is derived rather than stored where it can be:
//   - the app is showing when its workspace has a window and nothing was asked for;
//   - the home screen shows when asked for, and whenever the workspace is empty;
//   - the overview shows when asked for and there is a window anywhere on the monitor;
//   - the status panel sits above whichever of those it is.
//
// Back, in order, does the first of these that applies:
//   1. closes the status panel;
//   2. closes the overview, back to what was under it;
//   3. on the home screen, clears a search, else hides the home screen to reveal the app;
//   4. otherwise sends Escape to the window showing on this monitor, and only to that one.
// So Back never leaves the shell for something it did not open, and when the shell has
// nothing to close it behaves like the key on a keyboard would, which is the nearest thing
// a desktop app has to "back" (closes its dialog, menu or search). On an empty home
// screen there is nothing underneath, so it does nothing.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import qs.services

Scope {
    id: root

    required property var modelData

    readonly property string name: root.modelData.name
    readonly property var monitor: Hyprland.monitorFor(root.modelData)
    // 0 until Hyprland has said which workspace the new monitor is showing.
    readonly property int workspaceId: root.monitor?.activeWorkspace?.id ?? 0

    // What the finger can reach: the workspace in view, and every workspace on the monitor.
    readonly property var windows: Windows.toplevels.filter(t => t.monitor?.name === root.name && t.workspace?.id === root.workspaceId)
    readonly property var allWindows: Windows.forScreen(root.modelData)
    // The window Back's Escape goes to: the one holding focus if it is here, else the
    // newest, which on a monitor where every window fills the screen is the one on top.
    readonly property var topWindow: root.windows.find(t => t.activated) ?? root.windows[root.windows.length - 1] ?? null

    // "" is the app, "home" and "overview" are what was asked for.
    property string view: ""
    property bool panelOpen: false
    property string query: ""
    // The search field has the keyboard, which is what Back undoes before it hides the home screen.
    property bool searching: false
    // An app was just opened from the home screen and has not appeared yet.
    property bool launching: false
    // Whether the surface asks the compositor for the keyboard, see PhoneSurface.
    readonly property bool wantsKeyboard: root.shown === "home" && !root.launching

    readonly property string shown: {
        if (root.view === "overview" && root.allWindows.length > 0)
            return "overview";
        if (root.view === "home" || root.windows.length === 0)
            return "home";
        return "";
    }

    onShownChanged: {
        if (root.shown !== "home") {
            root.query = "";
            root.searching = false;
            root.launching = false;
        }
    }

    // An app that never shows (or opens on another monitor) must not leave the home
    // screen without a keyboard for good.
    Timer {
        id: launchGrace
        interval: 8000
        onTriggered: root.launching = false
    }

    function openHome() {
        root.panelOpen = false;
        root.view = "home";
        return "home";
    }

    function toggleOverview() {
        root.panelOpen = false;
        root.view = root.shown === "overview" ? "" : "overview";
        return root.view === "" ? "closed overview" : "overview";
    }

    function togglePanel() {
        root.panelOpen = !root.panelOpen;
    }

    function back() {
        if (root.panelOpen) {
            root.panelOpen = false;
            return "closed panel";
        }
        if (root.shown === "overview") {
            root.view = "";
            return "closed overview";
        }
        if (root.shown === "home") {
            if (root.searching || root.query !== "") {
                root.query = "";
                root.searching = false;
                return "cleared search";
            }
            if (root.windows.length > 0) {
                root.view = "";
                return "closed home";
            }
            return "nothing to go back to";
        }
        if (!root.topWindow)
            return "nothing to go back to";
        Compositor.sendKey(root.topWindow, "Escape");
        return "sent escape";
    }

    // Opens the app on this monitor: the rule is what keeps it from landing on whichever
    // monitor holds the focus.
    function launch(entry) {
        if (!entry)
            return;
        root.launching = true;
        launchGrace.restart();
        Apps.launch(entry, root.workspaceId > 0 ? root.workspaceId : undefined);
        root.view = "";
        root.query = "";
        root.searching = false;
    }

    function openWindow(toplevel) {
        Windows.activate(toplevel);
        root.view = "";
    }

    Component.onCompleted: Phone.register(root)
    Component.onDestruction: Phone.unregister(root)

    PhoneStrip {
        phone: root
    }

    PhoneNav {
        phone: root
    }

    PhoneSurface {
        phone: root
    }
}
