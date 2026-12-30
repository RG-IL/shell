const labels = {
    suspend: "suspend",
    "suspend-then-hibernate": "suspend then hibernate",
    hibernate: "hibernate",
    reboot: "reboot",
    poweroff: "shut down"
};

function verb(command) {
    const key = command.length === 1 ? command[0] : command.length === 2 && command[0] === "systemctl" ? command[1] : "";
    if (key === "shutdown")
        return "poweroff";
    if (key === "suspendThenHibernate")
        return "suspend-then-hibernate";
    return Object.prototype.hasOwnProperty.call(labels, key) ? key : "";
}

function filterBlockers(items, action) {
    const kind = ["poweroff", "reboot"].includes(action) ? "shutdown" : "sleep";
    return items.filter(item => ["block", "block-weak"].includes(item.mode) && item.what.split(":").includes(kind))
        .sort((a, b) => a.pid - b.pid);
}

function normalize(name) {
    return (name || "").toLowerCase().replace(/[ ._-]/g, "");
}

function trayFor(item, trayItems) {
    // Electron adds an instance suffix and may include the release channel.
    for (const key of [normalize(item.who), normalize(item.comm)]) {
        if (!key)
            continue;
        const match = trayItems.find(tray => {
            const id = (tray.id || "").replace(/_status_icon_\d+$/i, "");
            return normalize(tray.title) === key || normalize(id) === key ||
                normalize(id.replace(/ (beta|nightly|stable)$/i, "")) === key;
        });
        if (match)
            return match;
    }
    return null;
}

function desktopFor(item, apps) {
    for (const key of [normalize(item.who), normalize(item.comm)]) {
        if (!key)
            continue;
        const entry = apps.find(app => normalize(app.name) === key || normalize(app.id) === key || normalize(app.startupClass) === key);
        if (entry)
            return entry;
    }
    return null;
}

function hasWindow(item, app, windows) {
    const keys = [item.who, item.comm, app?.id, app?.startupClass].map(normalize).filter(Boolean);
    return windows.some(win => {
        if (!win || win.mapped === false)
            return false;
        if (item.pid && item.pid === win.pid)
            return true;
        return [win.class, win.initialClass].some(id => id &&
            (keys.includes(normalize(id)) || keys.includes(normalize(id.split(".").pop()))));
    });
}
