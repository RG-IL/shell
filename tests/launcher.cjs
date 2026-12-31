// Run with node --test tests/launcher.cjs. No session, network, or clipboard required.
const {test} = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

function load(name) {
    const scope = {};
    const file = __dirname + "/../modules/launcher/services/" + name + ".js";
    vm.runInNewContext(fs.readFileSync(file, "utf8"), scope, {filename: file});
    return scope;
}
const menu = load("MenuModel");
const clip = load("ClipboardModel");
const picker = load("PickerLayout");

test("apps provider receives submenu searches and keeps original entries", () => {
    const app = {name: "Zen", genericName: "Browser"};
    const results = menu.appRows([app]);
    assert.equal(results[0].entry, app);
    assert.equal(results[0].desc, "Browser");
    assert.equal(menu.appRows([]).length, 0);
    const tree = menu.parseJsonc(fs.readFileSync(__dirname + "/../assets/menu/menu.jsonc", "utf8"));
    assert.equal(tree.apps.provider, "apps");
    assert.equal(menu.mergeTrees(tree, {apps: {label: "Programs"}}).apps.provider, "apps");
    assert.equal(menu.searchScore({id:"power.off", label:"Power off", aliases:["halt"]}, "halt"), 40);
    assert.equal(menu.searchScore({id:"power.off", label:"Power off"}, "sleep"), null);
});
test("pins stay first, newest visible clipboard entry gets focus", () => {
    const history = ["5\tnew text", "4\t[[ binary data 8 KiB png 4x4 ]]", "3\tpin"].map((line,i) => clip.parse(line,i,["3"]));
    const rows = clip.visibleItems(history, "all", "");
    assert.equal(rows[0].id, "3");
    assert.equal(rows[clip.newestIndex(rows)].id, "5");
    assert.equal(history[0].id, "5");
    assert.equal(clip.visibleItems(history, "images", "")[0].mime, "image/png");
    assert.equal(clip.visibleItems(history, "misc", "NEW").length, 1);
    assert.equal(clip.newestIndex(clip.visibleItems(history, "all", "missing")), -1);
    assert.equal(clip.deletable(history, "all").map(i=>i.id).join(), "5,4");
    assert.equal(clip.deletable(history, "images").map(i=>i.id).join(), "4");
});
test("remote preview needs consent and only accepts web links", () => {
    for (const url of ["file:///tmp/image.png","data:image/png,xyz","javascript:noop","https://a b"])
        assert.equal(clip.remoteImage(url), false);
    assert.equal(clip.remoteImage("https://example.org/x.png"), true);
    assert.equal(clip.parse("1\thttps://example.org/x.png",0,[]).hasImageUrl,true);
});
test("empty picker results have no header or spacer rows", () => {
    assert.equal(picker.layout([{title:"No results",items:[]}], 4).rows.length,0);
    const grid = picker.layout([{id:"first",title:"Group",items:[1,2,3]}],2);
    assert.equal(grid.rowOf.join(), "1,1,2");
    assert.equal(grid.flat.length,3);
});

test("Quick Chat appears in Trigger with its bundled helper", () => {
    const tree = menu.parseJsonc(fs.readFileSync(__dirname + "/../assets/menu/menu.jsonc", "utf8"));
    assert.equal(tree["trigger.ai"].internal, "ai");
    assert.ok(tree["trigger.ai"].aliases.includes("ai"));
    fs.accessSync(__dirname + "/../assets/menu/bin/launcher-chat", fs.constants.X_OK);
});

