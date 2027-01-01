#!/usr/bin/env bash
# Run against a built QML tree. Hide the host system bus even if Qt ignores the address override.
set -euo pipefail
qml=$(realpath -e "${1:-build/qml}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/shell.qml" <<'QML'
import QtQuick
import Quickshell
import Caelestia
import Caelestia.Services

ShellRoot {
    property bool second: false
    Component.onCompleted: SessionManager.checkInhibitors("suspend-then-hibernate")
    Connections {
        target: SessionManager
        function onInhibitorsChecked(action, items, error) {
            if (!second) {
                if (error || action !== "suspend-then-hibernate" || items.length)
                    throw new Error("Expected empty inhibitor list")
                second = true
                SessionManager.checkInhibitors("suspend-then-hibernate")
                return
            }
            if (error || action !== "suspend" || items.length !== 1 || items[0].who !== "Test")
                throw new Error("Bad inhibitor response " + error)
            SessionManager.suspend()
        }
    }
    Connections {
        target: Toaster
        function onToastsChanged() {
            if (Toaster.toasts.length && Toaster.toasts[0].message.includes("denied by test")) {
                console.log("Test denial surfaced")
                Qt.quit()
            }
        }
    }
}
QML
cat > "$tmp/mock.py" <<'PY'
from gi.repository import Gio, GLib
import subprocess
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
interface = Gio.DBusNodeInfo.new_for_xml("""
<node><interface name="org.freedesktop.login1.Manager">
<method name="CanHibernate"><arg type="s" direction="out"/></method>
<method name="ListInhibitors"><arg type="a(ssssuu)" direction="out"/></method>
<method name="Suspend"><arg type="b" direction="in"/></method>
</interface></node>""").interfaces[0]

states = iter(["yes", "na"])
locks = iter([[], [("sleep", "Test", "busy", "block", 1, 1)]])

def respond(bus, sender, path, iface, method, params, reply):
    if method == "CanHibernate":
        reply.return_value(GLib.Variant("(s)", (next(states),)))
    elif method == "ListInhibitors":
        reply.return_value(GLib.Variant("(a(ssssuu))", (next(locks),)))
    else:
        reply.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied", "denied by test")

def start(*args):
    proc = subprocess.Popen(["qs", "-p", "/test/shell.qml"])
    GLib.child_watch_add(proc.pid, lambda *_: loop.quit())

bus.register_object("/org/freedesktop/login1", interface, respond)
Gio.bus_own_name_on_connection(bus, "org.freedesktop.login1", Gio.BusNameOwnerFlags.NONE, start)
loop = GLib.MainLoop()
loop.run()
PY
timeout 15 bwrap --unshare-all --die-with-parent --ro-bind /usr /usr --symlink usr/lib /lib \
    --symlink usr/lib /lib64 --symlink usr/bin /bin --ro-bind /etc /etc --dev /dev --proc /proc \
    --tmpfs /tmp --tmpfs /run --ro-bind "$tmp" /test --ro-bind "${qml%/*}" "${qml%/*}" --chdir /tmp \
    --clearenv --setenv HOME /tmp --setenv PATH /usr/bin --setenv QT_QPA_PLATFORM offscreen \
    --setenv QML_IMPORT_PATH "$qml" --setenv XDG_RUNTIME_DIR /run \
    dbus-run-session -- bash -c 'export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"; python3 /test/mock.py' \
    >"$tmp/log" 2>&1 && grep 'Test denial surfaced' "$tmp/log" || { cat "$tmp/log"; exit 1; }
