pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import qs.services
import qs.utils
import Caelestia
import Caelestia.Services
import qs.components
import "PowerModel.js" as PowerModel

Singleton {
    id: root

    property ScreenState owner
    property bool fromSession
    property string action
    property var blockers: []
    readonly property string label: PowerModel.labels[action] ?? ""
    readonly property string title: action === "poweroff" ? "Shutdown" : label.charAt(0).toUpperCase() + label.slice(1)
    readonly property var rows: {
        if (!blockers.length)
            return [];
        const apps = DesktopEntries.applications.values;
        const trayItems = SystemTray.items.values;
        const windows = Hypr.toplevels.values.map(t => t.lastIpcObject);
        return blockers.map(b => {
            const tray = PowerModel.trayFor(b, trayItems);
            const app = PowerModel.desktopFor(b, apps);
            const name = b.who || tray?.title || b.comm || "Unknown application";
            return {
                label: name,
                inTray: !!tray && !PowerModel.hasWindow(b, app, windows),
                desc: b.why || "No reason given",
                source: (tray && Icons.getTrayIcon(tray.id, tray.icon)) || Quickshell.iconPath(app?.icon || "", true)
            };
        });
    }

    function request(screen: ScreenState, command: list<string>): bool {
        const verb = PowerModel.verb(command);
        if (!verb || !screen.navigation.menuAvailable)
            return false;
        if (check.running || execute.running || root.owner)
            return true;
        root.fromSession = screen.session && !screen.launcher;
        root.action = verb;
        root.owner = screen;
        check.running = true;
        return true;
    }

    function clear(): void {
        root.blockers = [];
        root.owner = null;
    }

    function confirm(): void {
        if (root.owner && root.blockers.length && !check.running)
            check.running = true;
    }

    function checked(current: var): void {
        const screen = root.owner;
        if (!screen)
            return;
        const forced = current.length > 0 && JSON.stringify(current) === JSON.stringify(root.blockers);
        if (current.length && !forced) {
            screen.session = false;
            if (!screen.launcher)
                screen.navigation.openMenu("system");
            root.blockers = current;
            screen.launcher = true;
            return;
        }
        root.clear();
        screen.launcher = false;
        if (!forced && root.action === "suspend-then-hibernate") {
            SessionManager.suspendThenHibernate();
            return;
        }
        execute.command = ["systemctl", "--check-inhibitors=" + (forced ? "no" : "yes"), root.action];
        execute.running = true;
    }

    Connections {
        target: root.owner
        function onLauncherChanged(): void {
            if (root.owner && !root.owner.launcher)
                root.clear();
        }
    }

    Process {
        id: check
        command: ["systemd-inhibit", "--list", "--json=short", "--no-pager"]
        stdout: StdioCollector { id: result }
        onExited: code => {
            if (!root.owner)
                return;
            try {
                if (code !== 0)
                    throw new Error("systemd-inhibit failed");
                root.checked(PowerModel.filterBlockers(JSON.parse(result.text), root.action));
            } catch (error) {
                root.clear();
                Toaster.toast("Could not check blockers", String(error), "error");
            }
        }
    }

    Process {
        id: execute
        stderr: StdioCollector { id: failure }
        onExited: code => {
            if (code !== 0)
                Toaster.toast("Could not " + root.label, failure.text.trim(), "error");
        }
    }
}