test("Quick Chat folds a repeated introduction only when a new section follows", () => {
    const chat = load("ChatPresentation");
    const first = "Start with the first game to learn the familiar characters and story.";
    const second = "The sequel offers more weapons and different routes through the world.";
    const previous = first + "\n\n" + second;
    const intro = previous.replace("familiar", "original").replace("different", "new") + "\n\n";
    const answer = "**Linux:** Both work.\n\n- **First game:** Use Proton.";
    assert.equal((intro + answer).slice(chat.recapLength(previous, intro + answer)), answer);
    assert.equal(chat.recapLength(previous, previous), 0);
    assert.equal(chat.recapLength(previous, first + "\n\n" + answer), 0);
    assert.equal(chat.recapLength(previous, second + "\n\n" + first + "\n\n" + answer), 0);
    assert.equal(chat.markdown(answer), answer);
    assert.equal(chat.markdown("![photo](https://example.org/photo)"), "\\![photo](https://example.org/photo)");
    assert.ok(!chat.markdown("<img src='file:///example'>").includes("<img"));
});

test("Quick Chat preserves literal code and still escapes prose", () => {
    const chat = load("ChatPresentation");
    const code = "Use `<stdio.h>`\n```c\n#include <stdio.h>\n// ![literal]\n```";
    assert.equal(chat.markdown(code + "\n<img>"), code + "\n&lt;img>");
});

test("menu routes enforce ancestor, disabled and power settings", () => {
    const tree = {system: {when: "visible"}, "system.quit": {internal: "logout", disabled: "locked"}};
    const guards = {visible: true};
    const options = {dangerous: false};
    assert.equal(menu.accessible(tree, "system.quit", guards, options), false);
    options.dangerous = true;
    assert.equal(menu.accessible(tree, "system/quit", guards, options), true);
    guards.locked = true;
    assert.equal(menu.accessible(tree, "system.quit", guards, options), false);
    guards.locked = false;
    guards.visible = false;
    assert.equal(menu.accessible(tree, "system.quit", guards, options), false);
});

test("empty menu branches disappear and return with their guarded entries", () => {
    const tree = {setup: {}, "setup.network": {}, "setup.network.qr": {internal: "wifiqr", when: "wifi"},
        "setup.security": {}, "setup.security.sudo": {action: "sudo", when: "available"},
        apps: {provider: "apps"}, empty: {}, "empty.off": {action: "x", enabled: false}};
    const shown = guards => [...menu.visibleIds(tree, guards, {})].sort();
    assert.deepEqual(shown({}), ["apps"]);
    assert.deepEqual(shown({available: true}), ["apps", "setup", "setup.security", "setup.security.sudo"]);
    assert.deepEqual(shown({wifi: true}), ["apps", "setup", "setup.network", "setup.network.qr"]);
    tree["setup.network"].when = "networkAvailable";
    assert.deepEqual(shown({wifi: true}), ["apps"]);
    assert.deepEqual(shown({}), ["apps"]);
});

test("shortcut categories retain cross-category search and dispatch arguments", () => {
    const bindings = [
        {display: "SUPER + 1  → Go to workspace 1", dispatcher: "reference"},
        {display: "SUPER + K  → Screenshot", dispatcher: "exec", arg: "capture region"}
    ];
    assert.deepEqual(Array.from(menu.bindingRows(bindings, "", ""), r => r.category), ["Workspaces", "Capture & clipboard"]);
    assert.equal(menu.bindingRows(bindings, "", "Workspaces")[0].dispatcher, "reference");
    assert.equal(menu.bindingRows(bindings, "screenshot", "")[0].arg, "capture region");
    assert.equal(menu.bindingRows(bindings, "screenshot", "Workspaces").length, 0);
});

test("bundled reminder composer survives menu filtering", () => {
    const tree = menu.parseJsonc(fs.readFileSync(__dirname + "/../assets/menu/menu.jsonc", "utf8"));
    const id = "trigger.reminder.set";
    assert.equal(tree[id].internal, "reminder-set");
    assert.ok(menu.visibleIds(tree, {}, {}).has(id));
    assert.ok(menu.accessible(tree, id, {}, {}));
    tree[id].enabled = false;
    assert.equal(menu.visibleIds(tree, {}, {}).has(id), false);
});

