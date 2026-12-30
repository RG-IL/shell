pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Scheme
import Quickshell
import Caelestia.Config
import Caelestia.State
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.items
import qs.modules.launcher.services

StyledListView {
    id: root

    required property ScreenState screenState

    readonly property LauncherNavigation navigation: screenState.navigation

    readonly property bool choosingFont: screenState.launcher && MenuService.tree?.[navigation.route]?.provider === "fonts"

    onChoosingFontChanged: {
        if (choosingFont)
            MenuService.loadFonts();
    }

    function enterRow(row: var): void {
        if (!row || row.disabled)
            return;

        if (row.category) {
            root.navigation.openKeybindings(row.category);
            return;
        }
        if (row.dispatcher === "reference")
            return;

        if (row.type === "submenu") {
            if (row.id === "style.background")
                root.navigation.openAction("wallpaper");
            else if (row.id === "style.theme")
                root.navigation.openAction("scheme");
            else
                root.navigation.openSubmenu(row.id);
            return;
        }

        if (row.type === "internal") {
            if (MenuService.accessible(row.id) && PowerActions.request(root.screenState, [row.internal]))
                return;
            if (row.internal === "reminder-set") {
                root.navigation.text = root.navigation.menuStart + "@remind ";
                return;
            }
            if (row.internal === "keybindings") {
                MenuService.loadBindings();
                root.navigation.openKeybindings();
                return;
            }
            if (["ai", "clipboard", "emoji", "kaomoji", "symbol"].includes(row.internal)) {
                root.navigation.openAction(row.internal);
                return;
            }
        }

        MenuService.enter(row);
        if (!row.toggle)
            root.screenState.launcher = false;
    }

    function pickable(row: var): bool {
        return row !== undefined && row !== null && row.type !== "separator" && !row.disabled;
    }

    function moveSelection(dir: int): void {
        const vals = menuModel.values ?? [];
        let i = root.currentIndex + dir;
        while (i >= 0 && i < vals.length && !root.pickable(vals[i]))
            i += dir;
        if (i >= 0 && i < vals.length)
            root.currentIndex = i;
    }

    function settle(): void {
        const vals = menuModel.values ?? [];
        for (let i = 0; i < vals.length; i++) {
            if (root.pickable(vals[i])) {
                root.currentIndex = i;
                return;
            }
        }
    }

    model: ScriptModel {
        id: menuModel

        values: {
            void MenuService.loaded;
            void MenuService.condRevision;
            void MenuService.bindings.length;
            void RuntimeState.inhibitIdle;
            void PersistentState.doNotDisturb;
            return MenuService.rowsFor(root.navigation.menuQuery, root.navigation.route, root.navigation.showKeybindings, root.navigation.bindingCategory);
        }
        onValuesChanged: root.settle()
    }

    spacing: Tokens.spacing.small
    orientation: Qt.Vertical
    implicitHeight: (Tokens.sizes.launcher.itemHeight + spacing) * Math.min(Config.launcher.maxShown, count) - spacing

    preferredHighlightBegin: 0
    preferredHighlightEnd: height
    highlightRangeMode: ListView.ApplyRange

    highlightFollowsCurrentItem: false
    highlight: StyledRect {
        radius: Tokens.rounding.large
        color: Colours.palette.onSurface
        opacity: 0.08

        y: root.currentItem?.y ?? 0
        implicitWidth: root.width
        implicitHeight: root.currentItem?.implicitHeight ?? 0

        Behavior on y {
            Anim {}
        }
    }

    delegate: MenuItem {
        list: root
    }

    Component.onCompleted: if (root.screenState.launcher)
        MenuService.evalConds(true)

    StyledScrollBar.vertical: StyledScrollBar {
        flickable: root
    }

    Connections {
        function onLauncherChanged(): void {
            if (root.screenState.launcher)
                MenuService.evalConds(true);
        }

        target: root.screenState
    }

    Connections {
        function onRouteChanged(): void {
            root.positionViewAtBeginning();
        }

        function onBindingCategoryChanged(): void {
            root.positionViewAtBeginning();
        }

        function onShowKeybindingsChanged(): void {
            root.positionViewAtBeginning();
        }

        target: root.navigation
    }
}
