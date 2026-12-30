// Pure helpers for parsing JSONC menu definitions and merging user overrides
// over the bundled default tree. Kept dependency-free so the logic can be
// tested outside Quickshell as well.

function parseJsonc(text) {
    let out = "";
    let inString = false;
    let escaped = false;

    for (let i = 0; i < text.length; i++) {
        const ch = text[i];
        const next = i + 1 < text.length ? text[i + 1] : "";

        if (inString) {
            out += ch;
            if (escaped) {
                escaped = false;
            } else if (ch === "\\") {
                escaped = true;
            } else if (ch === "\"") {
                inString = false;
            }
            continue;
        }

        if (ch === "\"") {
            inString = true;
            out += ch;
        } else if (ch === "/" && next === "/") {
            i += 2;
            while (i < text.length && text[i] !== "\n")
                i++;
            if (i < text.length)
                out += "\n";
        } else if (ch === "/" && next === "*") {
            out += " ";
            i += 2;
            while (i + 1 < text.length && !(text[i] === "*" && text[i + 1] === "/")) {
                if (text[i] === "\n")
                    out += "\n";
                i++;
            }
            if (i + 1 >= text.length)
                throw new SyntaxError("Unterminated block comment");
            i++;
        } else if (ch === "}" || ch === "]") {
            out = out.replace(/,(\s*)$/, "$1") + ch;
        } else {
            out += ch;
        }
    }

    const tree = JSON.parse(out);
    if (!tree || typeof tree !== "object" || Array.isArray(tree))
        throw new SyntaxError("Expected a menu object");
    return tree;
}

// Merge user entries on top of the bundled defaults. Existing keys are
// shallow-merged so a user can tweak a single field (for example setting
// `enabled: false` or overriding `action`) without copying the full entry.
// New keys from the user file are appended in declaration order.
function mergeTrees(baseTree, userTree) {
    const merged = {};
    if (baseTree && typeof baseTree === "object") {
        for (const key of Object.keys(baseTree)) {
            const entry = baseTree[key];
            if (entry && typeof entry === "object")
                merged[key] = Object.assign({}, entry);
        }
    }

    if (userTree && typeof userTree === "object") {
        for (const key of Object.keys(userTree)) {
            const entry = userTree[key];
            if (!entry || typeof entry !== "object")
                continue;
            if (merged[key])
                merged[key] = Object.assign({}, merged[key], entry);
            else
                merged[key] = Object.assign({}, entry);
        }
    }

    return merged;
}

function shellQuote(value) {
    return `'${String(value ?? "").replace(/'/g, "'\\''")}'`;
}

// Match specific variants before the broader family names.
function fontIcon(family) {
    if (/CJK|Sinhala|Arabic|Hebrew|Devanagari/i.test(family)) return "translate";
    if (/Math/i.test(family)) return "functions";
    if (/Pixel|Arcade|Retro/i.test(family)) return "sports_esports";
    if (/Script|Handwrit|Cursive|Brush/i.test(family)) return "draw";
    if (/Propo/i.test(family)) return "format_letter_spacing";
    if (/Mono|Code|Console/i.test(family)) return "terminal";
    if (/Nerd Font/i.test(family)) return "data_object";
    if (/Serif|Roman|Bookman/i.test(family)) return "auto_stories";
    if (/Sans|Gothic/i.test(family)) return "text_fields";
    return "gesture";
}

function fontRows(data, query) {
    if (!data)
        return [{ label: "Loading fonts…", disabled: true }];
    const rows = [];
    for (const family of data.families) {
        if (!family.toLowerCase().includes(query))
            continue;
        const checked = family === data.current;
        const row = { type: "font", label: family, family, checked, icon: fontIcon(family) };
        if (checked)
            rows.unshift(row);
        else
            rows.push(row);
    }
    if (data.restore && "restore original fonts defaults".includes(query))
        rows.push({ type: "restoreFont", label: "Restore original fonts", icon: "restore" });
    return rows;
}

function appRows(entries) {
    return entries.slice().sort((a, b) => String(a.name).localeCompare(String(b.name))).map(entry => ({
        type: "app",
        entry,
        icon: entry.icon,
        label: entry.name ?? "",
        desc: entry.comment ?? entry.genericName ?? ""
    }));
}

