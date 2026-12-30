pragma ComponentBehavior: Bound

import QtQuick
import Caelestia
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.modules.launcher.services

Item {
    id: root

    required property ScreenState screenState
    required property var panels
    required property real maxHeight

    readonly property int padding: Tokens.padding.large
    readonly property int rounding: Tokens.rounding.extraLarge
    readonly property alias list: list
    readonly property LauncherNavigation navigation: screenState.navigation

    function moveListSelection(delta: int): void {
        const l = list.currentList;
        if (!l)
            return;
        if (l.objectName === "launcherMenuList")
            l.moveSelection(delta);
        else if (delta < 0)
            l.decrementCurrentIndex();
        else
            l.incrementCurrentIndex();
    }

    function leavePower(): void {
        const session = PowerActions.fromSession;
        PowerActions.clear();
        if (session) {
            root.screenState.launcher = false;
            root.screenState.session = true;
        } else {
            root.navigation.text = list.showMenu ? root.navigation.menuStart : root.navigation.actionPrefix;
        }
    }

    // Vertical movement across every list kind: the picker grid walks its own
    // layout, the menu list steps over separators and disabled rows, and the
    // stock lists use the standard index changers.
    function moveVertical(delta: int): void {
        if (root.confirmingPower) {
            list.moveBlocker(delta);
            return;
        }
        if (list.showPicker) {
            list.currentList?.move(delta > 0 ? "down" : "up");
            return;
        }
        moveListSelection(delta);
    }

    // Picker grid movement (emoji/kaomoji/symbol): left/right walk cells, the
    // list itself knows its layout.
    function move(direction: string): void {
        if (list.showPicker) {
            list.currentList?.move(direction);
            return;
        }

        if (direction === "up")
            list.currentList?.decrementCurrentIndex();
        else if (direction === "down")
            list.currentList?.incrementCurrentIndex();
    }

    readonly property bool confirmingPower: PowerActions.owner === screenState && PowerActions.blockers.length > 0
    readonly property bool chatting: /^ai:/i.test(navigation.text) || navigation.action === "ai"

    readonly property int chatPadding: chat.item?.compact ? Tokens.padding.medium : padding

    Loader {
        id: chat
        focus: true
        active: root.chatting && root.screenState.launcher
        anchors.fill: parent
        anchors.margins: root.chatPadding
        sourceComponent: QuickChat {
            initialText: root.navigation.text.slice(root.navigation.action === "ai" ? root.navigation.actionPrefix.length + 3 : 3).replace(/^\s+/, "")
            onLeave: {
                root.navigation.reset();
                search.forceActiveFocus();
            }
            onCloseChat: root.screenState.launcher = false
        }
    }

    implicitWidth: chatting ? (chat.item?.implicitWidth ?? Tokens.sizes.launcher.itemWidth) + chatPadding * 2 : listWrapper.width + padding * 2
    implicitHeight: chatting ? Math.min(maxHeight, (chat.item?.implicitHeight ?? 540) + chatPadding * 2) : search.height + listWrapper.height + padding + search.anchors.bottomMargin

    Item {
        id: listWrapper
        visible: !root.chatting

        implicitWidth: list.width
        implicitHeight: list.height + root.padding

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: search.top
        anchors.bottomMargin: root.padding

        ContentList {
            id: list

            content: root
            screenState: root.screenState
            panels: root.panels
            maxHeight: root.maxHeight - search.implicitHeight - root.padding * 3
            search: search
            padding: root.padding
            rounding: root.rounding
        }
    }

    SearchBar {
        id: search

        enabled: !list.showClipboard || !list.currentList?.showClearConfirmation
        visible: !root.chatting

        objectName: "launcherSearch"

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.padding
        // The list and drawer height both follow this edge as the query slides away.
        readonly property real inset: CUtils.clamp(root.padding - Config.border.thickness, 0, root.padding)
        property real reveal: root.confirmingPower ? 0 : 1
        anchors.bottomMargin: (height + inset) * reveal - height
        opacity: reveal
        readOnly: root.confirmingPower

        Behavior on reveal {
            enabled: root.screenState.launcher
            Anim {}
        }

        // Keep the outgoing results stable while the empty field slides away.
        onReadOnlyChanged: if (readOnly)
            clear()

        topPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)
        bottomPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)

        placeholderText: list.hintText
        crumbText: list.showMenu ? MenuService.breadcrumb(root.navigation.route, root.navigation.showKeybindings, root.navigation.bindingCategory) : ""
        onTextChanged: if (!root.confirmingPower && root.navigation.text !== text)
            root.navigation.text = text
        onCrumbClicked: {
            if (root.confirmingPower)
                root.leavePower();
            else
                root.navigation.back();
        }

        onAccepted: {
            if (root.confirmingPower || list.state === "power")
                return;
            if (list.showPicker) {
                list.currentList?.activate(false);
                return;
            }

            const currentItem = list.currentList?.currentItem;
            if (currentItem) {
                if (list.showMenu) {
                    list.currentList.enterRow(currentItem.modelData);
                } else if (list.showWallpapers) {
                    Wallpapers.setWallpaper(currentItem.modelData.path);
                    root.screenState.launcher = false;
                } else if (list.showClipboard) {
                    Clipboard.copyToClipboard(currentItem.modelData);
                    root.screenState.launcher = false;
                } else if (text.startsWith(GlobalConfig.launcher.actionPrefix)) {
                    if (typeof currentItem.onClicked === "function")
                        currentItem.onClicked();
                    else
                        currentItem.modelData.onClicked(list.currentList);
                } else {
                    Apps.launch(currentItem.modelData);
                    root.screenState.launcher = false;
                }
            }
        }

        Keys.onUpPressed: root.moveVertical(-1)
        Keys.onDownPressed: root.moveVertical(1)

        // Only steal left/right from the text cursor when browsing a picker
        Keys.onLeftPressed: event => {
            if (root.confirmingPower)
                root.leavePower();
            else if (list.showPicker)
                root.move("left");
            else
                event.accepted = false;
        }
        Keys.onRightPressed: event => {
            if (list.showPicker)
                root.move("right");
            else
                event.accepted = false;
        }

        Keys.onEscapePressed: root.screenState.launcher = false

        Keys.onPressed: event => {
            if (root.confirmingPower) {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (!event.isAutoRepeat && list.state === "power")
                        PowerActions.confirm();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Backspace) {
                    root.leavePower();
                    event.accepted = true;
                }
                return;
            }
            if (event.key === Qt.Key_Backspace && !event.modifiers && root.navigation.escapeAction()) {
                event.accepted = true;
                return;
            }

            if ((event.key === Qt.Key_Backspace || event.key === Qt.Key_Left) && !event.modifiers && list.showMenu) {
                if (root.navigation.menuQuery === "" && root.navigation.back()) {
                    event.accepted = true;
                    return;
                }
            }

            if (event.key === Qt.Key_Right && !event.modifiers && list.showMenu && cursorPosition === text.length) {
                const currentItem = list.currentList?.currentItem;
                if (currentItem?.modelData?.type !== "submenu" && currentItem?.modelData?.internal !== "keybindings")
                    return;
                list.currentList.enterRow(currentItem.modelData);
                event.accepted = true;
                return;
            }

            if (list.showClipboard) {
                // Plain Enter copies through onAccepted, just like the pickers.
                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & (Qt.AltModifier | Qt.ShiftModifier))) {
                    const currentItem = list.currentList?.currentItem;
                    if (currentItem) {
                        if (event.modifiers & Qt.AltModifier)
                            Clipboard.pasteIntoWindow(currentItem.modelData, root.screenState, root.Window.window);
                        else
                            Clipboard.openItem(currentItem.modelData);
                        root.screenState.launcher = false;
                    }
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Delete && !event.modifiers) {
                    const currentItem = list.currentList?.currentItem;
                    if (currentItem) {
                        list.currentList.deletedItemIndex = list.currentList.currentIndex;
                        Clipboard.deleteItem(currentItem.modelData);
                    }
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Delete && (event.modifiers & Qt.ShiftModifier)) {
                    list.currentList.showClearConfirmation = true;
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
                    list.currentList?.movePage(event.key === Qt.Key_PageDown ? 1 : -1);
                    event.accepted = true;
                    return;
                }
                if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                    const delta = event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier) ? -1 : 1;
                    list.currentList?.cycleTab(delta);
                    event.accepted = true;
                    return;
                }
            }

            // Alt + Enter pastes into the previously focused window instead of just copying
            if (list.showPicker && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.AltModifier)) {
                list.currentList?.activate(true);
                event.accepted = true;
                return;
            }

            // Tab / Shift + Tab switch between picker categories
            if (list.showPicker && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
                const back = event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier);
                list.currentList?.switchCategory(back ? -1 : 1);
                event.accepted = true;
                return;
            }

            if (!GlobalConfig.launcher.vimKeybinds)
                return;

            if (event.modifiers & Qt.ControlModifier) {
                if (event.key === Qt.Key_J || event.key === Qt.Key_N) {
                    root.moveVertical(1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_P) {
                    root.moveVertical(-1);
                    event.accepted = true;
                } else if (list.showPicker && event.key === Qt.Key_H) {
                    root.move("left");
                    event.accepted = true;
                } else if (list.showPicker && event.key === Qt.Key_L) {
                    root.move("right");
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_Tab) {
                root.moveVertical(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                root.moveVertical(-1);
                event.accepted = true;
            }
        }

        Component.onCompleted: {
            text = root.confirmingPower ? "" : root.navigation.text;
            if (!root.chatting)
                forceActiveFocus();
        }

        Connections {
            function onTextChanged(): void {
                if (root.confirmingPower)
                    PowerActions.clear();
                if (search.text !== root.navigation.text)
                    search.text = root.navigation.text;
            }

            target: root.navigation
        }

        Connections {
            function onLauncherChanged(): void {
                if (root.screenState.launcher && !root.chatting)
                    search.forceActiveFocus();
            }

            function onSessionChanged(): void {
                if (!root.screenState.session && !root.chatting)
                    search.forceActiveFocus();
            }

            target: root.screenState
        }
    }
}
