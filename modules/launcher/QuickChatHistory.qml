pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.modules.launcher.services
import qs.services

Item {
    id: root

    signal back
    property string pendingDelete: ""
    readonly property bool busy: QuickChatSession.busy
    readonly property string query: search.text.trim().toLowerCase()

    function matches(): var {
        const titles = [];
        const messages = [];
        for (const chat of QuickChatSession.sessions) {
            if (!query || chat.title.toLowerCase().includes(query)) {
                titles.push(chat);
                continue;
            }
            for (const message of chat.messages) {
                const line = message.replace(/\s+/g, " ");
                const hit = line.toLowerCase().indexOf(query);
                if (hit < 0)
                    continue;
                const start = Math.max(0, hit - 32);
                messages.push({
                    id: chat.id,
                    title: chat.title,
                    date: chat.date,
                    snippet: (start ? "…" : "") + line.slice(start, hit + query.length + 100)
                });
                break;
            }
        }
        return titles.concat(messages);
    }

    function openChat(id: string): void {
        if (!busy && !pendingDelete)
            QuickChatSession.run("load", {
                session: id
            });
    }

    function removeChat(id: string): void {
        if (!busy && pendingDelete === id) {
            pendingDelete = "";
            QuickChatSession.run("delete", {
                session: id
            });
        }
    }

    ListView {
        id: list
        anchors.top: parent.top
        anchors.bottom: status.top
        anchors.bottomMargin: Tokens.spacing.small
        width: parent.width
        clip: true
        spacing: Tokens.spacing.small
        model: root.matches()
        onModelChanged: currentIndex = count ? 0 : -1

        delegate: StyledRect {
            id: row
            required property var modelData
            readonly property bool confirming: root.pendingDelete === modelData.id
            width: list.width
            height: details.implicitHeight + Tokens.padding.medium * 2
            radius: Tokens.rounding.medium
            color: row.confirming ? Colours.palette.m3errorContainer : hover.hovered || ListView.isCurrentItem ? Colours.palette.m3surfaceContainerHigh : Colours.palette.m3surfaceContainer

            HoverHandler {
                id: hover
            }
            Column {
                id: details
                x: Tokens.padding.medium
                y: Tokens.padding.medium
                width: controls.x - x * 2
                spacing: Tokens.spacing.small
                StyledText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: row.modelData.title
                    color: row.confirming ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSurface
                    font: Tokens.font.body.medium
                }
                StyledText {
                    width: parent.width
                    elide: Text.ElideRight
                    text: row.confirming ? "Permanently delete from OpenCode?" : row.modelData.date
                    color: row.confirming ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSurfaceVariant
                }
                StyledText {
                    visible: !!row.modelData.snippet && !row.confirming
                    width: parent.width
                    text: row.modelData.snippet || ""
                    elide: Text.ElideRight
                    color: Colours.palette.m3primary
                }
            }
            MouseArea {
                anchors.left: parent.left
                anchors.right: controls.left
                height: parent.height
                enabled: !root.busy
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.pendingDelete)
                        root.pendingDelete = "";
                    else
                        root.openChat(row.modelData.id);
                }
            }
            Row {
                id: controls
                anchors.right: parent.right
                anchors.rightMargin: Tokens.padding.medium
                anchors.verticalCenter: parent.verticalCenter
                spacing: Tokens.spacing.small
                IconButton {
                    visible: !row.confirming
                    icon: "delete"
                    type: IconButton.Text
                    disabled: root.busy
                    onClicked: root.pendingDelete = row.modelData.id
                }
                // Keep Cancel under the trash icon in case of a double click.
                TextButton {
                    visible: row.confirming
                    text: "Delete"
                    inactiveColour: Colours.palette.m3error
                    inactiveOnColour: Colours.palette.m3onError
                    onClicked: root.removeChat(row.modelData.id)
                }
                TextButton {
                    visible: row.confirming
                    text: "Cancel"
                    type: TextButton.Tonal
                    onClicked: root.pendingDelete = ""
                }
            }
        }
    }

    StyledText {
        anchors.centerIn: list
        visible: !list.count && !root.busy
        text: root.query ? "No matching chats" : "No previous chats"
        font: Tokens.font.body.medium
    }

    StyledText {
        id: status
        anchors.bottom: search.top
        anchors.bottomMargin: Tokens.spacing.small
        width: parent.width
        wrapMode: Text.Wrap
        text: QuickChatSession.error || (root.busy ? "Working…" : "")
        color: QuickChatSession.error ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
    }

    SearchBar {
        id: search
        anchors.bottom: parent.bottom
        implicitWidth: parent.width
        width: parent.width
        crumbText: "History"
        placeholderText: "Search titles and messages…"
        onTextChanged: root.pendingDelete = ""
        onCrumbClicked: root.back()
        onAccepted: {
            if (list.currentItem)
                root.openChat(list.currentItem.modelData.id);
        }
        Keys.onEscapePressed: {
            if (root.pendingDelete)
                root.pendingDelete = "";
            else
                root.back();
        }
        Keys.onUpPressed: list.decrementCurrentIndex()
        Keys.onDownPressed: list.incrementCurrentIndex()
        Component.onCompleted: forceActiveFocus()
    }
}
