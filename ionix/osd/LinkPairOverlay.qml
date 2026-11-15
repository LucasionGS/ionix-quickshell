// Pairing a phone, in a dialog over the dimmed desktop. One per screen, only the
// focused one showing anything, driven entirely by services/Link.
//
// It is an overlay rather than a popout because a popout hangs off a bar
// module, and the module is hidden until a phone is paired — the very first
// pairing has nothing to hang off. The start menu's settings row, the popout's
// "Pair a phone" button and `qs ipc call link pair` all open this one.
//
// Two ways in, one view each. Scanning the QR code needs nothing from here
// once it is up. A phone with no camera asks to pair by a six-digit code
// instead: the daemon reports the request in state.json, and the code takes
// the QR code's place with Accept and Reject, because the answer must come
// from a person comparing it with what the phone shows.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.config
import qs.components
import qs.services

PanelWindow {
    id: root

    required property var modelData
    screen: root.modelData

    readonly property bool showing: Link.pairOpen && Compositor.focusedDesktopName === root.modelData.name

    readonly property bool codeView: Link.pendingCode !== null && Link.pairPhase === "waiting"
    readonly property int left: Link.pairSecondsLeft

    WlrLayershell.namespace: "ionix-link-pair"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.showing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    visible: root.showing || fadeHold.running
    focusable: root.showing
    exclusionMode: ExclusionMode.Ignore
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

    onShowingChanged: {
        if (!root.showing) {
            fadeHold.restart();
            return;
        }
        Qt.callLater(() => keys.forceActiveFocus());
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.alpha(Theme.bgDeep, 0.5)
        opacity: root.showing ? 1 : 0

        Behavior on opacity {
            NumberAnimation {
                duration: root.showing ? Theme.durSlow : Theme.durSlide
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: Link.closePairing()
    }

    Rectangle {
        id: panel
        x: (parent.width - width) / 2
        y: (parent.height - height) / 2
        width: 420
        height: body.implicitHeight + 2 * Theme.sp6
        radius: Theme.rPanel
        color: Theme.panelFill
        border.width: 1
        border.color: Theme.panelBorder
        opacity: root.showing ? 1 : 0
        scale: root.showing ? 1 : 1.03

        Behavior on opacity {
            NumberAnimation {
                duration: root.showing ? Theme.durSlow : Theme.durSlide
                easing.type: Theme.easeStandard
            }
        }
        Behavior on scale {
            NumberAnimation {
                duration: root.showing ? Theme.durSlow : Theme.durSlide
                easing.type: Theme.easeStandard
            }
        }

        // A click on the panel is not a click outside it.
        MouseArea {
            anchors.fill: parent
        }

        Item {
            id: keys
            focus: true
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    Link.closePairing();
                    event.accepted = true;
                }
            }
        }

        Column {
            id: body
            x: Theme.sp6
            y: Theme.sp6
            width: parent.width - 2 * Theme.sp6
            spacing: Theme.sp4

            // ── Header ──────────────────────────────────────────────────────
            Item {
                width: parent.width
                height: 30

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.codeView ? "Pair with a code" : "Pair a phone"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsXl
                    font.weight: Font.DemiBold
                    color: Theme.textBright
                }

                IconButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 30
                    height: 30
                    horizontalPadding: 0
                    icon: Icons.close
                    colour: Theme.muted
                    tooltip: "Close"
                    onClicked: Link.closePairing()
                }
            }

            // ── Opening the window ──────────────────────────────────────────
            Text {
                width: parent.width
                visible: Link.pairPhase === "connecting"
                horizontalAlignment: Text.AlignHCenter
                text: "Opening a pairing window…"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsBase
                color: Theme.muted
            }

            // ── QR code ─────────────────────────────────────────────────────
            Column {
                width: parent.width
                spacing: Theme.sp4
                visible: Link.pairPhase === "waiting" && !root.codeView

                // The plate stays white whatever the theme: a code scans as dark
                // modules on a light ground, and a dark theme inverts it.
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 232
                    height: 232
                    radius: Theme.rSm
                    color: "#ffffff"

                    Image {
                        anchors.fill: parent
                        anchors.margins: Theme.sp2
                        source: Link.qrSource
                        fillMode: Image.PreserveAspectFit
                        smooth: false
                        cache: false
                        visible: Link.qrSource !== ""
                    }

                    Text {
                        anchors.fill: parent
                        anchors.margins: Theme.sp4
                        visible: Link.qrSource === ""
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: Text.WordWrap
                        text: Link.qrMissing ? "qrencode is not installed, so there is no code to scan. Enter the link below in the app." : "Drawing the code…"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fsSm
                        color: "#333333"
                    }
                }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: "Open Ionix Link on your phone and scan this code. Without a camera, choose “Pair with a code” in the app."
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsSm
                    color: Theme.text
                }

                // The link, selectable, for a phone that pastes instead of scanning.
                Rectangle {
                    width: parent.width
                    height: linkText.implicitHeight + Theme.sp3 * 2
                    radius: Theme.rSm
                    color: Theme.fieldFill
                    border.width: 1
                    border.color: Theme.controlStroke

                    TextEdit {
                        id: linkText
                        x: Theme.sp3
                        y: Theme.sp3
                        width: parent.width - 2 * Theme.sp3
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.WrapAnywhere
                        text: Link.pairUri
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fsXs
                        color: Theme.muted
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.onAccent
                    }
                }

                Item {
                    width: parent.width
                    height: 28

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: `Expires in ${Math.floor(root.left / 60)}:${String(root.left % 60).padStart(2, "0")}`
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fsSm
                        color: root.left <= 20 ? Theme.orange : Theme.muted
                    }

                    TextButton {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        label: "Copy link"
                        glyph: Icons.copy
                        onClicked: Quickshell.execDetached(["sh", "-c", "command -v wl-copy >/dev/null 2>&1 && printf %s \"$1\" | wl-copy", "_", Link.pairUri])
                    }
                }
            }

            // ── A phone asking to pair by code ──────────────────────────────
            Column {
                width: parent.width
                spacing: Theme.sp4
                visible: root.codeView

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: Link.formatCode(Link.pendingCode?.code)
                    font.family: Theme.fontMono
                    font.pixelSize: 40
                    font.weight: Font.DemiBold
                    color: Theme.textBright
                }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: `${Link.pendingCode?.name ?? "A phone"}${(Link.pendingCode?.model ?? "") !== "" ? ` (${Link.pendingCode.model})` : ""} wants to pair. Accept only if it shows the same code.`
                    // The name and model come from an unpaired phone on the network: plain text, so they can never
                    // restyle or replace the warning this dialog exists to show.
                    textFormat: Text.PlainText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsSm
                    color: Theme.text
                }

                Text {
                    width: parent.width
                    visible: (Link.pendingCode?.replaces ?? "") !== ""
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: `This replaces the paired phone “${Link.pendingCode?.replaces ?? ""}”.`
                    textFormat: Text.PlainText
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsSm
                    color: Theme.orange
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: Theme.sp3

                    TextButton {
                        label: "Reject"
                        danger: true
                        onClicked: Link.respond(false)
                    }

                    TextButton {
                        label: "Accept"
                        glyph: Icons.check
                        primary: true
                        onClicked: Link.respond(true)
                    }
                }
            }

            // ── Done ────────────────────────────────────────────────────────
            Column {
                width: parent.width
                spacing: Theme.sp4
                visible: Link.pairPhase === "paired"

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: Icons.check
                    font.family: Theme.fontFamily
                    font.pixelSize: 48
                    color: Theme.green
                }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: `Paired with ${Link.pairedName}`
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsXl
                    color: Theme.textBright
                }

                TextButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    label: "Done"
                    primary: true
                    onClicked: Link.closePairing()
                }
            }

            // ── It ended, or never started ──────────────────────────────────
            Column {
                width: parent.width
                spacing: Theme.sp4
                visible: Link.pairPhase === "expired" || Link.pairPhase === "replaced" || Link.pairPhase === "error"

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: {
                        if (Link.pairPhase === "expired")
                            return "The code expired before a phone used it.";
                        if (Link.pairPhase === "replaced")
                            return "Another pairing was started, so this code no longer works.";
                        return Link.pairError;
                    }
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsBase
                    color: Link.pairPhase === "error" ? Theme.red : Theme.text
                }

                TextButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    label: Link.pairPhase === "error" ? "Try again" : "New code"
                    glyph: Icons.refresh
                    primary: true
                    onClicked: Link.startPairing()
                }
            }

            // The answer to Accept and Reject, and to nothing else here.
            Text {
                width: parent.width
                visible: Link.notice.text !== ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: Link.notice.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsXs
                color: Link.notice.ok ? Theme.green : Theme.red
            }
        }
    }
}
