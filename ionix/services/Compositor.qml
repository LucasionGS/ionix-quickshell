pragma Singleton

// Hyprland dispatch compatibility.
//
// Hyprland 0.55+ can be configured in Lua, which Ionix does
// (/etc/hypr/hyprland.lua). The two config languages need genuinely different
// arguments, not just different quoting:
//
//   legacy:  "workspace m+1"                       — a dispatcher name and args
//   lua:     hl.dsp.focus({ workspace = "m+1" })   — a dispatcher *object*
//
// Quickshell evaluates the string as `return hl.dispatch(<arg>)` under Lua, so
// the Lua variant is the bare constructor expression. Passing a plain string
// there fails with "expected a dispatcher".
//
// Prefer the typed API wherever one exists — it works under both parsers with
// no branching at all. HyprlandWorkspace.activate() is the exception, see
// workspace() below.

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config

Singleton {
    id: root

    // ── Which monitor "the focused one" means ───────────────────────────────
    //
    // A touch on a phone's virtual monitor focuses it, but the start menu, Task View,
    // the shortcut list and the toasts exist only on ordinary screens, so deciding by
    // Hyprland.focusedMonitor alone would show them nowhere (or on the phone). This is
    // the focused monitor unless it is a phone screen, and then the last ordinary one
    // that was focused, or failing that the first ordinary screen.

    property string lastDesktopName: ""

    function rememberDesktopMonitor() {
        const name = Hyprland.focusedMonitor?.name;
        if (name && !Config.isPhoneScreen(name))
            root.lastDesktopName = name;
    }

    Connections {
        target: Hyprland
        function onFocusedMonitorChanged() {
            root.rememberDesktopMonitor();
        }
    }

    Component.onCompleted: root.rememberDesktopMonitor()

    readonly property string focusedDesktopName: {
        const focused = Hyprland.focusedMonitor?.name;
        if (focused && !Config.isPhoneScreen(focused))
            return focused;
        // The remembered one may have been unplugged since.
        if (root.lastDesktopName !== "" && Quickshell.screens.some(s => s.name === root.lastDesktopName))
            return root.lastDesktopName;
        return Quickshell.screens.find(s => !Config.isPhoneScreen(s))?.name ?? "";
    }

    readonly property var focusedDesktopMonitor: Hyprland.monitors.values.find(m => m.name === root.focusedDesktopName) ?? null

    // A Lua string literal for `value`. JSON.stringify would not do: it writes control
    // characters and lone surrogates as \uXXXX, which Lua has no escape for, so the
    // whole chunk would fail to parse. Control characters become decimal escapes
    // (three digits, so a digit after one is not swallowed), and a lone surrogate, which
    // has no UTF-8 form, becomes U+FFFD.
    function luaString(value) {
        const text = String(value);
        let out = '"';
        for (let i = 0; i < text.length; i++) {
            const ch = text[i];
            const code = text.charCodeAt(i);
            if (ch === '"')
                out += '\\"';
            else if (ch === "\\")
                out += "\\\\";
            else if (code < 0x20 || code === 0x7f)
                out += `\\${String(code).padStart(3, "0")}`;
            else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length && (text.charCodeAt(i + 1) & 0xfc00) === 0xdc00)
                out += ch + text[++i];
            else if (code >= 0xd800 && code <= 0xdfff)
                out += "\ufffd";
            else
                out += ch;
        }
        return out + '"';
    }

    // `lua` is the Lua-parser form; `legacy` the classic hyprlang one.
    function dispatch(legacy, lua) {
        Hyprland.dispatch(Hyprland.usingLua ? lua : legacy);
    }

    function workspace(id) {
        // activate() focuses the workspace's *name*. Since Hyprland 0.57 a label
        // is only a display name, so on a labeled workspace that opened a new
        // empty workspace called the same. Only one with no number needs it.
        const ws = id > 0 ? null : Hyprland.workspaces.values.find(w => w.id === id);
        if (ws)
            ws.activate();
        else
            root.dispatch(`workspace ${id}`, `hl.dsp.focus({ workspace = ${id} })`);
    }

    // `m` is monitor-relative: it walks only the workspaces on the current
    // monitor, which is what the bar shows. `e` would cycle every workspace and
    // move focus to another screen.
    function workspaceRelative(delta) {
        const spec = `m${delta > 0 ? "+" : "-"}${Math.abs(delta)}`;
        root.dispatch(`workspace ${spec}`, `hl.dsp.focus({ workspace = "${spec}" })`);
    }

    // Renaming a workspace to its own id is how a label is cleared.
    function renameWorkspace(id, name) {
        root.dispatch(`renameworkspace ${id} ${name}`, `hl.dsp.workspace.rename({ workspace = ${id}, name = ${root.luaString(name)} })`);
    }

    // Parks the focused window out of sight, and brings it back from there. The Lua
    // config defines the toggle; hyprctl eval is how to reach it.
    function minimizeActive() {
        if (Hyprland.usingLua)
            Quickshell.execDetached(["hyprctl", "eval", "ionix_bars_toggle_minimize()"]);
        else
            root.dispatch("movetoworkspacesilent special", "");
    }

    // A window parked by minimizeActive, back onto the workspace in view on its monitor,
    // and focused. One Lua chunk so the two steps cannot swap: focus reaching the window
    // while it is still parked opens the special workspace and leaves it open.
    function restoreWindow(toplevel) {
        const id = toplevel.monitor?.activeWorkspace?.id ?? root.focusedDesktopMonitor?.activeWorkspace?.id ?? 1;
        const address = `address:0x${toplevel.address}`;
        if (Hyprland.usingLua) {
            Quickshell.execDetached(["hyprctl", "eval", `hl.dispatch(hl.dsp.window.move({ window = "${address}", workspace = ${id}, follow = false })); hl.dispatch(hl.dsp.focus({ window = "${address}" }))`]);
        }
        else {
            Hyprland.dispatch(`movetoworkspacesilent ${id},${address}`);
            Hyprland.dispatch(`focuswindow ${address}`);
        }
    }

    // Starts `argv` through Hyprland's own exec with a rule that puts the window it
    // opens on `workspace`, rather than wherever focus is — which is what an app
    // tapped on a phone's monitor needs, since that monitor is rarely the focused one.
    // Hyprland runs a string through a shell, so each word is single-quoted whole.
    function execOnWorkspace(argv, workspace, workingDirectory) {
        const quote = word => `'${String(word).replace(/'/g, "'\\''")}'`;
        const run = `exec ${argv.map(quote).join(" ")}`;
        const command = workingDirectory ? `cd ${quote(workingDirectory)} && ${run}` : run;
        root.dispatch(`exec [workspace ${workspace}] ${command}`, `hl.dsp.exec_cmd(${root.luaString(command)}, { workspace = ${root.luaString(workspace)} })`);
    }

    // A key press for one window: focuses it, then types the key with wtype. The phone's
    // Back button uses it so that Escape lands on the window on its own monitor, whichever
    // monitor held the focus. Hyprland's own send_shortcut would not do: it needs a
    // physical keyboard on the machine and looks the key up in that keyboard's keymap,
    // while wtype brings its own. The throwaway Shift first is because the first key a
    // brand new virtual keyboard sends is sometimes lost.
    function sendKey(toplevel, key) {
        const window = `address:0x${toplevel.address}`;
        const focus = Hyprland.usingLua ? ["eval", `hl.dispatch(hl.dsp.focus({ window = "${window}" }))`] : ["dispatch", "focuswindow", window];
        Quickshell.execDetached(["sh", "-c", 'key=$1; shift; hyprctl "$@" > /dev/null; exec wtype -k Shift_L -s 30 -k "$key"', "sh", key].concat(focus));
    }

    function toggleSpecial(name) {
        root.dispatch(`togglespecialworkspace ${name}`, `hl.dsp.workspace.toggle_special(${root.luaString(name)})`);
    }
}
