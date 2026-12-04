// The start menu.
//
// Windows-shaped — search, pinned grid, identity and power in a footer — with the
// three additions that make it worth having over a plain launcher:
//
//   · it knows what is already running, so Enter on an open app raises its window
//     instead of starting a second copy;
//   · the search covers shell state (Do Not Disturb, Wi-Fi, session actions), not
//     just executables;
//   · it drives ionixtheme, so the desktop's whole look is two keystrokes away.
//
// Sizing is the fragile part. GlassPanel measures itself from childrenRect and
// Popout binds implicitHeight to that, so anything in here that derived its height
// from the panel would close the loop. The scrolling body is therefore sized from
// the *screen*, and everything else is either fixed or content-driven downward.

import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.services

Popout {
    id: root

    panelWidth: Config.start.width
    padding: root.sectionsLayout ? Theme.sp7 : Theme.sp5
    screenAlign: Config.start.align ?? ""
    // A project being renamed, or an app's form, takes Escape to cancel the edit.
    holdEscape: root.renaming !== "" || root.appEditing > 0

    // ── State ───────────────────────────────────────────────────────────────

    readonly property bool sectionsLayout: Config.start.layout === "sections"

    property string query: ""
    // home | all | settings | projects | project-apps — which face the body shows when nothing is typed. A
    // non-empty query always wins, so `mode` rather than `view` is what the body
    // switches on.
    property string view: "home"
    property string category: ""
    property int selectedIndex: 0
    property string recommendMode: Config.start.recommend
    property bool powerOpen: false
    property bool themesOpen: false
    property string armed: ""
    property bool menuOpen: false
    // Projects page state: the project whose row is an edit field, the one whose
    // Delete has been clicked once, and whether the save field takes the cursor
    // when the page opens (the save bind and search action ask for that).
    property string renaming: ""
    property string deleteArmed: ""
    property bool saveFocus: false
    // Project apps page: the project it shows, the app (its `n`) whose form is
    // open, and the one whose Remove has been clicked once. 0 is none.
    property string appsProject: ""
    property int appEditing: 0
    property int appRemoveArmed: 0

    readonly property bool searching: root.query.trim() !== ""
    readonly property string mode: root.searching ? "results" : root.view
    readonly property int contentWidth: root.panelWidth - root.padding * 2

    // ── Data ────────────────────────────────────────────────────────────────

    readonly property var results: root.searching ? StartSearch.results(root.query) : []

    // Results grouped under section headers. Sorting is global, so the section
    // holding the best match leads and the rest keep their canonical order —
    // otherwise typing a window title would bury it under an Applications header.
    readonly property var resultRows: {
        const order = ["app", "window", "project", "action", "theme"];
        if (root.results.length > 0) {
            const lead = root.results[0].kind;
            order.splice(order.indexOf(lead), 1);
            order.unshift(lead);
        }

        const rows = [];
        let index = 0;
        for (const kind of order) {
            const inKind = root.results.filter(r => r.kind === kind);
            if (inKind.length === 0)
                continue;
            rows.push({
                header: StartSearch.sectionLabel(kind)
            });
            for (const result of inKind) {
                rows.push({
                    result: result,
                    index: index++
                });
            }
        }
        return rows;
    }

    // Selection order has to match what is on screen, not the score order the
    // sections were built from.
    readonly property var orderedResults: root.resultRows.filter(r => r.result !== undefined).map(r => r.result)

    readonly property var pinnedEntries: StartState.pins.map(id => Apps.byId(id)).filter(entry => !!entry)

    readonly property var recommendedEntries: {
        const count = Config.start.recommendCount;
        const ids = root.recommendMode === "recent" ? StartState.recent(count) : StartState.frequent(count);
        return ids.map(id => Apps.byId(id)).filter(entry => !!entry);
    }

    // Saved projects for the home page: the open ones first — those are the
    // ones a click jumps to — then the rest, a handful at most. The Projects
    // page lists them all.
    readonly property bool showProjects: Projects.available && Config.projects.showInStart && Projects.list.length > 0
    readonly property var homeProjects: {
        const open = Projects.list.filter(p => Projects.workspaceFor(p.name) !== null);
        const closed = Projects.list.filter(p => Projects.workspaceFor(p.name) === null);
        return open.concat(closed).slice(0, 4);
    }

    readonly property var filteredApps: root.category === "" ? Apps.list : Apps.list.filter(entry => Apps.inCategory(entry, root.category))

    // Open windows collapsed to one row per application, so five terminals are one
    // entry with a count rather than five near-identical rows.
    readonly property var runningGroups: {
        if (!Config.start.showRunning)
            return [];

        const groups = [];
        const seen = ({});
        const toplevels = Windows.toplevels;

        for (let i = 0; i < toplevels.length; i++) {
            const toplevel = toplevels[i];
            const appId = Windows.appId(toplevel);
            if (appId === "")
                continue;

            if (seen[appId] !== undefined) {
                groups[seen[appId]].count++;
                continue;
            }

            const entry = Windows.entryFor(toplevel);
            const iconName = Windows.iconFor(toplevel);
            seen[appId] = groups.length;
            groups.push({
                appId: appId,
                entry: entry,
                toplevel: toplevel,
                title: entry?.name ?? appId,
                icon: iconName === "" ? "" : Quickshell.iconPath(iconName, true),
                count: 1
            });
        }
        return groups;
    }

    // What the arrow keys walk. Home and settings are mouse-driven: with no query
    // there is no ranking, so a linear cursor over a grid would be arbitrary.
    readonly property var navItems: {
        if (root.searching)
            return root.orderedResults;
        if (root.view === "all")
            return root.filteredApps;
        return [];
    }

    // The settings page. Every entry is a boolean two levels deep in Config, and
    // every one of them is read as a live binding by whatever it controls, so a
    // toggle takes effect without a reload. Adding a setting is one line here.
    //
    // `module` names the bar module the flag gates, where there is one. The flag
    // alone isn't enough — the module also has to be listed in modules.*, and a
    // theme that writes its own layout can drop it — so the page checks and says
    // so rather than showing a switch that would do nothing.
    // A settings row's `choices`, as a real Array.
    //
    // Not Array.isArray()-gated and not returned as-is: the list is nested two
    // Repeater models deep, and that round trip through QVariant leaves an
    // array-like object rather than an Array — indexable and .length-able, but
    // with no findIndex on it. Copying it out restores both.
    function choicesOf(row) {
        const list = row?.choices;
        if (!list || typeof list === "string" || typeof list.length !== "number")
            return [];
        const out = [];
        for (let i = 0; i < list.length; i++)
            out.push(list[i]);
        return out;
    }

    readonly property var settingsGroups: [
        {
            title: "Dock",
            rows: [
                {
                    section: "dock",
                    key: "enabled",
                    glyph: Icons.dockBottom,
                    title: "Dock",
                    subtitle: "Pinned and running apps in a floating dock"
                },
                {
                    section: "dock",
                    key: "autoHide",
                    glyph: Icons.dockBottom,
                    title: "Hide the dock",
                    subtitle: "Until the pointer reaches the screen edge"
                }
            ]
        },
        {
            title: "Bar",
            rows: [
                {
                    // The one row here that isn't a switch. A theme may state its
                    // own default (winix docks to the bottom) and that still shows
                    // as the selected value, because this reads the merged config —
                    // but settings.json merges above theme.json, so picking an edge
                    // here outlives a theme switch.
                    section: "bar",
                    key: "position",
                    glyph: Icons.dockWindow,
                    title: "Bar position",
                    subtitle: "Which screen edge the bar docks to",
                    choices: [
                        {
                            value: "top",
                            label: "Top",
                            glyph: Icons.dockTop
                        },
                        {
                            value: "bottom",
                            label: "Bottom",
                            glyph: Icons.dockBottom
                        },
                        {
                            value: "left",
                            label: "Left",
                            glyph: Icons.dockLeft
                        },
                        {
                            value: "right",
                            label: "Right",
                            glyph: Icons.dockRight
                        }
                    ]
                },
                {
                    section: "hue",
                    key: "enabled",
                    module: "HueIndicator",
                    glyph: Icons.bulb,
                    title: "Philips Hue",
                    subtitle: "Show the lights module in the bar"
                },
                {
                    section: "network",
                    key: "enabled",
                    module: "NetworkIndicator",
                    glyph: Icons.wifi(1),
                    title: "Network indicator",
                    subtitle: "Wi-Fi and ethernet status"
                },
                {
                    section: "bluetooth",
                    key: "enabled",
                    module: "BluetoothIndicator",
                    glyph: Icons.bluetooth(true, 0),
                    title: "Bluetooth indicator",
                    subtitle: "Hidden anyway when there is no adapter"
                }
            ]
        },
        {
            title: "Phone",
            available: Link.available,
            rows: [
                {
                    // Not a setting: it opens the pairing dialog, which is also
                    // reachable from the bar module's popout. The module itself
                    // stays hidden until a phone has been paired, so this is
                    // where the first one starts.
                    action: "link-pair",
                    glyph: Icons.phone,
                    title: "Pair a phone",
                    subtitle: Link.hasPaired ? "Add another phone, or pair this one again" : "Link your phone with Ionix Link",
                    available: Link.available
                },
                {
                    section: "link",
                    key: "enabled",
                    module: "LinkIndicator",
                    glyph: Icons.phone,
                    title: "Phone in the bar",
                    subtitle: "Status and battery of a paired phone",
                    available: Link.available
                }
            ]
        },
        {
            title: "Notifications",
            rows: [
                {
                    section: "notifications",
                    key: "popups",
                    glyph: Icons.bell,
                    title: "Notification popups",
                    subtitle: "Toasts as notifications arrive"
                },
                {
                    section: "notifications",
                    key: "overFullscreen",
                    glyph: Icons.monitor,
                    title: "Popups over fullscreen apps",
                    subtitle: "Off keeps games and videos clear; they still reach the centre"
                },
                {
                    section: "osd",
                    key: "enabled",
                    glyph: Icons.brightness,
                    title: "On-screen display",
                    subtitle: "Volume and brightness overlay"
                }
            ]
        },
        {
            title: "Calendar",
            rows: [
                {
                    // Local is the built-in calendar; a remote choice keeps it
                    // and adds that account on top, with a sign-in flow in the
                    // calendar popout. The provider's own settings (Outlook's
                    // client id) are config.json keys, not switches — see
                    // calendar in defaults.json.
                    section: "calendar",
                    key: "provider",
                    glyph: Icons.calendarCheck,
                    title: "Calendar",
                    subtitle: "Your events in the popout and clock; Outlook adds work",
                    choices: [
                        {
                            value: "none",
                            label: "Off"
                        },
                        {
                            value: "local",
                            label: "Local"
                        },
                        {
                            value: "outlook",
                            label: "Outlook"
                        }
                    ]
                },
                {
                    section: "calendar",
                    key: "showNext",
                    glyph: Icons.calendarClock,
                    title: "Next meeting in the clock",
                    subtitle: "When it starts within the hour"
                },
                {
                    section: "calendar",
                    key: "reminders",
                    glyph: Icons.bell,
                    title: "Meeting reminders",
                    subtitle: "A notification a few minutes before"
                }
            ]
        },
        {
            title: "Lock screen",
            rows: [
                {
                    section: "idle",
                    key: "enabled",
                    glyph: Icons.lock,
                    title: "Lock when idle",
                    subtitle: "Lock the screen after a while without input",
                    available: Idle.available
                },
                {
                    section: "idle",
                    key: "minutes",
                    glyph: Icons.lock,
                    title: "Idle time",
                    subtitle: "How long without input before it locks",
                    available: Idle.available,
                    note: Idle.ownConfig ? "Set by ~/.config/hypr/hypridle.conf" : "",
                    choices: [
                        { value: 1, label: "1 min" },
                        { value: 5, label: "5 min" },
                        { value: 10, label: "10 min" },
                        { value: 15, label: "15 min" },
                        { value: 30, label: "30 min" },
                        { value: 60, label: "1 hour" }
                    ]
                },
                {
                    section: "idle",
                    key: "dim",
                    glyph: Icons.brightness,
                    title: "Dim while locked",
                    subtitle: "Turn the screens down when the lock screen sits idle",
                    note: Idle.dimmableScreens === 0 ? "No backlight here, and no monitor answers ddcutil" : ""
                },
                {
                    section: "idle",
                    key: "dimAfter",
                    glyph: Icons.brightness,
                    title: "Dim after",
                    subtitle: "How long the lock screen waits for input first",
                    note: Idle.dimmableScreens === 0 ? "No screen here can be dimmed" : "",
                    choices: [
                        { value: 30, label: "30 s" },
                        { value: 60, label: "1 min" },
                        { value: 120, label: "2 min" },
                        { value: 300, label: "5 min" }
                    ]
                }
            ]
        },
        {
            title: "Snow",
            rows: [
                {
                    section: "snow",
                    key: "enabled",
                    glyph: Icons.snowflake,
                    title: "Snowfall",
                    subtitle: "Snow drifting down behind your windows"
                },
                {
                    section: "snow",
                    key: "lock",
                    glyph: Icons.lock,
                    title: "Snow on the lock screen",
                    subtitle: "Also at the login screen, while Snowfall is on"
                }
            ]
        },
        {
            title: "Windows",
            rows: [
                {
                    section: "windowSwitcher",
                    key: "enabled",
                    glyph: Icons.window,
                    title: "Alt-Tab switcher",
                    subtitle: "Overlay with live window previews"
                },
                {
                    section: "taskView",
                    key: "enabled",
                    module: "TaskViewButton",
                    glyph: Icons.grid,
                    title: "Task View",
                    subtitle: "Every window and workspace; also Super+Tab"
                },
                {
                    section: "windowSwitcher",
                    key: "currentWorkspaceOnly",
                    glyph: Icons.dockWindow,
                    title: "Current workspace only",
                    subtitle: "Off means every window, most recent first"
                }
            ]
        },
        {
            title: "Projects",
            rows: [
                {
                    section: "projects",
                    key: "showInStart",
                    glyph: Icons.project,
                    title: "Projects in Start",
                    subtitle: "Saved project workspaces on the home page"
                },
                {
                    section: "workspaces",
                    key: "showLabels",
                    module: "Workspaces",
                    glyph: Icons.wsActive,
                    title: "Project labels in the bar",
                    subtitle: "A project workspace's name beside its dot"
                },
                {
                    section: "windowSwitcher",
                    key: "showProjectLabels",
                    glyph: Icons.window,
                    title: "Project labels in Alt-Tab",
                    subtitle: "Mark windows that belong to a project"
                }
            ]
        }
    ]

    // ── Geometry ────────────────────────────────────────────────────────────

    // Everything outside the body — search, chips, dividers, footer, padding.
    readonly property int chromeHeight: root.sectionsLayout ? 180 : 190

    readonly property int maxBodyHeight: Math.max(240, Math.round((root.screen?.height ?? 1080) * Config.start.maxHeightFraction) - root.chromeHeight)
    readonly property int bodyHeight: Math.max(80, Math.min(bodyLoader.height, root.maxBodyHeight))

    readonly property int tileWidth: Math.floor((root.contentWidth - Theme.sp2 * (Config.start.columns - 1)) / Config.start.columns)

    // ── Behaviour ───────────────────────────────────────────────────────────

    onShouldOpenChanged: {
        SystemInfo.tracking = root.shouldOpen;
        if (!root.shouldOpen) {
            root.menuOpen = false;
            return;
        }
        root.query = "";
        root.view = "home";
        root.category = "";
        root.selectedIndex = 0;
        root.recommendMode = Config.start.recommend;
        root.powerOpen = false;
        root.themesOpen = false;
        root.armed = "";
        root.menuOpen = false;
        root.renaming = "";
        root.deleteArmed = "";
        root.saveFocus = false;
        root.appsProject = "";
        Projects.loadApps("");
        searchInput.text = "";
        root.takeStartView();
        // Picks up projects saved or edited while the menu was closed.
        Projects.refresh();
        // Deferred: grabFocus is bound to shouldOpen, so the surface has not taken
        // keyboard focus yet at the moment this signal fires. The save field
        // focuses itself instead when it was asked for.
        Qt.callLater(() => {
            if (!root.saveFocus)
                searchInput.forceActiveFocus();
        });
    }

    // A page asked for over IPC (Popouts.startView). Read once and cleared, so
    // the next ordinary open is home again.
    function takeStartView() {
        const wanted = Popouts.startView;
        if (wanted === "")
            return;
        Popouts.startView = "";
        searchInput.text = "";
        root.saveFocus = wanted === "projects-save";
        root.view = wanted === "projects-save" ? "projects" : wanted;
    }

    // The same request while the menu is already up: no open transition to
    // hang it on.
    Connections {
        target: Popouts
        function onStartViewChanged() {
            if (root.shouldOpen && Popouts.startView !== "")
                root.takeStartView();
        }
    }

    // The menu opens over a delegate in the body; switching views destroys it.
    onModeChanged: {
        root.menuOpen = false;
        root.renaming = "";
        root.appEditing = 0;
        root.appRemoveArmed = 0;
    }
    onCategoryChanged: root.menuOpen = false

    onQueryChanged: root.selectedIndex = 0
    onViewChanged: {
        root.selectedIndex = 0;
        if (root.view !== "project-apps" && root.appsProject !== "") {
            root.appsProject = "";
            Projects.loadApps("");
        }
    }

    function move(delta) {
        const count = root.navItems.length;
        if (count === 0)
            return;
        root.selectedIndex = (root.selectedIndex + delta + count) % count;
    }

    function activateSelected() {
        const item = root.navItems[root.selectedIndex];
        if (!item)
            return;
        if (root.searching)
            root.run(item.activate);
        else
            root.launch(item);
    }

    // Close first: launching an application can take long enough that a menu still
    // on screen reads as a click that missed.
    function run(action) {
        Popouts.close();
        if (typeof action === "function")
            action();
    }

    function launch(entry) {
        root.run(() => Apps.launch(entry));
    }

    function focusWindow(toplevel) {
        root.run(() => Windows.activate(toplevel));
    }

    // `anchor` is the row or tile that was right-clicked; the menu opens from its
    // bottom-left and clamps itself into the panel from there.
    function openMenu(entry, anchor) {
        if (!entry)
            return;
        const at = anchor.mapToItem(tileMenu, 0, anchor.height);
        tileMenu.originX = at.x;
        tileMenu.originY = at.y;
        // Assigned, not bound: the actions are static, and a bound model would
        // rebuild every row whenever anything unrelated changed.
        tileMenu.model = root.menuFor(entry);
        tileMenu.headerText = entry.name;
        root.menuOpen = true;
    }

    // Move a pinned tile and refresh the open menu, so the next click sees where
    // the tile actually is now rather than where it was when the menu opened.
    function nudgePin(entry, delta) {
        StartState.movePin(entry.id, delta);
        tileMenu.model = root.menuFor(entry);
    }

    function menuFor(entry) {
        const pinned = StartState.isPinned(entry.id);
        const items = [
            {
                text: "Open",
                glyph: Icons.chevronRight,
                trigger: () => root.launch(entry)
            },
            {
                text: pinned ? "Unpin from Start" : "Pin to Start",
                glyph: pinned ? Icons.pinOff : Icons.pin,
                trigger: () => StartState.togglePin(entry.id)
            }
        ];

        // keepOpen, because arranging a grid is a repeated action and a menu that
        // vanished after each nudge would make it unusable.
        //
        // The model is a frozen snapshot, so `enabled` here is only true of the
        // moment the menu opened. Each nudge therefore rebuilds it — otherwise a
        // tile moved off position 0 would keep showing "Move left" greyed out, and
        // the click that should have worked would do nothing.
        if (pinned) {
            items.push({
                text: "Move left",
                glyph: Icons.chevronLeft,
                enabled: StartState.pins.indexOf(entry.id) > 0,
                keepOpen: true,
                trigger: () => root.nudgePin(entry, -1)
            }, {
                text: "Move right",
                glyph: Icons.chevronRight,
                enabled: StartState.pins.indexOf(entry.id) < StartState.pins.length - 1,
                keepOpen: true,
                trigger: () => root.nudgePin(entry, 1)
            });
        }

        const actions = Apps.actionItems(entry);
        if (actions.length > 0) {
            items.push({
                separator: true
            });
            for (const action of actions) {
                items.push({
                    text: action.text,
                    icon: action.icon,
                    trigger: () => root.run(action.trigger)
                });
            }
        }
        return items;
    }

    // In this layout power actions are a menu off the button rather than a strip, and
    // ask nothing further: the menu is the second click.
    function openPowerMenu(anchor) {
        const at = anchor.mapToItem(tileMenu, 0, 0);
        const items = [
            {
                text: "Lock",
                glyph: Icons.lock,
                trigger: () => root.run(() => Launch.run(Config.power.lock))
            },
            {
                text: "Sign out",
                glyph: Icons.logout,
                trigger: () => root.run(() => Launch.run(Config.power.logout))
            },
            {
                separator: true
            },
            {
                text: "Sleep",
                glyph: Icons.suspend,
                trigger: () => root.run(() => Launch.run(Config.power.suspend))
            },
            {
                text: "Hibernate",
                glyph: Icons.hibernate,
                trigger: () => root.run(() => Launch.run(Config.power.hibernate))
            },
            {
                text: "Shut down",
                glyph: Icons.shutdown,
                trigger: () => root.run(() => Launch.run(Config.power.shutdown))
            },
            {
                text: "Restart",
                glyph: Icons.reboot,
                trigger: () => root.run(() => Launch.run(Config.power.reboot))
            }
        ];
        tileMenu.originX = at.x - 160;
        tileMenu.originY = at.y - 260;
        tileMenu.model = items;
        tileMenu.headerText = "";
        root.menuOpen = true;
    }

    function saveProject(name) {
        const trimmed = (name ?? "").trim();
        if (trimmed === "")
            return;
        root.run(() => Projects.save(trimmed));
    }

    function openProjectMenu(project, anchor) {
        if (!project)
            return;
        const at = anchor.mapToItem(tileMenu, 0, anchor.height);
        tileMenu.originX = at.x;
        tileMenu.originY = at.y;
        root.deleteArmed = "";
        tileMenu.model = root.projectMenuFor(project);
        tileMenu.headerText = project.name;
        root.menuOpen = true;
    }

    function openProjectApps(name) {
        searchInput.text = "";
        root.appsProject = name;
        Projects.loadApps(name);
        root.view = "project-apps";
    }

    // Only what differs from the row is sent, so saving an untouched form is a
    // no-op and an unchanged command never turns into a custom one.
    function saveApp(app, exec, cwd, cls) {
        const fields = {};
        if (exec.trim() !== app.launch)
            fields.exec = exec.trim();
        if (cwd.trim() !== app.cwd)
            fields.cwd = cwd.trim();
        if (cls.trim() !== app.class)
            fields.class = cls.trim();
        if (Object.keys(fields).length > 0)
            Projects.editApp(root.appsProject, app.n, fields);
        root.appEditing = 0;
        searchInput.forceActiveFocus();
    }

    // Delete takes two clicks, like the destructive power buttons: the first
    // keeps the menu open and rebuilds it with the confirming entry in place.
    function projectMenuFor(project) {
        const open = Projects.workspaceFor(project.name);
        const items = [
            {
                text: open ? `Go to workspace ${open.id}` : "Open",
                glyph: open ? Icons.arrowRight : Icons.chevronRight,
                trigger: () => root.run(() => Projects.focusOrLoad(project.name))
            }
        ];
        // Loading always starts fresh copies of the apps, so while the project
        // is open the plain entry above is a jump and this is the way to a copy.
        if (open) {
            items.push({
                text: "Open another copy",
                glyph: Icons.plus,
                trigger: () => root.run(() => Projects.load(project.name))
            });
        }
        items.push({
            text: "Save this workspace over it",
            glyph: Icons.save,
            trigger: () => root.run(() => Projects.save(project.name))
        }, {
            separator: true
        }, {
            text: "Edit apps",
            glyph: Icons.settings,
            trigger: () => root.openProjectApps(project.name)
        }, {
            text: "Rename",
            glyph: Icons.rename,
            trigger: () => root.renaming = project.name
        });
        if (root.deleteArmed === project.name) {
            items.push({
                text: "Click again to delete",
                glyph: Icons.trash,
                danger: true,
                trigger: () => {
                    root.deleteArmed = "";
                    Projects.remove(project.name);
                }
            });
        } else {
            items.push({
                text: "Delete",
                glyph: Icons.trash,
                danger: true,
                keepOpen: true,
                trigger: () => {
                    root.deleteArmed = project.name;
                    tileMenu.model = root.projectMenuFor(project);
                }
            });
        }
        return items;
    }

    // Keep the keyboard cursor on screen without scrolling for mouse hover. An
    // item taller than the body (an open app form) keeps its top in view.
    function ensureVisible(item) {
        if (!item || !flick.interactive || !flick.contentItem)
            return;
        const top = item.mapToItem(flick.contentItem, 0, 0).y;
        const bottom = top + item.height;
        if (top < flick.contentY)
            flick.contentY = top;
        else if (bottom > flick.contentY + flick.height)
            flick.contentY = Math.min(top, bottom - flick.height);
    }

    // ── Layout ──────────────────────────────────────────────────────────────

    Column {
        id: content
        width: root.contentWidth
        spacing: Theme.sp4

        // ── Search ──────────────────────────────────────────────────────────
        Rectangle {
            width: parent.width
            height: root.sectionsLayout ? 36 : 42
            // In this layout the one field is a full pill with a neutral stroke.
            radius: root.sectionsLayout ? height / 2 : Theme.rPill
            color: Theme.fieldFill
            border.width: 1
            border.color: root.sectionsLayout ? Theme.controlStroke : (searchInput.activeFocus ? Theme.accentBright : Theme.border)

            Behavior on border.color {
                ColorAnimation {
                    duration: Theme.durNormal
                }
            }

            Text {
                id: searchGlyph
                anchors.left: parent.left
                anchors.leftMargin: Theme.sp4
                anchors.verticalCenter: parent.verticalCenter
                text: Icons.search
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsIcon
                color: searchInput.activeFocus && !root.sectionsLayout ? Theme.accentBright : Theme.muted
            }

            TextInput {
                id: searchInput
                anchors.left: searchGlyph.right
                anchors.leftMargin: Theme.sp3
                anchors.right: clearButton.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                verticalAlignment: TextInput.AlignVCenter
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsBase
                color: Theme.textBright
                selectionColor: Theme.alpha(Theme.accentBright, 0.4)
                selectByMouse: true
                clip: true

                onTextChanged: root.query = text
                onAccepted: root.activateSelected()

                Keys.onDownPressed: root.move(1)
                Keys.onUpPressed: root.move(-1)
                // Tab moves the cursor too, so the list stays reachable without
                // leaving the home row.
                Keys.onTabPressed: root.move(1)
                Keys.onBacktabPressed: root.move(-1)

                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchInput.text === ""
                    text: root.sectionsLayout ? "Search for apps, settings, and windows" : "Search apps, windows, settings and themes"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsBase
                    color: Theme.muted
                }
            }

            IconButton {
                id: clearButton
                anchors.right: parent.right
                anchors.rightMargin: Theme.sp2
                anchors.verticalCenter: parent.verticalCenter
                visible: root.searching
                icon: Icons.close
                fontSize: Theme.fsMd
                colour: Theme.muted
                horizontalPadding: Theme.sp3
                onClicked: {
                    searchInput.text = "";
                    searchInput.forceActiveFocus();
                }
            }
        }

        // ── Category chips ──────────────────────────────────────────────────
        //
        // Outside the body so the filter stays put while the list under it scrolls,
        // and wrapped rather than scrolled sideways: how many categories exist
        // depends on what is installed, and a horizontal Flickable hides the
        // overflow behind a drag — the wheel does nothing on one, and there is no
        // edge affordance to say more is there.
        Item {
            width: parent.width
            height: root.mode === "all" ? chips.implicitHeight : 0
            visible: height > 0
            clip: true

            Behavior on height {
                NumberAnimation {
                    duration: Theme.durNormal
                    easing.type: Theme.easeStandard
                }
            }

            Flow {
                id: chips
                width: parent.width
                spacing: Theme.sp2

                Repeater {
                    model: [""].concat(Apps.categories)

                    delegate: Rectangle {
                        id: chip
                        required property string modelData
                        readonly property bool current: root.category === chip.modelData

                        width: chipLabel.implicitWidth + Theme.sp5
                        height: 26
                        radius: Theme.rRound
                        color: chip.current ? Theme.alpha(Theme.accentBright, 0.2) : (chipMouse.containsMouse ? Theme.alpha(Theme.hover, 0.5) : Theme.alpha(Theme.bgCard, 0.3))
                        border.width: 1
                        border.color: chip.current ? Theme.alpha(Theme.accentBright, 0.45) : "transparent"

                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durNormal
                            }
                        }

                        Text {
                            id: chipLabel
                            anchors.centerIn: parent
                            text: chip.modelData === "" ? "All" : Apps.label(chip.modelData)
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fsXs
                            color: chip.current ? Theme.textBright : Theme.muted
                        }

                        MouseArea {
                            id: chipMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.category = chip.modelData
                        }
                    }
                }
            }
        }

        // ── Body ────────────────────────────────────────────────────────────
        Item {
            width: parent.width
            height: root.bodyHeight

            Behavior on height {
                NumberAnimation {
                    duration: Theme.durNormal
                    easing.type: Theme.easeStandard
                }
            }

            Flickable {
                id: flick
                anchors.fill: parent
                contentHeight: bodyLoader.height
                contentWidth: width
                interactive: contentHeight > height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Loader {
                    id: bodyLoader
                    width: flick.width
                    height: item ? item.implicitHeight : 0
                    // Recreated on every switch, which resets the scroll position —
                    // landing halfway down a list you just opened would be worse.
                    sourceComponent: {
                        if (root.mode === "results")
                            return resultsView;
                        if (root.mode === "all")
                            return allAppsView;
                        if (root.mode === "settings")
                            return settingsView;
                        if (root.mode === "projects")
                            return projectsView;
                        if (root.mode === "project-apps")
                            return projectAppsView;
                        return root.sectionsLayout ? sectionsHomeView : homeView;
                    }
                }
            }

            // Scroll position indicator; there is no styled scrollbar in the shell
            // and a bare one would not match anything else here.
            Rectangle {
                anchors.right: parent.right
                width: 3
                height: Math.max(24, flick.height * (flick.height / Math.max(1, flick.contentHeight)))
                y: (flick.height - height) * (flick.contentY / Math.max(1, flick.contentHeight - flick.height))
                radius: 1.5
                visible: flick.interactive
                color: Theme.alpha(Theme.accentBright, 0.35)
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            visible: !root.sectionsLayout
            color: Theme.divider
        }

        // ── Power strip ─────────────────────────────────────────────────────
        //
        // Inline rather than the existing PowerPopout: Popouts holds one panel at a
        // time, so opening that one would close this one.
        Item {
            width: parent.width
            height: root.powerOpen && !root.sectionsLayout ? 58 : 0
            visible: height > 0
            clip: true

            Behavior on height {
                NumberAnimation {
                    duration: Theme.durNormal
                    easing.type: Theme.easeStandard
                }
            }

            Row {
                width: parent.width
                height: 52
                spacing: Theme.sp2

                Repeater {
                    model: [
                        {
                            id: "lock",
                            label: "Lock",
                            icon: Icons.lock,
                            colour: Theme.accentBright,
                            confirm: false,
                            command: Config.power.lock
                        },
                        {
                            id: "logout",
                            label: "Log out",
                            icon: Icons.logout,
                            colour: Theme.orange,
                            confirm: true,
                            command: Config.power.logout
                        },
                        {
                            id: "suspend",
                            label: "Suspend",
                            icon: Icons.suspend,
                            colour: Theme.accentBright,
                            confirm: false,
                            command: Config.power.suspend
                        },
                        {
                            id: "hibernate",
                            label: "Hibernate",
                            icon: Icons.hibernate,
                            colour: Theme.accentBright,
                            confirm: false,
                            command: Config.power.hibernate
                        },
                        {
                            id: "reboot",
                            label: "Restart",
                            icon: Icons.reboot,
                            colour: Theme.red,
                            confirm: true,
                            command: Config.power.reboot
                        },
                        {
                            id: "shutdown",
                            label: "Shut down",
                            icon: Icons.shutdown,
                            colour: Theme.red,
                            confirm: true,
                            command: Config.power.shutdown
                        }
                    ]

                    delegate: Rectangle {
                        id: tile
                        required property var modelData
                        readonly property bool isArmed: root.armed === tile.modelData.id

                        width: (root.contentWidth - Theme.sp2 * 5) / 6
                        height: 52
                        radius: Theme.rPill
                        color: tile.isArmed ? Theme.alpha(tile.modelData.colour, 0.3) : (powerMouse.containsMouse ? Theme.alpha(tile.modelData.colour, 0.15) : Theme.alpha(Theme.bgCard, 0.3))
                        border.width: 1
                        border.color: tile.isArmed ? tile.modelData.colour : "transparent"

                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durNormal
                            }
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: 1

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: tile.modelData.icon
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fsIcon
                                color: powerMouse.containsMouse || tile.isArmed ? tile.modelData.colour : Theme.text
                            }

                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: tile.width - Theme.sp2
                                horizontalAlignment: Text.AlignHCenter
                                text: tile.isArmed ? "Confirm" : tile.modelData.label
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fsXs
                                font.weight: tile.isArmed ? Font.Bold : Font.Normal
                                color: tile.isArmed ? tile.modelData.colour : Theme.muted
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: powerMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            // Same two-click rule as PowerPopout: a menu one stray
                            // click away from ending the session is a bad menu.
                            onClicked: {
                                if (tile.modelData.confirm && !tile.isArmed) {
                                    root.armed = tile.modelData.id;
                                    disarm.restart();
                                    return;
                                }
                                disarm.stop();
                                root.armed = "";
                                root.run(() => Launch.run(tile.modelData.command));
                            }
                        }
                    }
                }
            }
        }

        // ── Theme strip ─────────────────────────────────────────────────────
        //
        // Wrapped for the same reason as the chips above: the number of installed
        // themes is not ours to predict, and six of them already overflow the panel.
        Item {
            width: parent.width
            height: root.themesOpen && Themes.available ? themeGrid.implicitHeight + Theme.sp2 : 0
            visible: height > 0
            clip: true

            Behavior on height {
                NumberAnimation {
                    duration: Theme.durNormal
                    easing.type: Theme.easeStandard
                }
            }

            Grid {
                id: themeGrid
                width: parent.width
                columns: 4
                spacing: Theme.sp2

                Repeater {
                    model: Themes.list

                    delegate: Rectangle {
                        id: themeCard
                        required property string modelData
                        readonly property bool current: Themes.current === themeCard.modelData
                        readonly property var colours: Themes.swatch(themeCard.modelData)

                        width: (root.contentWidth - Theme.sp2 * (themeGrid.columns - 1)) / themeGrid.columns
                        height: 54
                        radius: Theme.rPill
                        color: themeCard.current ? Theme.alpha(Theme.accentBright, 0.18) : (themeMouse.containsMouse ? Theme.alpha(Theme.hover, 0.5) : Theme.alpha(Theme.bgCard, 0.3))
                        border.width: 1
                        border.color: themeCard.current ? Theme.alpha(Theme.accentBright, 0.45) : "transparent"

                        Behavior on color {
                            ColorAnimation {
                                duration: Theme.durNormal
                            }
                        }

                        Column {
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.sp4
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.sp2

                            Text {
                                // Leaves the top-right corner clear for the tick.
                                width: themeCard.width - Theme.sp4 - Theme.sp6
                                text: themeCard.modelData
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fsSm
                                font.weight: themeCard.current ? Font.DemiBold : Font.Normal
                                color: themeCard.current ? Theme.textBright : Theme.text
                                elide: Text.ElideRight
                            }

                            // Read out of each theme's own theme.json, so the preview
                            // is the theme rather than a guess at it. A theme that
                            // overrides no colours (the shipped one) falls through to
                            // the live palette, which is exactly what it would apply.
                            Row {
                                spacing: 3

                                Repeater {
                                    model: [themeCard.colours?.bg || Theme.bgWindow, themeCard.colours?.accent || Theme.accent, themeCard.colours?.accentBright || Theme.accentBright]

                                    delegate: Rectangle {
                                        required property var modelData

                                        width: 12
                                        height: 12
                                        radius: 6
                                        color: modelData
                                        border.width: 1
                                        border.color: Theme.alpha(Theme.border, 0.6)
                                    }
                                }
                            }
                        }

                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.sp3
                            anchors.top: parent.top
                            anchors.topMargin: Theme.sp3
                            visible: themeCard.current
                            text: Icons.check
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fsSm
                            color: Theme.accentBright
                        }

                        MouseArea {
                            id: themeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            // Left open: ionixtheme reloads the shell's theme over IPC,
                            // and watching the menu restyle under you is the point of
                            // a live picker.
                            onClicked: Themes.apply(themeCard.modelData)
                        }
                    }
                }
            }
        }

        // ── Footer ──────────────────────────────────────────────────────────
        Item {
            id: footerRow
            width: parent.width
            height: 36

            // In this layout the footer is a strip of its own, edge to edge with the panel's
            // bottom corners. Inside this Item so it does not count toward the
            // height GlassPanel measures.
            Rectangle {
                visible: root.sectionsLayout
                x: -root.padding
                y: -Theme.sp4
                z: -1
                width: root.panelWidth
                height: parent.height + Theme.sp4 + root.padding
                color: Theme.footerFill
                bottomLeftRadius: Theme.rPanel
                bottomRightRadius: Theme.rPanel

                Rectangle {
                    width: parent.width
                    height: 1
                    color: Theme.divider
                }
            }

            Item {
                id: avatarSlot
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 28
                height: 28

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.rRound
                    color: Theme.alpha(Theme.accent, 0.25)
                    border.width: 1
                    border.color: Theme.alpha(Theme.accentBright, 0.35)

                    Text {
                        anchors.centerIn: parent
                        visible: avatarImage.status !== Image.Ready
                        text: Icons.account
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fsIcon
                        color: Theme.accentLight
                    }
                }

                // Empty source when there is no avatar file, so Image never logs a
                // failed load; the glyph above stays visible in that case.
                ClippingRectangle {
                    anchors.fill: parent
                    radius: Theme.rRound
                    color: "transparent"
                    visible: avatarImage.status === Image.Ready

                    Image {
                        id: avatarImage
                        anchors.fill: parent
                        source: SystemInfo.avatar
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        // Decode at display size, not at whatever resolution the
                        // photo happens to be.
                        sourceSize.width: avatarSlot.width * 2
                        sourceSize.height: avatarSlot.height * 2
                    }
                }
            }

            Column {
                anchors.left: avatarSlot.right
                anchors.leftMargin: Theme.sp3
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                Text {
                    text: SystemInfo.displayName
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsMd
                    font.weight: Font.DemiBold
                    color: Theme.textBright
                }

                Text {
                    visible: text !== "" && !root.sectionsLayout
                    text: {
                        const parts = [];
                        // With a real name in the title, the login moves down here
                        // as user@host, so both stay on screen.
                        if (SystemInfo.showsLogin)
                            parts.push(SystemInfo.host !== "" ? `${SystemInfo.user}@${SystemInfo.host}` : SystemInfo.user);
                        else if (SystemInfo.host !== "")
                            parts.push(SystemInfo.host);
                        if (SystemInfo.uptime !== "")
                            parts.push(`up ${SystemInfo.uptime}`);
                        return parts.join("  ·  ");
                    }
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsXs
                    color: Theme.muted
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.sp1

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    // That home page has its own All button by the Pinned header.
                    visible: !root.sectionsLayout
                    icon: root.view === "all" ? Icons.chevronLeft : Icons.grid
                    fontSize: Theme.fsIcon
                    active: root.view === "all"
                    colour: Theme.text
                    tooltip: root.view === "all" ? "Back" : "All applications"
                    onClicked: {
                        searchInput.text = "";
                        root.view = root.view === "all" ? "home" : "all";
                        searchInput.forceActiveFocus();
                    }
                }

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Projects.available
                    icon: root.view === "project-apps" ? Icons.chevronLeft : Icons.project
                    fontSize: Theme.fsIcon
                    active: root.view === "projects" || root.view === "project-apps"
                    colour: Theme.text
                    tooltip: root.view === "project-apps" ? "Back to projects" : "Projects"
                    onClicked: {
                        searchInput.text = "";
                        root.saveFocus = false;
                        root.view = root.view === "projects" ? "home" : "projects";
                        searchInput.forceActiveFocus();
                    }
                }

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: Icons.settings
                    fontSize: Theme.fsIcon
                    active: root.view === "settings"
                    colour: Theme.text
                    tooltip: "Settings"
                    // Search text is cleared for the same reason as the all-apps
                    // button: a non-empty query forces mode to "results", which
                    // would hide the page we just asked for.
                    onClicked: {
                        searchInput.text = "";
                        root.view = root.view === "settings" ? "home" : "settings";
                        searchInput.forceActiveFocus();
                    }
                }

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Config.shortcuts.enabled
                    icon: Icons.keyboard
                    fontSize: Theme.fsIcon
                    colour: Theme.text
                    tooltip: "Keyboard shortcuts"
                    onClicked: {
                        Popouts.close();
                        Shortcuts.toggle();
                    }
                }

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: Themes.available
                    icon: Icons.palette
                    fontSize: Theme.fsIcon
                    active: root.themesOpen
                    colour: Theme.text
                    tooltip: "Desktop theme"
                    onClicked: {
                        root.themesOpen = !root.themesOpen;
                        if (root.themesOpen)
                            root.powerOpen = false;
                    }
                }

                IconButton {
                    id: powerButton
                    anchors.verticalCenter: parent.verticalCenter
                    icon: Icons.shutdown
                    fontSize: Theme.fsIcon
                    active: root.powerOpen
                    colour: root.powerOpen ? Theme.red : Theme.text
                    hoverColour: Theme.red
                    tooltip: "Power"
                    onClicked: {
                        if (root.sectionsLayout) {
                            root.openPowerMenu(powerButton);
                            return;
                        }
                        root.powerOpen = !root.powerOpen;
                        root.armed = "";
                        if (root.powerOpen)
                            root.themesOpen = false;
                    }
                }
            }
        }
    }

    // Declared after `content` so it paints above it, and sized to exactly cover it
    // so GlassPanel's childrenRect measurement is unaffected.
    InlineMenu {
        id: tileMenu

        width: content.width
        height: content.height
        open: root.menuOpen

        onDismissed: root.menuOpen = false
    }

    Timer {
        id: disarm
        interval: 3000
        onTriggered: root.armed = ""
    }

    // ── Views ───────────────────────────────────────────────────────────────

    // The "sections" home page. Same data as the plain one below; the differences are
    // the two section headers with a button at the far end, a tile without a frame and
    // the two-column Recommended list.
    Component {
        id: sectionsHomeView

        Column {
            width: bodyLoader.width
            spacing: Theme.sp3

            Item {
                width: parent.width
                height: 32

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.sp5
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Pinned"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsBase
                    font.weight: Font.DemiBold
                    color: Theme.textBright
                }

                SectionLinkButton {
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.sp5
                    anchors.verticalCenter: parent.verticalCenter
                    label: "All"
                    glyph: Icons.chevronRight
                    onClicked: root.view = "all"
                }
            }

            // Three rows whether or not they are full: the menu keeps its
            // size and the footer stays put as pins come and go.
            Grid {
                width: parent.width
                columns: Config.start.columns
                height: Math.max(implicitHeight, 3 * (Config.start.iconSize + Theme.sp5 * 2 + 26))

                Repeater {
                    model: root.pinnedEntries

                    delegate: AppTile {
                        id: sectionPin
                        required property var modelData

                        width: Math.floor(root.contentWidth / Config.start.columns)
                        iconSize: Config.start.iconSize
                        iconSource: Apps.iconSource(sectionPin.modelData)
                        label: sectionPin.modelData.name
                        running: false

                        onClicked: root.launch(sectionPin.modelData)
                        onRightClicked: root.openMenu(sectionPin.modelData, sectionPin)
                    }
                }
            }

            Item {
                width: parent.width
                height: 32
                visible: root.showProjects

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.sp5
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Projects"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsBase
                    font.weight: Font.DemiBold
                    color: Theme.textBright
                }

                SectionLinkButton {
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.sp5
                    anchors.verticalCenter: parent.verticalCenter
                    label: "All"
                    glyph: Icons.chevronRight
                    onClicked: root.view = "projects"
                }
            }

            Column {
                width: parent.width
                spacing: 1
                visible: root.showProjects

                Repeater {
                    model: root.showProjects ? root.homeProjects : []
                    delegate: projectRow
                }
            }

            Item {
                width: parent.width
                height: 32

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.sp5
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Recommended"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsBase
                    font.weight: Font.DemiBold
                    color: Theme.textBright
                }

                SectionLinkButton {
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.sp5
                    anchors.verticalCenter: parent.verticalCenter
                    label: root.recommendMode === "recent" ? "Frequent" : "Recent"
                    glyph: Icons.chevronRight
                    onClicked: root.recommendMode = root.recommendMode === "recent" ? "frequent" : "recent"
                }
            }

            Grid {
                width: parent.width
                columns: 2
                height: Math.max(implicitHeight, 3 * 56)

                Repeater {
                    model: root.recommendedEntries.length > 0 ? root.recommendedEntries : root.pinnedEntries.slice(0, Config.start.recommendCount)

                    delegate: Rectangle {
                        id: recommended
                        required property var modelData

                        width: Math.floor(root.contentWidth / 2)
                        height: 56
                        radius: Theme.rSm
                        color: recommendedMouse.pressed ? Theme.subtlePressed : (recommendedMouse.containsMouse ? Theme.subtleHover : "transparent")

                        IconImage {
                            id: recommendedIcon
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.sp4
                            anchors.verticalCenter: parent.verticalCenter
                            width: 32
                            height: 32
                            source: Apps.iconSource(recommended.modelData)
                            asynchronous: true
                        }

                        Column {
                            anchors.left: recommendedIcon.right
                            anchors.leftMargin: Theme.sp4
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.sp2
                            anchors.verticalCenter: parent.verticalCenter

                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: recommended.modelData.name
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fsSm
                                color: Theme.textBright
                            }

                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: Apps.subtitleFor(recommended.modelData)
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fsSm
                                color: Theme.muted
                            }
                        }

                        MouseArea {
                            id: recommendedMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: event => {
                                if (event.button === Qt.RightButton)
                                    root.openMenu(recommended.modelData, recommended);
                                else
                                    root.launch(recommended.modelData);
                            }
                        }
                    }
                }
            }
        }
    }

    // A section header's button: a small control-filled rectangle, "All >".
    component SectionLinkButton: Rectangle {
        id: linkButton

        property string label: ""
        property string glyph: ""

        signal clicked

        width: linkRow.implicitWidth + Theme.sp4
        height: 24
        radius: Theme.rSm
        color: linkMouse.pressed ? Theme.subtlePressed : (linkMouse.containsMouse ? Theme.subtleHover : Theme.controlFill)
        border.width: 1
        border.color: Theme.controlStroke

        Row {
            id: linkRow
            anchors.centerIn: parent
            spacing: Theme.sp2

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: linkButton.label
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsSm
                color: Theme.textBright
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: linkButton.glyph
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsXs
                color: Theme.textBright
            }
        }

        MouseArea {
            id: linkMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: linkButton.clicked()
        }
    }

    Component {
        id: homeView

        Column {
            width: bodyLoader.width
            spacing: Theme.sp4

            SectionHeader {
                width: parent.width
                text: root.pinnedEntries.length === 0 ? "Pinned — right-click any app to add one" : "Pinned"
                glyph: Icons.pin

                IconButton {
                    icon: Icons.grid
                    label: "All apps"
                    fontSize: Theme.fsSm
                    colour: Theme.muted
                    horizontalPadding: Theme.sp2
                    onClicked: root.view = "all"
                }
            }

            Grid {
                width: parent.width
                columns: Config.start.columns
                spacing: Theme.sp2
                visible: root.pinnedEntries.length > 0

                Repeater {
                    model: root.pinnedEntries

                    delegate: AppTile {
                        id: pinTile
                        required property var modelData

                        width: root.tileWidth
                        iconSize: Config.start.iconSize
                        iconSource: Apps.iconSource(pinTile.modelData)
                        label: pinTile.modelData.name
                        running: root.runningGroups.some(g => g.entry?.id === pinTile.modelData.id)

                        onClicked: root.launch(pinTile.modelData)
                        onRightClicked: root.openMenu(pinTile.modelData, pinTile)
                    }
                }
            }

            SectionHeader {
                width: parent.width
                visible: root.showProjects
                text: "Projects"
                glyph: Icons.project

                IconButton {
                    icon: Icons.chevronRight
                    label: "All projects"
                    fontSize: Theme.fsSm
                    colour: Theme.muted
                    horizontalPadding: Theme.sp2
                    onClicked: root.view = "projects"
                }
            }

            Column {
                width: parent.width
                spacing: 1
                visible: root.showProjects

                Repeater {
                    model: root.showProjects ? root.homeProjects : []
                    delegate: projectRow
                }
            }

            SectionHeader {
                width: parent.width
                visible: root.runningGroups.length > 0
                text: "Running"
                glyph: Icons.window
            }

            Column {
                width: parent.width
                spacing: 1
                visible: root.runningGroups.length > 0

                Repeater {
                    model: root.runningGroups

                    delegate: ListRow {
                        id: runRow
                        required property var modelData

                        width: parent.width
                        iconSource: runRow.modelData.icon
                        icon: Icons.window
                        title: runRow.modelData.title
                        subtitle: runRow.modelData.count === 1 ? "1 window" : `${runRow.modelData.count} windows`

                        // Focus rather than launch — this row exists precisely so a
                        // second copy is never the accidental outcome.
                        onClicked: root.focusWindow(runRow.modelData.toplevel)
                        onRightClicked: root.openMenu(runRow.modelData.entry, runRow)

                        Text {
                            text: Icons.chevronRight
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fsSm
                            color: Theme.muted
                        }
                    }
                }
            }

            SectionHeader {
                width: parent.width
                visible: root.recommendedEntries.length > 0
                text: root.recommendMode === "recent" ? "Recent" : "Frequent"
                glyph: root.recommendMode === "recent" ? Icons.history : Icons.frequent

                IconButton {
                    icon: root.recommendMode === "recent" ? Icons.frequent : Icons.history
                    label: root.recommendMode === "recent" ? "Frequent" : "Recent"
                    fontSize: Theme.fsSm
                    colour: Theme.muted
                    horizontalPadding: Theme.sp2
                    onClicked: root.recommendMode = root.recommendMode === "recent" ? "frequent" : "recent"
                }
            }

            Grid {
                width: parent.width
                columns: Config.start.columns
                spacing: Theme.sp2
                visible: root.recommendedEntries.length > 0

                Repeater {
                    model: root.recommendedEntries

                    delegate: AppTile {
                        id: recentTile
                        required property var modelData

                        width: root.tileWidth
                        iconSize: Config.start.iconSize
                        iconSource: Apps.iconSource(recentTile.modelData)
                        label: recentTile.modelData.name
                        running: root.runningGroups.some(g => g.entry?.id === recentTile.modelData.id)

                        onClicked: root.launch(recentTile.modelData)
                        onRightClicked: root.openMenu(recentTile.modelData, recentTile)
                    }
                }
            }

            // Only reachable on a fresh profile with no pins and nothing launched.
            Text {
                width: parent.width
                visible: root.pinnedEntries.length === 0 && root.runningGroups.length === 0 && root.recommendedEntries.length === 0 && !root.showProjects
                horizontalAlignment: Text.AlignHCenter
                topPadding: Theme.sp7
                text: "Start typing to search, or open All apps to pin something here."
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsSm
                color: Theme.muted
                wrapMode: Text.Wrap
            }
        }
    }

    // One saved project, on the home page and the Projects page alike. Click
    // jumps to it when it is open and opens it otherwise; right-click is the
    // rest. While being renamed the row is an edit field instead.
    Component {
        id: projectRow

        Item {
            id: projectEntry
            required property var modelData

            readonly property var openOn: Projects.workspaceFor(projectEntry.modelData.name)
            readonly property bool editing: root.renaming === projectEntry.modelData.name

            width: parent ? parent.width : 0
            height: projectHit.implicitHeight

            ListRow {
                id: projectHit
                anchors.fill: parent
                visible: !projectEntry.editing

                icon: Icons.project
                iconColour: projectEntry.openOn ? Theme.accentBright : Theme.accentLight
                title: projectEntry.modelData.name
                subtitle: {
                    const n = projectEntry.modelData.windows;
                    const count = n === 1 ? "1 window" : `${n} windows`;
                    return projectEntry.openOn ? `Open on workspace ${projectEntry.openOn.id}  ·  ${count}` : count;
                }

                onClicked: root.run(() => Projects.focusOrLoad(projectEntry.modelData.name))
                onRightClicked: root.openProjectMenu(projectEntry.modelData, projectHit)

                // No anchors on this one: ListRow's trailing slot sizes itself
                // from childrenRect.
                Row {
                    spacing: Theme.sp1

                    Repeater {
                        model: Projects.iconsFor(projectEntry.modelData, 4)

                        delegate: IconImage {
                            required property var modelData

                            anchors.verticalCenter: parent.verticalCenter
                            width: 16
                            height: 16
                            source: modelData
                            asynchronous: true
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: Theme.sp2
                        text: projectEntry.openOn ? Icons.arrowRight : Icons.chevronRight
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fsSm
                        color: projectEntry.openOn ? Theme.accentBright : Theme.muted
                    }
                }
            }

            InputField {
                id: renameField
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: projectEntry.editing
                placeholder: "New name"

                onVisibleChanged: {
                    if (!visible)
                        return;
                    renameField.text = projectEntry.modelData.name;
                    Qt.callLater(() => {
                        renameField.input.forceActiveFocus();
                        renameField.input.selectAll();
                    });
                }
                onAccepted: {
                    Projects.rename(projectEntry.modelData.name, renameField.text);
                    root.renaming = "";
                    searchInput.forceActiveFocus();
                }
                // Escape cancels the rename rather than closing the menu (the
                // panel lets go of the key meanwhile, see holdEscape).
                Keys.onEscapePressed: event => {
                    root.renaming = "";
                    searchInput.forceActiveFocus();
                    event.accepted = true;
                }
            }
        }
    }

    Component {
        id: projectsView

        Column {
            width: bodyLoader.width
            spacing: Theme.sp3

            SectionHeader {
                width: parent.width
                text: Projects.current === "" ? "Save this workspace" : `This workspace  ·  ${Projects.current}`
                glyph: Icons.save
            }

            Item {
                width: parent.width
                height: saveField.implicitHeight

                InputField {
                    id: saveField
                    anchors.left: parent.left
                    anchors.right: saveButton.left
                    anchors.rightMargin: Theme.sp2
                    placeholder: "Project name"
                    // Prefilled with the workspace's own label, so saving a
                    // project you are working in again is one keystroke.
                    text: Projects.current

                    onAccepted: root.saveProject(saveField.text)
                    Component.onCompleted: {
                        if (!root.saveFocus)
                            return;
                        Qt.callLater(() => {
                            saveField.input.forceActiveFocus();
                            saveField.input.selectAll();
                        });
                    }
                }

                IconButton {
                    id: saveButton
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: Icons.save
                    label: Projects.byName(saveField.text.trim()) ? "Update" : "Save"
                    fontSize: Theme.fsSm
                    colour: saveField.text.trim() === "" ? Theme.muted : Theme.accentLight
                    horizontalPadding: Theme.sp3
                    onClicked: root.saveProject(saveField.text)
                }
            }

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: "Keeps the apps open on this workspace and where their windows are. Opening a project starts them again on a free workspace, labeled with its name."
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsXs
                color: Theme.muted
            }

            SectionHeader {
                width: parent.width
                visible: Projects.list.length > 0
                text: "Saved projects"
                glyph: Icons.project
            }

            Column {
                width: parent.width
                spacing: 1

                Repeater {
                    model: Projects.list
                    delegate: projectRow
                }
            }

            Text {
                width: parent.width
                visible: Projects.list.length === 0
                horizontalAlignment: Text.AlignHCenter
                topPadding: Theme.sp5
                wrapMode: Text.WordWrap
                text: "No projects yet. Name this workspace above to save the first one."
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsSm
                color: Theme.muted
            }
        }
    }

    // A labelled field in a project app's form. Escape is passed up rather
    // than closing the menu (the panel lets go of the key meanwhile, see
    // holdEscape).
    component AppField: Column {
        id: field
        property alias text: fieldInput.text
        property alias input: fieldInput.input
        property alias placeholder: fieldInput.placeholder
        property alias valid: fieldInput.valid
        property string label: ""

        signal accepted
        signal escaped

        spacing: Theme.sp1

        Text {
            text: field.label
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fsXs
            color: Theme.muted
        }

        InputField {
            id: fieldInput
            width: parent.width
            onAccepted: field.accepted()
            Keys.onEscapePressed: event => {
                field.escaped();
                event.accepted = true;
            }
        }
    }

    // One project's apps, each a row that opens a form for how it is started.
    // A capture only knows the command line, not what the app had open — VS
    // Code's folder, a browser profile — so this is where that gets put back.
    Component {
        id: projectAppsView

        Column {
            width: bodyLoader.width
            spacing: Theme.sp3

            SectionHeader {
                width: parent.width
                text: `${root.appsProject}  ·  apps`
                glyph: Icons.project
            }

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: "Opening the project runs each app's command in its folder, then waits for a window of its class. Click an app to change how it starts."
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsXs
                color: Theme.muted
            }

            Column {
                width: parent.width
                spacing: 1

                Repeater {
                    model: Projects.apps
                    delegate: projectAppRow
                }
            }

            Text {
                width: parent.width
                visible: Projects.apps.length === 0
                horizontalAlignment: Text.AlignHCenter
                topPadding: Theme.sp5
                wrapMode: Text.WordWrap
                text: "No apps to show. The project may have been renamed or deleted."
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsSm
                color: Theme.muted
            }
        }
    }

    Component {
        id: projectAppRow

        Column {
            id: appEntry
            required property var modelData

            readonly property bool open: root.appEditing === appEntry.modelData.n
            readonly property bool custom: appEntry.modelData.exec !== ""
            readonly property bool canSave: classField.text.trim() !== ""

            width: parent ? parent.width : 0
            spacing: Theme.sp2
            bottomPadding: appEntry.open ? Theme.sp3 : 0

            // The form is filled when it opens rather than bound, so a refresh
            // landing mid-edit cannot overwrite what is being typed.
            function fill() {
                commandField.text = appEntry.modelData.launch;
                folderField.text = appEntry.modelData.cwd;
                classField.text = appEntry.modelData.class;
                Qt.callLater(() => commandField.input.forceActiveFocus());
            }

            function save() {
                if (appEntry.canSave)
                    root.saveApp(appEntry.modelData, commandField.text, folderField.text, classField.text);
            }

            function cancel() {
                root.appEditing = 0;
                searchInput.forceActiveFocus();
            }

            onOpenChanged: {
                root.appRemoveArmed = 0;
                if (appEntry.open)
                    appEntry.fill();
            }
            // Scrolled to once the form has been laid out, not when it opens.
            onHeightChanged: {
                if (appEntry.open)
                    root.ensureVisible(appEntry);
            }
            Component.onCompleted: {
                if (appEntry.open)
                    appEntry.fill();
            }

            ListRow {
                width: parent.width
                iconSource: Projects.iconsFor({
                    apps: [appEntry.modelData.class]
                }, 1)[0] ?? ""
                icon: Icons.window
                title: appEntry.modelData.class
                subtitle: appEntry.modelData.cwd === "" ? appEntry.modelData.launch : `${appEntry.modelData.launch}  ·  in ${appEntry.modelData.cwd}`
                selected: appEntry.open

                onClicked: root.appEditing = appEntry.open ? 0 : appEntry.modelData.n

                Row {
                    spacing: Theme.sp2

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: appEntry.custom
                        text: "custom"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fsXs
                        color: Theme.accentLight
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: appEntry.open ? Icons.chevronUp : Icons.chevronDown
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fsSm
                        color: Theme.muted
                    }
                }
            }

            Column {
                id: form
                x: Theme.sp3
                width: parent.width - Theme.sp3 * 2
                spacing: Theme.sp2
                visible: appEntry.open

                AppField {
                    id: commandField
                    width: parent.width
                    label: "Command"
                    placeholder: appEntry.modelData.command === "" ? "Shell command that starts it" : appEntry.modelData.command
                    onAccepted: appEntry.save()
                    onEscaped: appEntry.cancel()
                }

                Text {
                    width: parent.width
                    visible: appEntry.custom && appEntry.modelData.command !== ""
                    wrapMode: Text.WordWrap
                    text: `Captured: ${appEntry.modelData.command}  ·  clear the field to go back to it`
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fsXs
                    color: Theme.muted
                }

                AppField {
                    id: folderField
                    width: parent.width
                    label: "Folder"
                    placeholder: "Home folder"
                    onAccepted: appEntry.save()
                    onEscaped: appEntry.cancel()
                }

                AppField {
                    id: classField
                    width: parent.width
                    label: "Window class"
                    placeholder: "Required: the class of the window it opens"
                    valid: appEntry.canSave
                    onAccepted: appEntry.save()
                    onEscaped: appEntry.cancel()
                }

                Item {
                    width: parent.width
                    height: 28

                    IconButton {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        visible: Projects.apps.length > 1
                        horizontalPadding: Theme.sp2
                        icon: Icons.trash
                        label: root.appRemoveArmed === appEntry.modelData.n ? "Click again to remove" : "Remove from project"
                        fontSize: Theme.fsSm
                        colour: root.appRemoveArmed === appEntry.modelData.n ? Theme.red : Theme.muted
                        hoverColour: Theme.red
                        onClicked: {
                            if (root.appRemoveArmed !== appEntry.modelData.n) {
                                root.appRemoveArmed = appEntry.modelData.n;
                                return;
                            }
                            Projects.removeApp(root.appsProject, appEntry.modelData.n);
                            appEntry.cancel();
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.sp3

                        IconButton {
                            horizontalPadding: Theme.sp2
                            label: "Cancel"
                            fontSize: Theme.fsSm
                            colour: Theme.muted
                            onClicked: appEntry.cancel()
                        }

                        IconButton {
                            horizontalPadding: Theme.sp3
                            icon: Icons.check
                            label: "Save"
                            fontSize: Theme.fsSm
                            colour: appEntry.canSave ? Theme.accentLight : Theme.border
                            hoverColour: appEntry.canSave ? Theme.accentBright : Theme.border
                            onClicked: appEntry.save()
                        }
                    }
                }
            }
        }
    }

    Component {
        id: allAppsView

        Column {
            width: bodyLoader.width
            spacing: 1

            Repeater {
                model: root.filteredApps

                delegate: ListRow {
                    id: appRow
                    required property var modelData
                    required property int index

                    width: parent.width
                    iconSource: Apps.iconSource(appRow.modelData)
                    icon: Icons.apps
                    title: appRow.modelData.name
                    subtitle: Apps.subtitleFor(appRow.modelData)
                    selected: root.selectedIndex === appRow.index

                    onSelectedChanged: if (selected)
                        root.ensureVisible(appRow)
                    onClicked: root.launch(appRow.modelData)
                    onRightClicked: root.openMenu(appRow.modelData, appRow)

                    Text {
                        visible: StartState.isPinned(appRow.modelData.id)
                        text: Icons.pin
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fsSm
                        color: Theme.accentLight
                    }
                }
            }
        }
    }

    Component {
        id: resultsView

        Column {
            width: bodyLoader.width
            spacing: 1

            // One delegate carrying both shapes rather than a Loader per row: a
            // Loader would put the row data a `parent` hop away from the thing that
            // needs it, and these two are cheap enough to build both.
            Repeater {
                model: root.resultRows

                delegate: Item {
                    id: resultEntry
                    required property var modelData

                    readonly property bool isHeader: resultEntry.modelData.header !== undefined
                    readonly property var result: resultEntry.modelData.result ?? null

                    width: parent.width
                    height: resultEntry.isHeader ? 28 : hit.implicitHeight

                    SectionHeader {
                        anchors.fill: parent
                        anchors.topMargin: Theme.sp3
                        visible: resultEntry.isHeader
                        text: resultEntry.modelData.header ?? ""
                    }

                    ListRow {
                        id: hit
                        anchors.fill: parent
                        visible: !resultEntry.isHeader

                        iconSource: resultEntry.result?.icon ?? ""
                        icon: resultEntry.result?.glyph ?? ""
                        title: resultEntry.result?.title ?? ""
                        subtitle: resultEntry.result?.subtitle ?? ""
                        selected: !resultEntry.isHeader && root.selectedIndex === resultEntry.modelData.index

                        onSelectedChanged: if (selected)
                            root.ensureVisible(resultEntry)
                        onClicked: root.run(resultEntry.result.activate)

                        Text {
                            visible: hit.selected
                            text: "↵"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fsSm
                            color: Theme.accentBright
                        }
                    }
                }
            }

            Text {
                width: parent.width
                visible: root.results.length === 0
                horizontalAlignment: Text.AlignHCenter
                topPadding: Theme.sp7
                text: `Nothing matches “${root.query}”`
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsSm
                color: Theme.muted
                elide: Text.ElideRight
            }
        }
    }

    Component {
        id: settingsView

        Column {
            width: bodyLoader.width
            spacing: Theme.sp3

            Repeater {
                model: root.settingsGroups

                delegate: Column {
                    id: settingsGroup
                    required property var modelData

                    visible: settingsGroup.modelData.available !== false
                    width: parent.width
                    spacing: 1

                    SectionHeader {
                        width: parent.width
                        text: settingsGroup.modelData.title
                    }

                    Repeater {
                        model: settingsGroup.modelData.rows

                        delegate: ListRow {
                            id: settingRow
                            required property var modelData

                            // Two ways a switch here can be a lie, both worth
                            // saying out loud rather than letting it flip and do
                            // nothing:
                            //
                            //   · config.json sits above settings.json, so a key
                            //     set by hand there can't be moved from here;
                            //   · the module is missing from the bar layout, so
                            //     nothing reads the flag at all.
                            readonly property string moduleName: settingRow.modelData.module ?? ""
                            readonly property bool missing: settingRow.moduleName !== "" && !Config.isModuleInBar(settingRow.moduleName)
                            readonly property bool overridden: Config.isOverridden(settingRow.modelData.section, settingRow.modelData.key)
                            // Something outside the shell has the last word, and says so.
                            readonly property string note: settingRow.modelData.note ?? ""
                            readonly property bool locked: settingRow.missing || settingRow.overridden || settingRow.note !== ""
                            readonly property var current: Config.setting(settingRow.modelData.section, settingRow.modelData.key)
                            readonly property bool value: settingRow.current === true
                            // A row that names a fixed set of values draws a picker
                            // instead of a switch.
                            readonly property var choices: root.choicesOf(settingRow.modelData)
                            // A row that does something instead of holding a value.
                            readonly property bool isAction: (settingRow.modelData.action ?? "") !== ""

                            // A row for something this machine does not have.
                            visible: settingRow.modelData.available !== false
                            width: parent.width
                            icon: settingRow.modelData.glyph
                            // Orange for missing rather than muted: a layout that
                            // dropped the module is a misconfiguration to fix, not
                            // simply a setting someone else owns.
                            iconColour: settingRow.missing ? Theme.orange : (settingRow.overridden || settingRow.note !== "" ? Theme.muted : Theme.accentLight)
                            title: settingRow.modelData.title
                            subtitle: {
                                if (settingRow.missing)
                                    return `Not in your bar layout — add “${settingRow.moduleName}” to modules`;
                                if (settingRow.overridden)
                                    return "Pinned by config.json";
                                if (settingRow.note !== "")
                                    return settingRow.note;
                                return settingRow.modelData.subtitle;
                            }

                            // Clicking the row advances the setting: a switch flips,
                            // a picker steps to the next value and wraps.
                            onClicked: {
                                if (settingRow.isAction) {
                                    Popouts.close();
                                    Link.openPairing();
                                    return;
                                }
                                if (settingRow.locked)
                                    return;
                                const m = settingRow.modelData;
                                if (settingRow.choices.length > 0) {
                                    const i = settingRow.choices.findIndex(c => c.value === settingRow.current);
                                    Config.setSetting(m.section, m.key, settingRow.choices[(i + 1) % settingRow.choices.length].value);
                                } else {
                                    Config.setSetting(m.section, m.key, !settingRow.value);
                                }
                            }

                            // No anchors: ListRow's trailing slot sizes itself from
                            // childrenRect, so a child anchoring back to it loops.
                            // Both controls are declared and the unused one
                            // collapses, rather than being swapped by a Loader, so
                            // the row always has one static trailing item to
                            // measure.
                            TextButton {
                                visible: settingRow.isAction
                                width: visible ? implicitWidth : 0
                                height: visible ? implicitHeight : 0
                                label: "Pair"
                                glyph: Icons.plus
                                onClicked: settingRow.clicked()
                            }

                            Switch {
                                visible: settingRow.choices.length === 0 && !settingRow.isAction
                                width: visible ? implicitWidth : 0
                                height: visible ? implicitHeight : 0
                                checked: settingRow.value
                                enabled: !settingRow.locked
                                onToggled: v => Config.setSetting(settingRow.modelData.section, settingRow.modelData.key, v)
                            }

                            Segmented {
                                visible: settingRow.choices.length > 0
                                width: visible ? implicitWidth : 0
                                height: visible ? implicitHeight : 0
                                options: settingRow.choices
                                value: settingRow.current
                                enabled: !settingRow.locked
                                onPicked: v => Config.setSetting(settingRow.modelData.section, settingRow.modelData.key, v)
                            }
                        }
                    }
                }
            }

            // Whatever the current theme chose to make optional. Kept apart from
            // settingsGroups above rather than folded into it: those are fixed
            // rows this shell owns, these are declared by a file that can change
            // under us and are stored per theme.
            Column {
                width: parent.width
                spacing: 1
                visible: Config.currentTheme !== "" && Config.themeOptions.length > 0

                SectionHeader {
                    width: parent.width
                    text: "Theme options"
                }

                Repeater {
                    model: Config.themeOptions

                    delegate: ListRow {
                        id: optionRow
                        required property var modelData

                        readonly property bool pinned: Config.isThemeOptionPinned(optionRow.modelData)
                        readonly property bool value: Config.themeOption(optionRow.modelData.key) === true

                        width: parent.width
                        // Everything below comes from theme JSON, so none of it is
                        // guaranteed to be there — fall back rather than drawing a
                        // row with an empty glyph or no name.
                        icon: (optionRow.modelData.glyph && optionRow.modelData.glyph !== "") ? optionRow.modelData.glyph : Icons.settings
                        iconColour: optionRow.pinned ? Theme.muted : Theme.accentLight
                        title: optionRow.modelData.title ?? optionRow.modelData.key
                        subtitle: optionRow.pinned ? "Pinned by config.json" : (optionRow.modelData.subtitle ?? "")

                        onClicked: {
                            if (!optionRow.pinned)
                                Config.setThemeOption(optionRow.modelData.key, !optionRow.value);
                        }

                        // No anchors: ListRow's trailing slot sizes itself from
                        // childrenRect, so a child anchoring back to it loops.
                        Switch {
                            checked: optionRow.value
                            enabled: !optionRow.pinned
                            onToggled: v => Config.setThemeOption(optionRow.modelData.key, v)
                        }
                    }
                }
            }

            Text {
                width: parent.width
                topPadding: Theme.sp4
                wrapMode: Text.WordWrap
                text: "Saved to settings.json. Anything you set by hand in config.json wins, and shows here as pinned."
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fsXs
                color: Theme.muted
            }
        }
    }
}
