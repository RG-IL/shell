pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import Caelestia.State
import qs.services
import qs.utils
import qs.modules.nexus
import "MenuModel.js" as MenuModel

Singleton {
    id: root

    readonly property string bundledMenuDir: `${Quickshell.shellDir}/assets/menu`
    readonly property string bundledBinDir: `${bundledMenuDir}/bin`
    readonly property string userMenuDir: `${Paths.config}/menu`
    readonly property string userBinDir: `${userMenuDir}/bin`

    property var bundledSource: ({
            tree: null,
            error: ""
        })
    property var userSource: ({
            tree: null,
            error: ""
        })
    readonly property var options: ({
        dangerous: GlobalConfig.launcher.enableDangerousActions,
        clipboard: GlobalConfig.launcher.clipboard.enabled
    })

    property var tree: null
    property bool loaded: false
    readonly property string error: [bundledSource.error, userSource.error].filter(Boolean).join("\n")

    property var conds: ({})
    property int condRevision: 0
    property var bindings: []
    property var fontData: null
    readonly property string fontHelper: root.bundledBinDir + "/menu-font"
    readonly property var visibleIds: MenuModel.visibleIds(tree, conds, options)

    property bool _condsQueued: false
    property real _lastCondRun: 0

    signal conditionsReady(bool success)
    signal overlayRequested(string name)

    function rebuildTree(): void {
        root.tree = MenuModel.mergeTrees(root.bundledSource.tree, root.userSource.tree);
        root.loaded = root.bundledSource.tree !== null || root.userSource.tree !== null;
        root.evalConds(true);
    }

    function updateMenuSource(file: FileView, optional: bool, readError = null): void {
        const current = optional ? root.userSource : root.bundledSource;
        let tree = current.tree;
        let message = "";
        if (optional && readError === FileViewError.FileNotFound) {
            tree = null;
        } else if (readError !== null) {
            message = Tr.tr("Could not read menu definition (%1)").arg(readError);
        } else {
            try {
                tree = MenuModel.parseJsonc(file.text());
            } catch (error) {
                message = error.message ?? String(error);
            }
        }

        const next = {
            ready: true,
            tree,
            error: message ? `${file.path}\n${message}` : ""
        };
        if (optional)
            root.userSource = next;
        else
            root.bundledSource = next;
        if (!current.ready || tree !== current.tree)
            root.rebuildTree();
        if (next.error && next.error !== current.error) {
            console.warn(next.error);
            Toaster.toast(Tr.tr("Menu definition error"), next.error, "error");
        }
    }

    function scheduleCondRefresh(): void {
        condRefreshTimer.restart();
    }

    function terminalEnv(): string {
        const term = GlobalConfig.general.apps.terminal;
        if (!term || term.length === 0)
            return "";
        return term.join("\u001f");
    }

    function actionPath(): string {
        return `${root.userBinDir}:${root.bundledBinDir}:$PATH`;
    }

    function rootChildren(): var {
        if (!root.tree)
            return [];
        return Object.entries(root.tree).filter(([, n]) => n && n.enabled !== false).map(([id, n]) => Object.assign({
                id
            }, n));
    }

    function childrenOf(id: string): var {
        const prefix = id ? `${id}.` : "";
        return root.rootChildren().filter(n => root.visibleIds.has(n.id) && n.id.startsWith(prefix) && !n.id.slice(prefix.length).includes("."));
    }

    function nodeAt(path: string): var {
        const fid = path.split("/").join(".");
        const selfNode = fid !== "" && root.tree && root.tree[fid] && root.tree[fid].enabled !== false ? Object.assign({
            id: fid
        }, root.tree[fid]) : null;
        return {
            children: root.childrenOf(fid),
            self: selfNode
        };
    }

    function canOpenRoute(path: string): bool {
        return !root.bundledSource.ready || !root.userSource.ready || MenuModel.canOpenRoute(root.tree, path, root.options);
    }

    function accessible(path: string): bool {
        return (!path || root.visibleIds.has(path.split("/").join("."))) && MenuModel.accessible(root.tree, path, root.conds, root.options);
    }

    function condPasses(cond: var): bool {
        return !cond || root.conds[cond] === true;
    }

    function isChecked(node: var): bool {
        if (node.internal === "toggle-idle")
            return RuntimeState.inhibitIdle;
        if (node.internal === "toggle-dnd")
            return !PersistentState.doNotDisturb;
        return !!node.checked && root.conds[node.checked] === true;
    }

    function isDisabled(node: var): bool {
        return !!node.disabled && root.conds[node.disabled] === true;
    }

    function breadcrumb(route: string, showKeybindings: bool, category: string): string {
        if (showKeybindings)
            return Tr.tr("Keybindings") + (category ? " › " + category : "");
        if (route === "")
            return "";
        const parts = [];
        const segs = route.split(".");
        for (let i = 0; i < segs.length; i++) {
            const fid = segs.slice(0, i + 1).join(".");
            const n = root.tree ? root.tree[fid] : null;
            if (!n)
                break;
            parts.push(n.title ?? n.label ?? fid);
        }
        return parts.join(" › ");
    }

    function rowsForNode(node: var, query: string, expandProvider = false): var {
        if (!root.condPasses(node.when) || !MenuModel.allowed(node.internal, root.options))
            return [];

        const q = query.trim().toLowerCase();

        if (node.provider && !expandProvider && q === "") {
            return [
                {
                    type: "submenu",
                    disabled: root.isDisabled(node),
                    label: node.label ?? "",
                    desc: node.desc ?? "",
                    icon: node.icon ?? "",
                    id: node.id
                }
            ];
        }

        if (node.provider) {
            switch (node.provider) {
            case "fonts":
                return MenuModel.fontRows(root.fontData, q);
            case "apps":
                {
                    return MenuModel.appRows(Apps.search(q));
                }
            case "schemes":
                {
                    const schemes = Schemes.query(`${GlobalConfig.launcher.actionPrefix}scheme ${q}`).slice().sort((a, b) => String(a.name + a.flavour).localeCompare(String(b.name + b.flavour)));
                    return schemes.map(s => ({
                                type: "scheme",
                                label: s.flavour,
                                desc: s.name,
                                schemeName: s.name,
                                flavour: s.flavour
                            }));
                }
            case "wallpapers":
                {
                    return Wallpapers.model.entries.filter(w => q === "" || w.name.toLowerCase().includes(q)).map(w => ({
                                type: "wallpaper",
                                label: w.name,
                                path: w.path
                            }));
                }
            }
            return [];
        }

        const hay = `${node.label ?? ""} ${(node.aliases ?? []).join(" ")} ${node.desc ?? ""}`.toLowerCase();
        const matched = q === "" || hay.includes(q) || q.split("").every(ch => hay.includes(ch));

        if (node.internal) {
            if (!matched)
                return [];
            return [
                {
                    type: "internal",
                    disabled: root.isDisabled(node),
                    label: node.label ?? "",
                    desc: node.desc ?? "",
                    icon: node.icon ?? "",
                    internal: node.internal,
                    checked: root.isChecked(node),
                    toggle: !!node.toggle,
                    id: node.id
                }
            ];
        }

        const kids = root.childrenOf(node.id);
        if (kids.length > 0) {
            if (q === "") {
                return [
                    {
                        type: "submenu",
                        disabled: root.isDisabled(node),
                        label: node.label ?? "",
                        desc: node.desc ?? "",
                        icon: node.icon ?? "",
                        id: node.id
                    }
                ];
            }
            const childRows = [];
            for (const c of kids)
                childRows.push(...root.rowsForNode(c, q, true));
            return childRows;
        }

        if (!matched)
            return [];

        return [
            {
                type: "item",
                label: node.label ?? "",
                desc: node.desc ?? "",
                icon: node.icon ?? "",
                action: node.action ?? "",
                checked: root.isChecked(node),
                toggle: !!node.toggle,
                disabled: root.isDisabled(node),
                id: node.id
            }
        ];
    }

    function parentPathFor(id: string): string {
        const segs = String(id).split(".");
        if (segs.length < 2)
            return "";
        const parts = [];
        for (let i = 0; i < segs.length - 1; i++) {
            const fid = segs.slice(0, i + 1).join(".");
            const n = root.tree ? root.tree[fid] : null;
            if (!n)
                break;
            parts.push(n.title ?? n.label ?? segs[i]);
        }
        return parts.join(" › ");
    }

    function rowsFor(query: string, route: string, showKeybindings: bool, category: string): var {
        if (!root.accessible(route))
            return [];
        if (showKeybindings)
            return MenuModel.bindingRows(root.bindings, query, category);

        const needle = query.trim().toLowerCase();

        // Interactive reminder composer: "@remind <minutes> [message]"
        const rm = query.trim().match(/^@remind(?:\s+(\d+(?:\.\d+)?))?(?:\s+(.+))?$/);
        if (rm && root.accessible("trigger.reminder.set")) {
            const minutes = rm[1];
            const msg = (rm[2] ?? "").replace(/["`$\\]/g, "").trim();
            const base = {
                type: "item",
                icon: "alarm",
                checked: false,
                disabled: false,
                id: "trigger.reminder.compose"
            };
            if (!minutes) {
                return [Object.assign({}, base, {
                        label: Tr.tr("Set a reminder"),
                        desc: Tr.tr("Keep typing: @remind <minutes> <message>"),
                        disabled: true
                    })];
            }
            const dot = minutes.indexOf(".");
            const mins = dot === -1 ? parseInt(minutes, 10) : parseInt(minutes.slice(0, dot), 10);
            const secs = dot === -1 ? 0 : parseInt(minutes.slice(dot + 1), 10);
            if (secs > 59) {
                return [Object.assign({}, base, {
                        label: Tr.tr("Seconds must be below 60"),
                        desc: Tr.tr("The .%1 part is seconds, write %2.%3 instead").arg(minutes.slice(dot + 1)).arg(mins + 1).arg(secs - 60),
                        disabled: true
                    })];
            }
            const totalSeconds = mins * 60 + secs;
            if (totalSeconds === 0) {
                return [Object.assign({}, base, {
                        label: Tr.tr("Duration must be above zero"),
                        desc: "@remind <minutes> <message>",
                        disabled: true
                    })];
            }
            const duration = mins > 0 && secs > 0 ? `${mins}m ${secs}s` : mins > 0 ? `${mins}m` : `${secs}s`;
            return [Object.assign({}, base, {
                    label: msg !== "" ? Tr.tr("%1 in %2").arg(msg).arg(duration) : Tr.tr("%1 reminder").arg(duration),
                    desc: Tr.tr("Enter to set"),
                    action: `menu-reminder ${minutes}${msg !== "" ? ` ${MenuModel.shellQuote(msg)}` : ""}`
                })];
        }

        const node = root.nodeAt(route);
        if (node.self?.provider && node.children.length === 0)
            return root.rowsForNode(node.self, needle, true);

        if (needle === "") {
            const rows = [];
            for (const child of node.children)
                rows.push(...root.rowsForNode(child, ""));
            return rows;
        }

        const fid = route.split("/").join(".");
        const results = [];
        let order = 0;

        function isDirect(id: string): bool {
            if (fid === "")
                return !id.includes(".");
            return id.startsWith(`${fid}.`) && !id.slice(fid.length + 1).includes(".");
        }

        function visit(n: var): void {
            const score = MenuModel.searchScore(n, needle);
            if (score === null)
                return;
            const isSection = !!n.provider || root.childrenOf(n.id).length > 0;
            const s = score + (isSection ? -2 : 0);
            const depth = String(n.id).split(".").length - 1;
            const path = root.parentPathFor(n.id);
            let row;
            if (n.internal) {
                row = {
                    type: "internal",
                    disabled: root.isDisabled(n),
                    label: n.label ?? "",
                    desc: path,
                    icon: n.icon ?? "",
                    internal: n.internal,
                    checked: root.isChecked(n),
                    toggle: !!n.toggle,
                    id: n.id
                };
            } else if (isSection) {
                row = {
                    type: "submenu",
                    disabled: root.isDisabled(n),
                    label: n.label ?? "",
                    desc: path,
                    icon: n.icon ?? "",
                    id: n.id
                };
            } else {
                row = {
                    type: "item",
                    label: n.label ?? "",
                    desc: path,
                    icon: n.icon ?? "",
                    action: n.action ?? "",
                    checked: root.isChecked(n),
                    toggle: !!n.toggle,
                    disabled: root.isDisabled(n),
                    id: n.id
                };
            }
            results.push({
                row,
                direct: isDirect(n.id),
                key: s * 1000 + depth * 25 + order
            });
            order += 1;
        }

        function walk(id: string): void {
            for (const n of root.childrenOf(id)) {
                if (!root.condPasses(n.when) || !MenuModel.allowed(n.internal, root.options))
                    continue;
                visit(n);
                if (!root.isDisabled(n))
                    walk(n.id);
            }
        }
        walk(fid);

        const appsNode = fid === "" && root.tree ? root.tree["apps"] : null;
        if (appsNode?.provider === "apps" && root.accessible("apps")) {
            let i = 0;
            for (const e of Apps.search(needle)) {
                const label = String(e.name ?? "").toLowerCase();
                let s = 80;
                if (label === needle || label.split(/\s+/).includes(needle))
                    s = 0;
                else if (label.startsWith(needle))
                    s = 10;
                else if (label.includes(needle))
                    s = 30;
                else
                    continue;
                results.push({
                    row: {
                        type: "app",
                        entry: e,
                        icon: e.icon,
                        label: e.name ?? "",
                        desc: e.comment ?? e.genericName ?? ""
                    },
                    direct: false,
                    key: (s - 5) * 1000 + 900 * 25 + i
                });
                i += 1;
            }
        }

        results.sort((a, b) => a.key - b.key);
        const here = results.filter(r => r.direct);
        const deeper = results.filter(r => !r.direct);
        const rowsHere = here.map(r => r.row);
        const rowsDeeper = deeper.map(r => r.row);
        if (rowsHere.length > 0 && rowsDeeper.length > 0)
            return [...rowsHere,
                {
                    type: "separator"
                },
                ...rowsDeeper];
        return rowsHere.concat(rowsDeeper);
    }

    function enter(row: var): void {
        if (!row || row.disabled || (row.id && row.id !== "trigger.reminder.compose" && !root.accessible(row.id)))
            return;
        switch (row.type) {
        case "internal":
            root.runInternal(row.internal);
            break;
        case "item":
            if (!row.disabled) {
                root.runAction(row.action);
                root.scheduleCondRefresh();
            }
            break;
        case "font":
        case "restoreFont":
            Quickshell.execDetached(row.type === "font" ? [root.fontHelper, "set", row.family] : [root.fontHelper, "restore"]);
            break;
        case "app":
            Apps.launch(row.entry);
            break;
        case "scheme":
            Colours.setScheme(row.schemeName, row.flavour);
            break;
        case "wallpaper":
            Wallpapers.setWallpaper(row.path);
            break;
        case "binding":
            root.dispatchBinding(row);
            break;
        }
    }

    function runAction(action: string): void {
        if (!action)
            return;
        const term = MenuModel.shellQuote(root.terminalEnv());
        const shellDir = MenuModel.shellQuote(Quickshell.shellDir);
        const pathExport = `export PATH=${MenuModel.shellQuote(`${root.userBinDir}:${root.bundledBinDir}`)}:"$PATH"`;
        Quickshell.execDetached(["bash", "-c", `${pathExport}; export CAELESTIA_TERMINAL_ARGS=${term}; export CAELESTIA_SHELL_DIR=${shellDir}; ${action}`]);
    }

    function runInternal(name: string): void {
        if (!MenuModel.allowed(name, root.options))
            return;
        switch (name) {
        case "speedtest-network":
            root.overlayRequested("speedtest");
            break;
        case "speedtest-disk":
            root.overlayRequested("disktest");
            break;
        case "wifiqr":
            root.overlayRequested("wifiqr");
            break;
        case "about":
            root.runAction("menu-about");
            break;
        case "settings":
            WindowFactory.create();
            break;
        case "toggle-idle":
            RuntimeState.inhibitIdle = !RuntimeState.inhibitIdle;
            root.condRevision += 1;
            break;
        case "toggle-dnd":
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
            root.condRevision += 1;
            break;
        case "mode-light":
            Colours.setMode(ColoursImpl.Light);
            break;
        case "mode-dark":
            Colours.setMode(ColoursImpl.Dark);
            break;
        case "wallpaper-random":
            Wallpapers.setRandom();
            break;
        case "lock":
            Quickshell.execDetached(["loginctl", "lock-session"]);
            break;
        case "suspend":
            SessionManager.suspend();
            break;
        case "hibernate":
            SessionManager.hibernate();
            break;
        case "logout":
            SessionManager.logout();
            break;
        case "reboot":
            SessionManager.reboot();
            break;
        case "shutdown":
            SessionManager.poweroff();
            break;
        }
    }

    function dispatchBinding(row: var): void {
        const d = row.dispatcher ?? "";
        const arg = row.arg ?? "";
        if (!d)
            return;
        if (d === "exec" && arg && !arg.includes(" ")) {
            Quickshell.execDetached(["bash", "-c", arg]);
            return;
        }
        const pathExport = `export PATH=${MenuModel.shellQuote(`${root.userBinDir}:${root.bundledBinDir}`)}:"$PATH"`;
        Quickshell.execDetached(["bash", "-c", `${pathExport}; exec menu-keybindings --dispatch "$1" "$2"`, "menu-dispatch", d, arg]);
    }

    function loadFonts(): void {
        fontProc.running = true;
    }

    function loadBindings(): void {
        const pathExport = `export PATH=${MenuModel.shellQuote(`${root.userBinDir}:${root.bundledBinDir}`)}:"$PATH"`;
        bindingProc.command = ["bash", "-c", `${pathExport}; exec menu-keybindings --records`];
        bindingProc.running = true;
    }

    function evalConds(force = false): void {
        if (!root.bundledSource.ready || !root.userSource.ready)
            return;
        if (condProc.running) {
            root._condsQueued = true;
            return;
        }
        if (!force && Date.now() - root._lastCondRun < 5000)
            return;
        root._condsQueued = false;
        const conds = MenuModel.conditions(root.rootChildren());
        if (conds.length === 0) {
            root.conds = {};
            root.conditionsReady(true);
            return;
        }

        const pathExport = `export PATH=${MenuModel.shellQuote(`${root.userBinDir}:${root.bundledBinDir}`)}:"$PATH"`;
        const script = `${pathExport}\n${conds.map((c, i) => `if ${c} >/dev/null 2>&1; then printf '%s\\t%s\\n' "${i}" true; else printf '%s\\t%s\\n' "${i}" false; fi`).join("\n")}`;
        condProc.collected = "";
        condProc.command = ["bash", "-c", script];
        condProc.condList = conds;
        condProc.running = true;
    }

    Timer {
        id: condRefreshTimer

        interval: 300
        onTriggered: root.evalConds(true)
    }

    FileView {
        id: bundledMenuFile

        path: `${root.bundledMenuDir}/menu.jsonc`
        watchChanges: true
        printErrors: false

        onLoaded: root.updateMenuSource(bundledMenuFile, false)
        onLoadFailed: err => root.updateMenuSource(bundledMenuFile, false, err)
        onFileChanged: reload()
    }

    FileView {
        id: userMenuFile

        path: `${root.userMenuDir}/menu.jsonc`
        watchChanges: true
        printErrors: false

        onLoaded: root.updateMenuSource(userMenuFile, true)
        onLoadFailed: err => root.updateMenuSource(userMenuFile, true, err)
        onFileChanged: reload()
    }

    Process {
        id: condProc

        property var condList: []
        property string collected: ""

        stdout: SplitParser {
            onRead: data => condProc.collected += data + "\n"
        }

        onExited: (exitCode, exitStatus) => {
            if (root._condsQueued) {
                root.evalConds(true);
                return;
            }
            if (exitCode !== 0 || exitStatus !== 0) {
                root.conditionsReady(false);
                return;
            }
            const map = {};
            const lines = condProc.collected.split("\n");
            for (let i = 0; i < lines.length; i++) {
                const fields = lines[i].split("\t");
                if (fields.length < 2)
                    continue;
                map[condProc.condList[Number(fields[0])]] = fields[1].trim() === "true";
            }
            root.conds = map;
            root.condRevision += 1;
            root._lastCondRun = Date.now();
            condProc.collected = "";
            root.conditionsReady(true);
        }
    }

    Process {
        id: fontProc

        command: [root.fontHelper, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.fontData = JSON.parse(text);
                } catch (error) {
                    root.fontData = {families: []};
                    Toaster.toast(Tr.tr("Could not load installed fonts"), String(error), "error");
                }
            }
        }
    }

    Process {
        id: bindingProc

        stdout: StdioCollector {
            onStreamFinished: {
                const rows = [];
                const lines = text.split("\n");
                for (let i = 0; i < lines.length; i++) {
                    const parts = lines[i].split("\t");
                    if (parts.length < 3)
                        continue;
                    rows.push({
                        display: parts[0],
                        dispatcher: parts[1],
                        arg: parts.slice(2).join("\t")
                    });
                }
                root.bindings = rows;
            }
        }
    }
}