test("route preflight rejects invalid branches but leaves dynamic guards for refresh", () => {
    const tree = {setup: {}, "setup.network": {when: "wifi"}, "setup.network.qr": {internal: "wifiqr"}};
    for (const path of ["unknown", "setup..network", "setup.network.qr", "constructor"])
        assert.equal(menu.canOpenRoute(tree, path, {}), false);
    assert.ok(menu.canOpenRoute(tree, "setup/network", {}));
    assert.equal(menu.accessible(tree, "setup/network", {}, {}), false);
    assert.ok(menu.accessible(tree, "setup/network", {wifi: true}, {}));
    tree.setup.enabled = false;
    assert.equal(menu.canOpenRoute(tree, "setup/network", {}), false);
});

test("capture actions use CLI 2 and stopping cannot start a recording", () => {
    const tree = menu.parseJsonc(fs.readFileSync(__dirname + "/../assets/menu/menu.jsonc", "utf8"));
    const action = id => tree["trigger.capture." + id].action;
    assert.equal(action("screenshot"), "caelestia screenshot region -e");
    assert.equal(action("screenrecord.stop"), "caelestia record stop");
    for (const [id, target] of [["fullscreen", "screen"], ["region", "region"]]) {
        assert.equal(action("screenrecord." + id), "caelestia record start " + target);
        assert.equal(action("screenrecord." + id + "-sound"), "caelestia record start " + target + " -s");
    }
});

test("system font rows are searchable, prioritize the current family and expose restore only after a change", () => {
    const tree = menu.parseJsonc(fs.readFileSync(__dirname + "/../assets/menu/menu.jsonc", "utf8"));
    assert.equal(tree["style.font"].provider, "fonts");
    assert.equal(tree["style.font"].icon, "ink_pen");
    assert.equal(menu.fontIcon("Noto Sans Mono"), "terminal");
    assert.equal(menu.fontIcon("Noto Sans CJK JP"), "translate");
    assert.equal(menu.fontIcon("Liberation Serif"), "auto_stories");
    assert.ok(menu.canOpenRoute(tree, "style/font", {}));
    const data = {families: ["Adwaita Sans", "Rubik"], current: "Rubik", restore: false};
    assert.equal(menu.fontRows(null, "")[0].disabled, true);
    assert.equal(menu.fontRows(data, "")[0].checked, true);
    assert.equal(menu.fontRows(data, "sans")[0].family, "Adwaita Sans");
    assert.equal(menu.fontRows(data, "restore").length, 0);
    data.restore = true;
    assert.equal(menu.fontRows(data, "restore")[0].type, "restoreFont");
    assert.equal(menu.fontRows(data, "missing").length, 0);
});

test("a rejected open cancels an earlier request waiting on guards", () => {
    // Run the actual IPC functions with guard completion deliberately held back.
    const source = fs.readFileSync(__dirname + "/../modules/menuoverlays/MenuOverlays.qml", "utf8");
    const root = {menuRequest: 0};
    const menuTimeout = {start() { this.running = true; }, stop() { this.running = false; }};
    const scope = {
        root, menuTimeout,
        GlobalConfig: {launcher: {enabled: true, menu: {enabled: true}}},
        ShellState: {forActive: () => ({navigation: {menuAvailable: true}})},
        MenuService: {canOpenRoute: route => route === "setup", evalConds() {}}
    };
    for (const name of ["cancelMenuRequest", "open", "openResult"]) {
        const fn = source.match(new RegExp("^([ ]*)function " + name + "\\([^)]*\\)[^{]*\\{[\\s\\S]*?^\\1\\}", "m"))[0];
        root[name] = vm.runInNewContext("(" + fn.replace(/: (string|void)\b/g, "") + ")", scope);
    }
    assert.equal(root.open("setup"), "pending:1");
    assert.equal(root.open("unknown"), "disabled");
    assert.equal(root.openResult("1"), "cancelled");
    assert.equal(root.pendingMenu, null);
    assert.equal(menuTimeout.running, false);
});

