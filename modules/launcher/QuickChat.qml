pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Scheme
import Quickshell
import qs.modules.launcher.services
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import "services/ChatPresentation.js" as Presentation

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
    readonly property string error: QuickChatSession.error || QuickChatSession.modelError
    readonly property bool busy: QuickChatSession.busy
    readonly property bool loading: busy && !QuickChatSession.answering

    readonly property bool compact: page === "chat" && !rows.length
    readonly property real toolbarWidth: modelButton.width + historyButton.width + newButton.width + toolbar.spacing * 3

    implicitWidth: compact ? Math.max(440, toolbarWidth) : Tokens.sizes.launcher.itemWidth
    implicitHeight: compact ? toolbar.height + Tokens.spacing.medium + input.height + (error ? status.height + status.anchors.bottomMargin : 0) : 540 - Tokens.padding.large * 2

    onRowsChanged: Qt.callLater(showLatest)

    function nameOf(id: string): string {
        return id.replace(/^opencode\//, "").replace(/-free$/, "").replace(/-/g, " ").replace(/\b[a-z]/g, letter => letter.toUpperCase());
    }

    function showLatest(): void {
        view.forceLayout();
        if (view.count && page === "chat") {
            view.positionViewAtEnd();
            view.forceLayout();
            view.positionViewAtIndex(view.count - 1, ListView.Beginning);
        }
    }

    function togglePage(target: string): void {
        if (busy)
            return;
        QuickChatSession.error = "";
        QuickChatSession.page = page === target ? "chat" : target;
        if (page === "history")
            QuickChatSession.run("list", {});
        else if (page === "models")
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
            Qt.callLater(showLatest);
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
            id: modelButton
            icon: root.page === "models" ? "expand_less" : "expand_more"
            text: root.modelId ? root.nameOf(root.modelId) : "Models"
            type: IconTextButton.Tonal
            checked: root.page === "models"
            onClicked: root.togglePage("models")
        }
        Item {
            width: Math.max(0, root.width - root.toolbarWidth)
            height: 1
        }
        IconTextButton {
            id: historyButton
            icon: "history"
            text: "History"
            type: IconTextButton.Text
            checked: root.page === "history"
            onClicked: root.togglePage("history")
        }
        IconTextButton {
            id: newButton
            disabled: root.loading
            icon: root.loading ? "hourglass_top" : QuickChatSession.answering ? "stop_circle" : "edit_square"
            text: root.loading ? "Loading…" : QuickChatSession.answering ? "Stop" : "New chat"
            type: IconTextButton.Tonal
            onClicked: {
                if (QuickChatSession.answering) {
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
        visible: !root.historyOpen && !root.compact
        anchors.top: toolbar.bottom
        anchors.bottom: status.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: root.compact ? 0 : Tokens.spacing.medium
        anchors.bottomMargin: root.compact ? 0 : Tokens.spacing.small
        clip: true
        spacing: Tokens.spacing.small
        model: root.page === "models" ? root.models : root.historyOpen ? [] : root.rows

        StyledScrollBar.vertical: StyledScrollBar {
            flickable: view
        }

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool chat: root.page === "chat"
            readonly property bool activity: chat && !!modelData.steps
            readonly property bool answer: chat && modelData.label === "Final answer"
            readonly property bool question: chat && modelData.label === "You"
            property bool expanded: activity && modelData.expanded

            width: view.width - Tokens.spacing.medium
            height: answer ? reply.height : bubble.height + bubble.y

            Loader {
                id: reply
                width: parent.width
                active: row.answer
                sourceComponent: QuickChatAnswer {
                    message: row.modelData
                }
            }

            StyledRect {
                id: bubble
                y: row.question && row.index > 0 ? Tokens.spacing.large : 0
                visible: !row.answer
                anchors.right: parent.right
                width: row.question ? Math.min(row.width * 0.86, body.implicitWidth + Tokens.padding.medium * 2) : row.width
                height: content.implicitHeight + Tokens.padding.medium * 2
                radius: Tokens.rounding.medium
                color: row.question ? Colours.palette.secondaryContainer : hover.hovered || (!row.chat && row.ListView.isCurrentItem) ? Colours.palette.surfaceContainerHigh : Colours.palette.surfaceContainer

                HoverHandler {
                    id: hover
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    onTapped: {
                        if (row.activity) {
                            row.expanded = !row.expanded;
                            row.modelData.expanded = row.expanded;
                        } else if (row.question)
                            Quickshell.clipboardText = row.modelData.body;
                        else
                            root.select(row.index);
                    }
                }
                Column {
                    id: content
                    x: Tokens.padding.medium
                    y: Tokens.padding.medium
                    width: parent.width - x * 2
                    spacing: Tokens.spacing.medium

                    Row {
                        visible: row.activity
                        spacing: Tokens.spacing.small
                        MaterialIcon {
                            text: "terminal"
                            color: heading.color
                        }
                        StyledText {
                            id: heading
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                const n = row.modelData.calls;
                                return n ? n + (n === 1 ? " tool call" : " tool calls") : "Intermediate steps";
                            }
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.label.medium
                        }
                        MaterialIcon {
                            text: row.expanded ? "expand_less" : "expand_more"
                            color: heading.color
                        }
                    }
                    Repeater {
                        model: row.activity && row.expanded ? row.modelData.steps : []
                        delegate: StyledText {
                            required property var modelData
                            width: content.width
                            wrapMode: Text.Wrap
                            textFormat: modelData.label === "Tool" ? Text.PlainText : Text.MarkdownText
                            text: modelData.label === "Tool" ? "› " + modelData.body : Presentation.markdown(modelData.body)
                        }
                    }
                    StyledText {
                        id: body
                        visible: !row.activity && !row.answer
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: row.chat ? row.modelData.body || "" : root.nameOf(String(row.modelData))
                        color: row.question ? Colours.palette.onSecondaryContainer : Colours.palette.onSurface
                        font: Tokens.font.body.small
                    }
                }
            }
        }
    }

    StyledText {
        anchors.centerIn: view
        visible: root.page === "models" && !view.count && !root.busy
        text: "No free models"
        font: Tokens.font.body.large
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
        text: root.error || (QuickChatSession.answering && !root.compact ? "Working…" : !root.busy && root.page !== "chat" ? "Choose a free OpenCode model" : "")
        color: root.error ? Colours.palette.error : Colours.palette.onSurfaceVariant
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
        placeholderText: root.rows.length ? "Ask a follow-up…" : "Ask OpenCode…"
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
