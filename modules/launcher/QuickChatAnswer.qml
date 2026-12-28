pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Scheme
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import "services/ChatPresentation.js" as Presentation

StyledRect {
    id: root

    required property var message
    property bool expanded: false
    radius: Tokens.rounding.medium
    color: Colours.palette.surfaceContainerHigh
    implicitHeight: content.implicitHeight + Tokens.padding.medium + Tokens.padding.small

    Column {
        id: content
        x: Tokens.padding.medium
        y: Tokens.padding.medium
        width: parent.width - x * 2
        spacing: Tokens.spacing.small

        TextEdit {
            width: parent.width
            readOnly: true
            selectByMouse: true
            activeFocusOnPress: false
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.MarkdownText
            text: Presentation.markdown(root.message.body.slice(root.expanded ? 0 : root.message.recap || 0))
            font: Tokens.font.body.small
            color: Colours.palette.onSurface
            selectionColor: Colours.palette.primaryContainer
            selectedTextColor: Colours.palette.onPrimaryContainer
            onLinkActivated: link => {
                if (/^https?:\/\//i.test(link))
                    Qt.openUrlExternally(link);
            }
        }

        Row {
            spacing: Tokens.spacing.small

            IconTextButton {
                visible: !!root.message.recap
                anchors.verticalCenter: parent.verticalCenter
                type: IconTextButton.Text
                icon: root.expanded ? "expand_less" : "expand_more"
                text: root.expanded ? "Hide recap" : "Show recap"
                onClicked: root.expanded = !root.expanded
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: feedback.running ? "check" : "content_copy"
                type: IconButton.Text
                Accessible.name: "Copy full answer"
                onClicked: {
                    Quickshell.clipboardText = root.message.body;
                    feedback.restart();
                }
                Timer {
                    id: feedback
                    interval: 1400
                }
            }
        }
    }
}