test("power prompts separate sleep and shutdown blockers and resolve application icons", () => {
    const power = load("PowerModel");
    const agent = {who: "T3 Code", comm: "systemd-inhibit", what: "idle:sleep", mode: "block"};
    const editor = {who: "Editor", what: "shutdown", mode: "block-weak"};
    const locks = [agent, editor, {what: "sleep", mode: "delay"}, {what: "idle", mode: "block"}];
    assert.deepEqual(power.filterBlockers(locks, "hibernate"), [agent]);
    assert.deepEqual(power.filterBlockers(locks, "reboot"), [editor]);
    assert.equal(power.desktopFor(agent, [{id: "t3code", icon: "t3code"}]).icon, "t3code");
    assert.equal(power.verb(["systemctl", "suspend"]), "suspend");
    assert.equal(power.verb(["custom", "shutdown"]), "");
});

test("background blockers match tray identities even without a desktop entry", () => {
    const power = load("PowerModel");
    const tray = [{id: "T3 Code Beta_status_icon_1", title: ""}, {id: "sync", title: "File Sync"}];
    assert.equal(power.trayFor({who: "T3 Code", comm: "systemd-inhibit"}, tray), tray[0]);
    assert.equal(power.trayFor({comm: "file-sync"}, tray), tray[1]);
    assert.equal(power.trayFor({who: "T3"}, tray), null);
});

test("a tray icon does not imply the blocker has no open window", () => {
    const power = load("PowerModel");
    const agent = {who: "T3 Code", comm: "systemd-inhibit", pid: 123};
    const app = power.desktopFor(agent, [{name: "T3 Code", startupClass: "com.t3tools.T3Code"}]);
    const window = {class: "com.t3tools.T3Code", pid: 456, mapped: true, workspace: {id: 2}};
    assert.equal(power.hasWindow(agent, app, [window]), true);
    assert.equal(power.hasWindow(agent, app, [{...window, mapped: false}]), false);
    assert.equal(power.hasWindow(agent, app, [{class: "editor"}]), false);
});

test("disabled launcher leaves session power commands with the native handler", () => {
    const source = fs.readFileSync(__dirname + "/../modules/session/Content.qml", "utf8");
    const body = source.match(/function exec\(\): void \{([\s\S]*?)\n        \}/)[1];
    const calls = [];
    vm.runInNewContext("(function() {" + body + "})()", {
        Config: {launcher: {enabled: false}}, command: ["suspend"],
        SessionManager: {exec(command) { calls.push(...command); return true; }}
    });
    assert.deepEqual(calls, ["suspend"]);
});

test("power checks use the resolved action and require confirmation for changed blockers", () => {
    const source = fs.readFileSync(__dirname + "/../modules/launcher/services/PowerActions.qml", "utf8");
    const body = source.match(/function checked\(result: var\): void \{([\s\S]*?)\n    \}/)[1];
    const execute = {};
    const calls = [];
    const root = {owner: {launcher: true}, blockers: [], action: "suspend-then-hibernate", clear() { this.owner = null; }};
    const checked = vm.runInNewContext("(function(result) {" + body + "})", {
        root, execute, PowerModel: load("PowerModel"), SessionManager: {exec(command) { calls.push(...command); }}
    });
    assert.throws(() => checked({action: "poweroff", items: []}));
    assert.throws(() => checked({action: "suspend", items: null}));
    checked({action: "suspend", items: []});
    assert.deepEqual(calls, ["suspend"]);
    root.owner = {launcher: true};
    root.action = "suspend-then-hibernate";
    const blocked = pid => checked({action: "suspend", items: [{mode: "block", what: "sleep", pid}]});
    blocked(1);
    blocked(2);
    assert.equal(execute.running, undefined);
    blocked(2);
    assert.equal(execute.running, true);
    assert.deepEqual([...execute.command], ["systemctl", "-i", "suspend"]);
    assert.deepEqual(calls, ["suspend"]);
});
