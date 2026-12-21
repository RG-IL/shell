pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.launcher.services
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    required property string initialText
    signal leave
    signal closeChat

    readonly property var models: QuickChatSession.models
    readonly property string modelId: QuickChatSession.modelId
    readonly property var rows: QuickChatSession.rows
    readonly property bool historyOpen: page === "history"

    onHistoryOpenChanged: {
        if (!historyOpen)
            input.forceActiveFocus();
    }
    readonly property string page: QuickChatSession.page
    readonly property string error: QuickChatSession.error
    readonly property bool busy: QuickChatSession.busy

    onRowsChanged: Qt.callLater(showLatest)

    function nameOf(id: string): string {
        return id.replace(/^opencode\//, "").replace(/-free$/, "").replace(/-/g, " ").replace(/\b[a-z]/g, letter => letter.toUpperCase());
    }

    function showLatest(): void {
        view.forceLayout();
        if (view.count)
            view.positionViewAtIndex(view.count - 1, ListView.Beginning);
    }

    function togglePage(target: string): void {
        if (busy)
            return;
        QuickChatSession.error = "";
        QuickChatSession.page = page === target ? "chat" : target;
        if (page === "history")
            QuickChatSession.run("list", {});
        else if (page === "models" && !models.length)
            QuickChatSession.run("models", {});
        else if (page === "chat")
            Qt.callLater(showLatest);
        if (!historyOpen)
            input.forceActiveFocus();
    }

    function select(index: int): void {
        if (busy || index < 0 || index >= view.count)
            return;
        if (page === "models") {
            QuickChatSession.modelId = models[index];
            QuickChatSession.page = "chat";
        }
        input.forceActiveFocus();
    }

    function submit(): void {
        if (busy)
            return;
        if (page !== "chat") {
            select(view.currentIndex);
            return;
        }
        const query = input.text;
        if (!query.trim() || !modelId)
            return;
        input.clear();
        QuickChatSession.append("You", query);
        QuickChatSession.run("ask", {
            session: QuickChatSession.session,
            query,
            model: modelId
        });
    }

    Component.onCompleted: {
        input.text = initialText;
        input.forceActiveFocus();
        QuickChatSession.open();
        Qt.callLater(showLatest);
    }

    Row {
        id: toolbar
        spacing: Tokens.spacing.small

        IconTextButton {
            icon: root.page === "models" ? "expand_less" : "expand_more"
            text: root.modelId ? root.nameOf(root.modelId) : "Models"
            type: IconTextButton.Tonal
            checked: root.page === "models"
            onClicked: root.togglePage("models")
        }
        IconTextButton {
            icon: "history"
            text: "History"
            type: IconTextButton.Tonal
            checked: root.page === "history"
            onClicked: root.togglePage("history")
        }
        IconTextButton {
            icon: root.busy ? "stop_circle" : "edit_square"
            text: root.busy ? "Stop" : "New chat"
            type: IconTextButton.Tonal
            onClicked: {
                if (root.busy) {
                    QuickChatSession.stop();
                    return;
                }
                QuickChatSession.newChat();
                input.clear();
                input.forceActiveFocus();
            }
        }
    }

    Loader {
        active: root.historyOpen
        focus: active
        anchors.top: toolbar.bottom
        anchors.topMargin: Tokens.spacing.medium
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        sourceComponent: QuickChatHistory {
            onBack: root.togglePage("history")
        }
    }

    ListView {
        id: view
        visible: !root.historyOpen
        anchors.top: toolbar.bottom
        anchors.bottom: status.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: Tokens.spacing.medium
        anchors.bottomMargin: Tokens.spacing.small
        clip: true
        spacing: Tokens.spacing.small
        model: root.page === "models" ? root.models : root.historyOpen ? [] : root.rows

        delegate: StyledRect {
            id: row
            required property var modelData
            required property int index
            readonly property bool chat: root.page === "chat"
            readonly property bool activity: chat && !!modelData.steps
            readonly property bool answer: chat && modelData.label === "Final answer"
            property bool expanded: activity && modelData.expanded
            width: view.width
            height: copy.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.medium
            border.width: answer ? 1 : 0
            border.color: Qt.alpha(Colours.palette.m3primary, 0.42)
            color: activity ? Colours.palette.m3secondaryContainer : answer ? Qt.tint(Colours.palette.m3surfaceContainer, Qt.alpha(Colours.palette.m3primary, hover.hovered ? 0.16 : 0.08)) : hover.hovered || (!chat && ListView.isCurrentItem) ? Colours.palette.m3surfaceContainerHigh : Colours.palette.m3surfaceContainer

            HoverHandler {
                id: hover
            }
            TapHandler {
                onTapped: {
                    if (row.activity) {
                        row.expanded = !row.expanded;
                        row.modelData.expanded = row.expanded;
                    } else if (row.chat)
                        Quickshell.clipboardText = row.modelData.body;
                    else
                        root.select(row.index);
                }
            }
            Column {
                id: copy
                x: Tokens.padding.medium
                y: Tokens.padding.medium
                width: parent.width - x * 2
                spacing: Tokens.spacing.small
                Row {
                    visible: row.chat
                    spacing: Tokens.spacing.small
                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: row.activity || row.answer
                        text: row.activity ? "terminal" : "check_circle"
                        color: heading.color
                        fill: row.answer ? 1 : 0
                    }
                    StyledText {
                        id: heading
                        anchors.verticalCenter: parent.verticalCenter
                        text: {
                            if (!row.activity)
                                return row.modelData.label || "";
                            const n = row.modelData.calls;
                            return n ? n + (n === 1 ? " tool call" : " tool calls") : "Intermediate steps";
                        }
                        color: row.activity ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3primary
                        font: Tokens.font.label.medium
                    }
                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: row.activity
                        text: row.expanded ? "expand_less" : "expand_more"
                        color: heading.color
                    }
                }
                Repeater {
                    model: row.activity && row.expanded ? row.modelData.steps : []
                    delegate: StyledText {
                        required property var modelData
                        width: copy.width
                        wrapMode: Text.Wrap
                        color: Colours.palette.m3onSecondaryContainer
                        text: (modelData.label === "Tool" ? "› " : "") + modelData.body
                    }
                }
                StyledText {
                    visible: !row.activity
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: row.chat ? row.modelData.body || "" : root.nameOf(String(row.modelData))
                    font: Tokens.font.body.medium
                }
            }
        }
    }

    Column {
        anchors.centerIn: view
        visible: !root.historyOpen && view.count === 0 && !root.busy
        spacing: Tokens.spacing.small
        MaterialIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.page === "chat" ? "auto_awesome" : "neurology"
            color: Colours.palette.m3primary
            fontStyle: Tokens.font.icon.extraLarge
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.page === "chat" ? "Ask OpenCode" : "No free models"
            font: Tokens.font.body.large
        }
        StyledText {
            visible: root.page === "chat"
            text: "What’s taking up space in my Downloads folder?"
            color: Colours.palette.m3onSurfaceVariant
        }
    }

    StyledText {
        id: status
        visible: !root.historyOpen
        anchors.bottom: input.top
        anchors.bottomMargin: Tokens.spacing.small
        width: parent.width
        wrapMode: Text.Wrap
        maximumLineCount: 3
        elide: Text.ElideRight
        text: root.error || (root.busy ? "Working…" : root.page !== "chat" ? "Choose a free OpenCode model" : (root.rows.length ? "Click a message to copy" : ""))
        color: root.error ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
    }

    IconButton {
        id: send
        visible: !root.historyOpen
        anchors.right: parent.right
        anchors.verticalCenter: input.verticalCenter
        icon: "arrow_upward"
        implicitHeight: input.height
        isRound: true
        disabled: !input.text.trim() || root.busy || !root.modelId || root.page !== "chat"
        onClicked: root.submit()
    }

    SearchBar {
        id: input
        visible: !root.historyOpen
        implicitWidth: parent.width
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: send.left
        anchors.rightMargin: Tokens.spacing.small
        searchIcon.text: "chat_bubble"
        crumbText: "AI"
        placeholderText: "Ask a question…"
        onCrumbClicked: root.leave()
        onAccepted: root.submit()
        Keys.onEscapePressed: {
            if (root.page !== "chat")
                root.togglePage(root.page);
            else
                root.closeChat();
        }
        Keys.onUpPressed: view.decrementCurrentIndex()
        Keys.onDownPressed: view.incrementCurrentIndex()
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Backspace && !text && !root.busy) {
                root.leave();
            } else {
                event.accepted = false;
                return;
            }
            event.accepted = true;
        }
    }
}