function conditions(nodes) {
    const set = new Set();
    for (const node of nodes) {
        for (const expr of [node.when, node.checked, node.disabled]) {
            if (expr)
                set.add(expr);
        }
    }
    return [...set];
}

function searchScore(node, needle) {
    const label = (node.label ?? "").toLowerCase();
    const leaf = String(node.id).split(".").pop().replace(/[._-]+/g, " ");
    const name = [label, leaf, ...(node.aliases ?? [])].join(" ").toLowerCase();
    const description = (node.desc ?? "").toLowerCase().split(/\s+/);
    if (!needle.split(/\s+/).every(t => name.includes(t) || description.includes(t)))
        return null;
    if (label === needle)
        return String(node.id).includes(".") ? 0 : 2;
    if (label.startsWith(needle))
        return 10;
    if (label.includes(needle))
        return 30;
    return name.includes(needle) ? 40 : 60;
}

if (typeof module !== "undefined") {
    module.exports = {
        parseJsonc: parseJsonc,
        mergeTrees: mergeTrees,
        shellQuote: shellQuote
    };
}

function allowed(name, options) {
    if (name === "clipboard")
        return options.clipboard;
    return options.dangerous || !["logout", "shutdown", "reboot", "poweroff"].includes(name);
}

function accessible(tree, path, guards, options) {
    if (!path)
        return true;
    let id = "";
    for (const part of path.split(/[./]/)) {
        id = id ? id + "." + part : part;
        const node = tree?.[id];
        if (!tree || !part || !Object.prototype.hasOwnProperty.call(tree, id) || !node || node.enabled === false || !allowed(node.internal, options))
            return false;
        if (guards && ((node.when && !guards[node.when]) || (node.disabled && guards[node.disabled])))
            return false;
    }
    return true;
}

// Ignore stale shell conditions during preflight. The fresh pass checks them before opening.
function canOpenRoute(tree, path, options) {
    if (!accessible(tree, path, null, options))
        return false;
    const node = tree[path.replace(/\//g, ".")];
    return !node.action && !node.internal;
}

// Start at visible leaves so an empty branch disappears all the way up.
// Providers populate their own children only when opened.
function visibleIds(tree, guards, options) {
    const visible = new Set();
    for (const [id, node] of Object.entries(tree ?? {})) {
        if (!node || !(node.provider || node.action || node.internal))
            continue;
        if (node.enabled === false || (node.when && !guards[node.when]) || !allowed(node.internal, options))
            continue;
        const parent = id.slice(0, Math.max(0, id.lastIndexOf(".")));
        if (!accessible(tree, parent, guards, options))
            continue;
        let current = id;
        while (current && !visible.has(current)) {
            visible.add(current);
            current = current.slice(0, Math.max(0, current.lastIndexOf(".")));
        }
    }
    return visible;
}

function bindingGroup(label) {
    if (/workspace|scratchpad/i.test(label)) return "Workspaces";
    if (/window|fullscreen|floating|maximize|picture in picture|^focus /i.test(label)) return "Windows";
    if (/volume|media|mute|audio|brightness/i.test(label)) return "Media & brightness";
    if (/clipboard|screenshot|record |color|copy|paste|emoji/i.test(label)) return "Capture & clipboard";
    if (/lock|sleep|session|keyboard|caelestia|notification/i.test(label)) return "System";
    return "Apps & tools";
}

function bindingRows(bindings, query, group) {
    const needle = query.trim().toLowerCase();
    const groups = new Map();
    const rows = [];
    for (const binding of bindings) {
        const [keys, ...parts] = binding.display.split(" → ");
        const label = parts.join(" → ") || binding.display;
        const category = bindingGroup(label);
        if (group && group !== category)
            continue;
        if (!needle && !group) {
            groups.set(category, (groups.get(category) || 0) + 1);
            continue;
        }
        const chord = keys.trim();
        if (!(chord + " " + label + " " + category).toLowerCase().includes(needle))
            continue;
        rows.push({type: "binding", icon: "keyboard", label, desc: binding.dispatcher === "reference" ? chord + " · Shortcut only" : chord,
            dispatcher: binding.dispatcher, arg: binding.arg});
    }
    for (const [category, count] of groups)
        rows.push({type: "submenu", icon: "keyboard", label: category, category, desc: count + (count === 1 ? " shortcut" : " shortcuts")});
    return rows;
}
