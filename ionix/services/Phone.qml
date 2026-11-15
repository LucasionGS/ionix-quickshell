pragma Singleton

// The phone layout's controllers, and the way into them for IPC.
//
// Every phone monitor has one phone/PhoneScreen, which owns that monitor's view
// state (home, overview, the status panel) and decides what Back does there. They
// register here so that `qs -c ionix ipc call phone back IONIX-LINK-1`, which names
// a monitor and nothing else, can find the right one. The answers are strings
// because the daemon that calls them has no other way to learn that an output it
// named has no phone layout on it.

import Quickshell

Singleton {
    id: root

    // Replaced wholesale on every change, like any `property var` that others bind to.
    property var screens: []

    function register(screen) {
        if (root.screens.indexOf(screen) === -1)
            root.screens = root.screens.concat([screen]);
    }

    function unregister(screen) {
        root.screens = root.screens.filter(s => s !== screen);
    }

    // `output` is a monitor name. An empty one means the only phone there is, so a
    // terminal does not have to look the name up when one phone is connected.
    function find(output) {
        if (output === "")
            return root.screens.length === 1 ? root.screens[0] : null;
        return root.screens.find(s => s.name === output) ?? null;
    }

    // The answer for a monitor with no phone layout (every monitor, while phone.enabled
    // is off) always starts with "no phone layout on". ionix-link keys its fallback to
    // the ordinary desktop on that prefix, so it must not change.
    function call(action, output) {
        const screen = root.find(output ?? "");
        if (!screen) {
            if (output)
                return `no phone layout on ${output}`;
            return root.screens.length === 0 ? "no phone layout on any monitor" : `${root.screens.length} phone screens, name one`;
        }
        if (action === "back")
            return screen.back();
        if (action === "home")
            return screen.openHome();
        return screen.toggleOverview();
    }
}
