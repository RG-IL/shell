pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "ChatPresentation.js" as Presentation

// The launcher unloads its contents on close. Keep the conversation and
// any running request here until the user switches chats or starts a new one.
Singleton {
    id: root

    property var models: []
    property string modelId: ""
    property string session: ""
    property var rows: []
    property var sessions: []
    property string page: "chat"
    property string request: ""
    property string error: ""
    property string modelError: ""
    property string operation: ""
    readonly property bool loadingModels: operation === "models"
    readonly property bool answering: busy && operation === "ask"
    readonly property bool busy: worker.running

    function open(): void {
        page = "chat";
        if (!busy)
            run("models", {});
    }

    function newChat(): void {
        session = "";
        rows = [];
        page = "chat";
        error = "";
    }

    function stop(): void {
        worker.running = false;
    }

    function run(action: string, extra: var): void {
        if (busy)
            return;
        operation = action;
        modelError = "";
        if (!loadingModels)
            error = "";
        request = JSON.stringify(Object.assign({
            action: action
        }, extra));
        worker.running = true;
    }

    function addRow(items: var, entry: var): void {
        if (entry.label === "Final answer") {
            for (let i = items.length - 1; i >= 0; --i) {
                if (items[i].label === "Final answer") {
                    entry.recap = Presentation.recapLength(items[i].body, entry.body);
                    break;
                }
            }
        }
        if (entry.label !== "Step" && entry.label !== "Tool") {
            items.push(entry);
            return;
        }
        let group = items[items.length - 1];
        if (!group?.steps) {
            group = {
                steps: [],
                calls: 0,
                expanded: false
            };
            items.push(group);
        }
        group.steps.push(entry);
        if (entry.label === "Tool")
            group.calls++;
    }

    function append(label: string, body: string): void {
        const items = rows.slice();
        addRow(items, {
            label,
            body
        });
        rows = items;
    }

    function reportError(message: string): void {
        if (loadingModels)
            modelError = message;
        else
            error = message;
    }

    function receive(data: var): void {
        if (data.error)
            reportError(data.error);
        if (data.models) {
            models = data.models;
            if (!models.includes(modelId))
                modelId = models[0] || "";
            if (!modelId)
                modelError = "No free OpenCode models found.";
        }
        if (data.sessions)
            sessions = data.sessions;
        if (data.deleted) {
            sessions = sessions.filter(chat => chat.id !== data.deleted);
            if (session === data.deleted) {
                session = "";
                rows = [];
            }
        }
        if (data.session)
            session = data.session;
        if (data.rows) {
            const items = [];
            for (const entry of data.rows)
                addRow(items, entry);
            rows = items;
            page = "chat";
        }
        if (data.body)
            append(data.label, data.body);
    }

    Process {
        id: worker
        command: [Quickshell.shellPath("assets/menu/bin/launcher-chat")]
        stdinEnabled: true
        onStarted: {
            write(root.request + "\n");
            stdinEnabled = false;
        }
        stdout: SplitParser {
            onRead: data => root.receive(JSON.parse(data))
        }
        onExited: code => {
            stdinEnabled = true;
            if (code !== 0)
                root.reportError("Chat stopped.");
        }
    }
}
