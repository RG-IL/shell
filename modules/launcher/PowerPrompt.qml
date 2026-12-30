pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.modules.launcher.services

Column {
    id: root

    required property real maxHeight
    // Keep the outgoing rows intact until ContentList finishes fading out.
    property var entries: []
    readonly property var liveRows: PowerActions.rows

    onLiveRowsChanged: {
        if (liveRows.length)
            entries = liveRows;
    }

    spacing: Tokens.spacing.small

    function moveSelection(delta: int): void {
        rows.currentIndex = Math.max(0, Math.min(rows.count - 1, rows.currentIndex + delta));
    }

    RowLayout {
        id: header

        width: parent.width
        spacing: Tokens.spacing.small

        MaterialIcon {
            text: "block"
            color: Colours.palette.error
            fontStyle: Tokens.font.icon.small
        }

        StyledText {
            Layout.fillWidth: true
            text: PowerActions.title + " blocked"
            font: Tokens.font.label.medium
            elide: Text.ElideRight
        }

        StyledText {
            text: "↵ Force " + PowerActions.title.toLowerCase()
            color: Colours.palette.primary
            font: Tokens.font.label.small
        }
    }

    ListView {
        id: rows

        width: parent.width
        height: Math.min(contentHeight, root.maxHeight - header.height - root.spacing, 240)
        clip: true
        spacing: Tokens.spacing.small
        model: root.entries
        boundsBehavior: Flickable.StopAtBounds

        delegate: StyledRect {
            id: row

            required property var modelData
            width: ListView.view.width
            height: info.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.medium
            color: Colours.tPalette.surfaceContainer

            RowLayout {
                id: info

                anchors.centerIn: parent
                width: parent.width - Tokens.padding.medium * 2
                spacing: Tokens.spacing.medium

                IconImage {
                    visible: !!row.modelData.source
                    source: row.modelData.source
                    implicitSize: Tokens.font.body.medium.pixelSize * 2
                }

                MaterialIcon {
                    visible: !row.modelData.source
                    text: "apps"
                    fontStyle: Tokens.font.icon.large
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.small

                        StyledText {
                            Layout.maximumWidth: parent.width - (tray.visible ? tray.implicitWidth + parent.spacing : 0)
                            text: row.modelData.label
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font: Tokens.font.body.medium
                        }

                        StyledText {
                            id: tray

                            visible: row.modelData.inTray
                            text: "In tray"
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                        }

                        Item { Layout.fillWidth: true }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: row.modelData.desc
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Colours.palette.onSurfaceVariant
                        font: Tokens.font.body.small
                    }
                }
            }
        }

        StyledScrollBar.vertical: StyledScrollBar { flickable: rows }
    }
}
