pragma Singleton

// Ionix Link — the shell's side of the phone companion.
//
// The `ionix-link` daemon (a systemd user unit on Ionix) does everything: it
// talks to the phone, keeps the pairings and writes what it knows to
// $XDG_STATE_HOME/ionix/link/state.json on every change. This service reads
// that file and drives the daemon the way a terminal would, so the shell never
// holds a key or speaks the phone protocol:
//
//   · state comes from the watched state.json. The directory may not exist
//     until the daemon's first write, and a watch on a missing path is not
//     something to rely on, so a slow timer re-reads until the file is there.
//     A daemon that crashed leaves "running": true behind; its pid is probed
//     through /proc on the same timer, which is what `alive` is.
//   · ring, send-clipboard, unpair and answering a code request run the CLI
//     (it already knows how to read the clipboard and how to bind an answer to
//     the code it is shown), and report their outcome in `notice`.
//   · pairing keeps one connection to the control socket open. `pair` with
//     `wait` answers with the link and then streams a single final event, and
//     the daemon ends the pairing window when that connection closes — so
//     closing the dialog is just closing the socket. A phone that pairs with
//     the six-digit code instead shows up in state.json's `pairing`, which is
//     what `pendingCode` reads.
//
// Like Projects, everything gates on `available`: the shell's AUR package also
// runs off Ionix, where there is no ionix-link and the feature simply is not
// there. IONIX_LINK_STATE_DIR and IONIX_LINK_SOCKET are the daemon's own
// overrides and are honoured so a scratch daemon can be pointed at.

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Singleton {
    id: root

    readonly property string bin: Config.link.bin
    property bool installed: false
    readonly property bool available: root.installed && Config.link.enabled

    readonly property string stateDir: {
        const override = Quickshell.env("IONIX_LINK_STATE_DIR");
        if (override && override !== "")
            return override;
        const xdg = Quickshell.env("XDG_STATE_HOME");
        const base = (xdg && xdg !== "") ? xdg : Quickshell.env("HOME") + "/.local/state";
        return `${base}/ionix/link`;
    }
    readonly property string runtimeDir: {
        const dir = Quickshell.env("XDG_RUNTIME_DIR");
        return (dir && dir !== "") ? dir : "/tmp";
    }
    readonly property string socketPath: {
        const override = Quickshell.env("IONIX_LINK_SOCKET");
        return (override && override !== "") ? override : `${root.runtimeDir}/ionix-link.sock`;
    }

    // ── State (state.json, PROTOCOL §10) ────────────────────────────────────

    property var state: ({})
    // Whether the pid in state.json is still a running process.
    property bool alive: false

    readonly property bool running: root.state.running === true && root.alive
    readonly property string hostName: root.state.hostName ?? ""

    // Every paired phone, daemon running or not. When it is not, nothing is
    // connected, whatever the file last said.
    readonly property var devices: (root.state.devices ?? []).map(d => Object.assign({}, d, {
            connected: root.running && d.connected === true
        }))
    readonly property bool hasPaired: root.devices.length > 0
    readonly property var connectedDevices: root.devices.filter(d => d.connected)
    readonly property bool connected: root.connectedDevices.length > 0
    // The phone the bar speaks for: the first one that is connected.
    readonly property var primary: root.connectedDevices.length > 0 ? root.connectedDevices[0] : null

    // The open pairing window, or null: { mode: "qr", expires } or
    // { mode: "code", expires, name, model, code, replaces? }.
    readonly property var pairing: root.running ? (root.state.pairing ?? null) : null
    // A phone that asked to pair by code and waits for Accept or Reject.
    readonly property var pendingCode: (root.pairing && root.pairing.mode === "code") ? root.pairing : null

    // "931221" → "931 221".
    function formatCode(code) {
        const c = String(code ?? "");
        return c.length === 6 ? `${c.slice(0, 3)} ${c.slice(3)}` : c;
    }

    function batteryText(device) {
        const b = device?.battery;
        if (!b || typeof b.level !== "number")
            return "";
        return `${Math.round(b.level)}%${b.charging ? " charging" : ""}`;
    }

    function lastSeenText(ms) {
        if (typeof ms !== "number" || ms <= 0)
            return "never connected";
        const s = Math.max(0, Math.floor((Date.now() - ms) / 1000));
        if (s < 60)
            return "just now";
        if (s < 3600)
            return `${Math.floor(s / 60)} min ago`;
        if (s < 86400)
            return `${Math.floor(s / 3600)} h ago`;
        return `${Math.floor(s / 86400)} days ago`;
    }

    // ── Actions on a phone ──────────────────────────────────────────────────

    // The outcome of the last action, for the popout's footer: { ok, text }.
    // Empty text means nothing to say.
    property var notice: ({
            ok: true,
            text: ""
        })

    function say(ok, text) {
        root.notice = {
            ok: ok,
            text: text
        };
        noticeTimer.restart();
    }

    function ring(device) {
        root.run(["ring", device.id], `Ringing ${device.name}`, `${device.name} could not ring`);
    }

    // The desktop's current clipboard text; the CLI reads it with wl-paste.
    function sendClipboard(device) {
        root.run(["send-clipboard", device.id], `Clipboard sent to ${device.name}`, `Could not send the clipboard to ${device.name}`);
    }

    function unpair(device) {
        root.run(["unpair", device.id, "--yes"], `Unpaired ${device.name}`, `Could not unpair ${device.name}`);
    }

    // Answer a phone that is showing a six-digit code.
    function respond(accept) {
        root.run(["pair", accept ? "accept" : "reject", "--yes"], accept ? "Phone paired" : "Pairing rejected", "No phone is waiting for an answer");
    }

    function run(args, okText, failText) {
        if (!root.available)
            return;
        actionFactory.createObject(root, {
            command: [root.bin].concat(args),
            okText: okText,
            failText: failText
        });
    }

    Component {
        id: actionFactory

        Process {
            id: action
            property string okText: ""
            property string failText: ""
            running: true

            // The CLI's own sentence says why ("... is not connected"); it is
            // short and meant for people, so show it rather than a bare failure.
            stderr: StdioCollector {
                id: errors
            }

            onExited: code => {
                const why = errors.text.trim().split("\n")[0] ?? "";
                root.say(code === 0, code === 0 ? action.okText : (why !== "" ? why : action.failText));
                action.destroy();
            }
        }
    }

    Timer {
        id: noticeTimer
        interval: 5000
        onTriggered: root.notice = {
            ok: true,
            text: ""
        }
    }

    // ── Pairing ─────────────────────────────────────────────────────────────

    // Whether the pairing dialog is up (osd/LinkPairOverlay). Opening it opens
    // the pairing window; closing it closes the window again.
    property bool pairOpen: false
    // idle | connecting | waiting | paired | expired | replaced | error
    property string pairPhase: "idle"
    property string pairUri: ""
    property real pairExpires: 0
    property string pairedName: ""
    property string pairError: ""
    // The QR code as a file url, "" until qrencode has drawn it.
    property string qrSource: ""
    property bool qrMissing: false
    property int _qrCount: 0
    property string _qrPending: ""
    property real now: Date.now()

    readonly property int pairSecondsLeft: Math.max(0, Math.round((root.pairExpires - root.now) / 1000))

    function openPairing() {
        if (!root.available)
            return;
        root.pairOpen = true;
        root.startPairing();
    }

    function closePairing() {
        root.pairOpen = false;
        root.cancelPairing();
    }

    function togglePairing() {
        if (root.pairOpen)
            root.closePairing();
        else
            root.openPairing();
    }

    function startPairing() {
        if (!root.available)
            return;
        root.cancelPairing();
        root.pairPhase = "connecting";
        root.pairError = "";
        root.pairedName = "";
        root.now = Date.now();
        pairSocket.connected = true;
    }

    // Closing the connection is what ends the daemon's pairing window.
    function cancelPairing() {
        pairSocket.connected = false;
        root.pairPhase = "idle";
        root.pairUri = "";
        root.pairExpires = 0;
        root.dropQr();
    }

    function failPairing(text) {
        pairSocket.connected = false;
        root.pairPhase = "error";
        root.pairError = text;
        root.dropQr();
    }

    function dropQr() {
        if (root.qrSource !== "")
            Quickshell.execDetached(["rm", "-f", "--", root.qrSource.replace("file://", "")]);
        root.qrSource = "";
        root.qrMissing = false;
    }

    // Each code gets its own file name, so the Image never serves the last one
    // from its cache.
    function drawQr(uri) {
        // A code that comes while the last one is still being drawn waits for it; setting `running` on a running
        // Process does nothing, so it would otherwise be lost.
        if (qrProcess.running) {
            root._qrPending = uri;
            return;
        }
        root.dropQr();
        root._qrCount += 1;
        const file = `${root.runtimeDir}/ionix-link-qr-${root._qrCount}.png`;
        qrProcess.target = file;
        qrProcess.command = ["qrencode", "-t", "PNG", "-s", "8", "-m", "2", "-o", file, "--", uri];
        qrProcess.running = true;
    }

    function onPairLine(line) {
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (msg.ok === false) {
            root.failPairing(msg.error ?? "The daemon refused to open a pairing window.");
            return;
        }
        if (msg.ok === true) {
            root.pairUri = msg.result?.uri ?? "";
            root.pairExpires = msg.result?.expires ?? 0;
            root.pairPhase = "waiting";
            if (root.pairUri !== "")
                root.drawQr(root.pairUri);
            return;
        }
        if (msg.event === "paired") {
            root.pairedName = msg.device?.name ?? "the phone";
            root.pairPhase = "paired";
            root.dropQr();
        } else if (msg.event === "expired") {
            root.pairPhase = "expired";
            root.dropQr();
        } else if (msg.event === "replaced") {
            root.pairPhase = "replaced";
            root.dropQr();
        }
    }

    Socket {
        id: pairSocket
        path: root.socketPath

        onConnectedChanged: {
            if (this.connected) {
                this.write(JSON.stringify({
                    cmd: "pair",
                    args: {
                        wait: true
                    }
                }) + "\n");
                this.flush();
            } else if (root.pairPhase === "waiting" || root.pairPhase === "connecting") {
                // The daemon closed it without a final event: it went away.
                root.failPairing("The Ionix Link daemon stopped. Start it with: systemctl --user start ionix-link");
            }
        }

        onError: {
            if (root.pairPhase === "connecting" || root.pairPhase === "waiting")
                root.failPairing("The Ionix Link daemon is not running. Start it with: systemctl --user start ionix-link");
        }

        parser: SplitParser {
            onRead: data => root.onPairLine(data)
        }
    }

    Process {
        id: qrProcess
        property string target: ""

        onExited: code => {
            if (root._qrPending !== "") {
                const next = root._qrPending;
                root._qrPending = "";
                root.drawQr(next);
                return;
            }
            if (code === 0 && root.pairPhase === "waiting") {
                root.qrMissing = false;
                root.qrSource = `file://${qrProcess.target}`;
            } else if (code !== 0) {
                root.qrMissing = true;
            }
        }
    }

    // The countdown, and the dialog's own phase when the window runs out.
    Timer {
        interval: 1000
        repeat: true
        running: root.pairOpen
        onTriggered: root.now = Date.now()
    }

    // ── Plumbing ────────────────────────────────────────────────────────────

    // Config may still be loading when this first runs, so a changed `bin`
    // asks again.
    onBinChanged: {
        probe.running = false;
        probe.running = true;
    }

    // Hides the whole feature rather than failing to start a process.
    Process {
        id: probe
        // The name from the config is an argument, never part of the script.
        command: ["sh", "-c", 'command -v "$1" >/dev/null 2>&1', "sh", root.bin]
        running: true
        onExited: code => root.installed = code === 0
    }

    function parse(view) {
        const raw = view.text();
        if (!raw || raw.trim() === "")
            return ({});
        try {
            const parsed = JSON.parse(raw);
            return (parsed !== null && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({});
        } catch (e) {
            console.warn(`[ionix] link state.json: invalid JSON — ${e}`);
            return ({});
        }
    }

    FileView {
        id: stateFile
        path: root.available ? `${root.stateDir}/state.json` : ""
        watchChanges: true
        blockLoading: true
        printErrors: false
        onLoaded: root.state = root.parse(this)
        onFileChanged: this.reload()
        onLoadFailed: root.state = ({})
    }

    // /proc/<pid>/stat exists exactly as long as the daemon does.
    FileView {
        id: pidProbe
        path: (root.state.pid ?? 0) > 0 ? `/proc/${root.state.pid}/stat` : ""
        blockLoading: true
        printErrors: false
        onLoaded: root.alive = true
        onLoadFailed: root.alive = false
    }

    // Fast while there is nothing to read yet or a window is open, slow
    // otherwise: the watch does the real work, this covers a missing directory
    // and a daemon that died without writing.
    Timer {
        interval: root.state.running === undefined || root.pairOpen ? 2000 : 6000
        repeat: true
        running: root.available
        triggeredOnStart: true
        onTriggered: {
            stateFile.reload();
            pidProbe.reload();
        }
    }
}
