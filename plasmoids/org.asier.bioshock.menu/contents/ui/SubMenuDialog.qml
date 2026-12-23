import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.private.kicker as Kicker

// Slim Fedora-KDE Breeze cascading flyout submenu (used for Application
// categories, Favorites + auto-learned Frequent suggestions, and Places).
// Inherits native Breeze Dialog frame, blur, border, and Light/Dark reactivity.
Kicker.SubMenu {
    id: subDialog

    property var rootModelRef: null
    property var baseModel: null
    property var activeModel: baseModel
    property string activeTitle: ""
    property bool isPlacesMode: false
    property bool isFavoritesMode: false
    property var frequentItems: []
    property int widthUnits: 14

    // Inline drill-down stack for rare nested sub-categories inside a category
    property var navStack: []

    readonly property bool hovered: subHoverHandler.hovered || (itemContextMenu.status !== PlasmaExtras.Menu.Closed)
    readonly property bool showFrequentSection: isFavoritesMode
        && navStack.length === 0
        && frequentItems
        && frequentItems.length > 0

    signal itemLaunched()
    signal appLaunched(string appKey)
    signal frequentItemClicked(var entry)
    signal hoveredStateChanged(bool isHovered)
    signal windowActiveStateChanged(bool isActive)

    type: PlasmaCore.Dialog.PopupMenu
    backgroundHints: PlasmaCore.Dialog.StandardBackground
    hideOnWindowDeactivate: false
    location: PlasmaCore.Types.LeftEdge
    offset: 4

    onActiveChanged: windowActiveStateChanged(active)
    onHoveredChanged: hoveredStateChanged(hovered)

    function openWith(anchorItem, targetModel, titleText, placesMode, favoritesMode) {
        navStack = [];
        baseModel = targetModel;
        activeModel = targetModel;
        activeTitle = titleText || "";
        isPlacesMode = Boolean(placesMode);
        isFavoritesMode = Boolean(favoritesMode);
        subList.currentIndex = -1;
        subList.contentY = 0;
        visualParent = anchorItem;
        if (!visible) {
            visible = true;
        }
    }

    function drillInto(childModel, childTitle) {
        if (!childModel) {
            return;
        }
        const nextStack = navStack.slice();
        nextStack.push({ model: activeModel, title: activeTitle });
        navStack = nextStack;
        activeModel = childModel;
        activeTitle = childTitle || "";
        subList.currentIndex = -1;
        subList.contentY = 0;
    }

    function navigateBack() {
        if (navStack.length === 0) {
            visible = false;
            return;
        }
        const nextStack = navStack.slice();
        const prev = nextStack.pop();
        navStack = nextStack;
        activeModel = prev.model;
        activeTitle = prev.title;
        subList.currentIndex = -1;
        subList.contentY = 0;
    }

    function resetAndClose() {
        itemContextMenu.close();
        navStack = [];
        visible = false;
    }

    // Right-click Breeze context menu state for Favorites toggling
    property string ctxFavId: ""
    property bool ctxIsFav: false
    property int ctxRow: -1

    mainItem: Item {
        id: subContent

        readonly property int rowH: Math.round(Kirigami.Units.gridUnit * 1.75)
        readonly property int targetWidth: Math.round(Kirigami.Units.gridUnit * Math.max(12, subDialog.widthUnits))
        readonly property int maxHeight: Math.round(Kirigami.Units.gridUnit * 26)
        readonly property int headerH: backHeader.visible ? (backHeader.implicitHeight + Kirigami.Units.smallSpacing * 2 + 1) : 0
        readonly property int freqSectionH: subDialog.showFrequentSection
            ? (Kirigami.Units.smallSpacing * 3 + 1 + freqLabel.implicitHeight + (subDialog.frequentItems.length * (rowH + 1)))
            : 0
        readonly property int listContentH: Math.max(Kirigami.Units.gridUnit * 2, subList.contentHeight)

        width: targetWidth
        height: Math.min(maxHeight, headerH + listContentH + freqSectionH + Kirigami.Units.smallSpacing * 2)
        implicitWidth: width
        implicitHeight: height

        PlasmaExtras.Menu {
            id: itemContextMenu

            PlasmaExtras.MenuItem {
                text: subDialog.ctxIsFav ? "Remove from Favorites" : "Add to Favorites"
                icon: subDialog.ctxIsFav ? "list-remove" : "favorites"
                visible: subDialog.ctxFavId.length > 0 && subDialog.rootModelRef && subDialog.rootModelRef.favoritesModel
                onClicked: {
                    const favs = subDialog.rootModelRef ? subDialog.rootModelRef.favoritesModel : null;
                    if (!favs || subDialog.ctxFavId.length === 0) {
                        return;
                    }
                    if (subDialog.ctxIsFav) {
                        favs.removeFavorite(subDialog.ctxFavId);
                    } else {
                        favs.addFavorite(subDialog.ctxFavId);
                    }
                }
            }
        }

        HoverHandler {
            id: subHoverHandler
        }

        Keys.onEscapePressed: {
            if (subDialog.navStack.length > 0) {
                subDialog.navigateBack();
            } else {
                subDialog.resetAndClose();
            }
        }

        Keys.onLeftPressed: {
            subDialog.navigateBack();
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

            // Optional back header when drilled into a nested sub-category
            RowLayout {
                id: backHeader
                visible: subDialog.navStack.length > 0
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                PlasmaComponents.ToolButton {
                    icon.name: "go-previous-symbolic"
                    flat: true
                    display: PlasmaComponents.AbstractButton.IconOnly
                    implicitWidth: Kirigami.Units.gridUnit * 1.4
                    implicitHeight: Kirigami.Units.gridUnit * 1.4
                    onClicked: subDialog.navigateBack()
                }

                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: subDialog.activeTitle
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            Kirigami.Separator {
                visible: backHeader.visible
                Layout.fillWidth: true
            }

            PlasmaComponents.ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                PlasmaComponents.ScrollBar.horizontal.policy: PlasmaComponents.ScrollBar.AlwaysOff

                ListView {
                    id: subList
                    clip: true
                    model: subDialog.activeModel
                    currentIndex: -1
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 1

                    highlightFollowsCurrentItem: true
                    highlightMoveDuration: 0
                    highlightResizeDuration: 0
                    highlight: PlasmaExtras.Highlight {
                        hovered: true
                        visible: subList.currentIndex >= 0
                    }

                    section.property: subDialog.isPlacesMode ? "group" : ""
                    section.delegate: Item {
                        required property string section
                        width: ListView.view ? ListView.view.width : 0
                        height: section.length > 0 ? (sectionLbl.implicitHeight + Kirigami.Units.smallSpacing * 2) : 0
                        visible: section.length > 0

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
                            anchors.rightMargin: Kirigami.Units.smallSpacing * 1.5
                            spacing: 2

                            PlasmaComponents.Label {
                                id: sectionLbl
                                Layout.fillWidth: true
                                text: section
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                font.weight: Font.DemiBold
                                opacity: 0.62
                                elide: Text.ElideRight
                                topPadding: Kirigami.Units.smallSpacing * 0.5
                            }
                        }
                    }

                    delegate: Item {
                        id: subRow

                        required property int index
                        required property var model

                        readonly property bool isSep: Boolean(model.isSeparator)
                        readonly property bool hasSub: Boolean(model.hasChildren)
                        readonly property string itemLabel: String(model.display ?? "")
                        readonly property string itemDesc: String(model.description ?? "")
                        readonly property string favId: String(model.favoriteId ?? "")

                        width: ListView.view ? ListView.view.width : subContent.targetWidth
                        height: isSep ? (Kirigami.Units.smallSpacing * 2) : subContent.rowH

                        Kirigami.Separator {
                            visible: subRow.isSep
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Kirigami.Units.smallSpacing
                            anchors.rightMargin: Kirigami.Units.smallSpacing
                        }

                        RowLayout {
                            visible: !subRow.isSep
                            anchors.fill: parent
                            anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
                            anchors.rightMargin: Kirigami.Units.smallSpacing * 1.5
                            spacing: Kirigami.Units.smallSpacing * 1.5

                            Kirigami.Icon {
                                source: subRow.model.decoration ?? (subDialog.isPlacesMode ? "folder" : "application-x-executable")
                                implicitWidth: 20
                                implicitHeight: 20
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                                Layout.alignment: Qt.AlignVCenter
                            }

                            PlasmaComponents.Label {
                                Layout.fillWidth: true
                                text: subRow.itemLabel
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                color: Kirigami.Theme.textColor
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Kirigami.Icon {
                                visible: subRow.hasSub
                                source: "go-next-symbolic"
                                isMask: true
                                color: Kirigami.Theme.textColor
                                opacity: 0.68
                                implicitWidth: 14
                                implicitHeight: 14
                                Layout.preferredWidth: 14
                                Layout.preferredHeight: 14
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }

                        MouseArea {
                            id: subRowMouse
                            visible: !subRow.isSep
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor

                            onEntered: subList.currentIndex = subRow.index

                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) {
                                    if (!subDialog.isPlacesMode && !subRow.hasSub && subRow.favId.length > 0 && subDialog.rootModelRef && subDialog.rootModelRef.favoritesModel) {
                                        subDialog.ctxFavId = subRow.favId;
                                        subDialog.ctxIsFav = subDialog.rootModelRef.favoritesModel.isFavorite(subRow.favId);
                                        subDialog.ctxRow = subRow.index;
                                        itemContextMenu.visualParent = subRow;
                                        itemContextMenu.open(mouse.x, mouse.y);
                                    }
                                    return;
                                }

                                if (subRow.hasSub && subDialog.activeModel && typeof subDialog.activeModel.modelForRow === "function") {
                                    const nested = subDialog.activeModel.modelForRow(subRow.index);
                                    if (nested) {
                                        subDialog.drillInto(nested, subRow.itemLabel);
                                        return;
                                    }
                                }

                                if (!subDialog.isPlacesMode) {
                                    subDialog.appLaunched(subRow.favId || subRow.itemLabel);
                                }
                                if (subDialog.activeModel && typeof subDialog.activeModel.trigger === "function") {
                                    subDialog.activeModel.trigger(subRow.index, "", null);
                                }
                                subDialog.resetAndClose();
                                subDialog.itemLaunched();
                            }
                        }

                        PlasmaComponents.ToolTip.text: subRow.itemDesc
                        PlasmaComponents.ToolTip.visible: subRowMouse.containsMouse && subRow.itemDesc.length > 0 && subRow.itemDesc !== subRow.itemLabel
                        PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }
            }

            // Auto-learned Frequent Apps section below pinned Favorites (preserves pinned order)
            Kirigami.Separator {
                visible: subDialog.showFrequentSection
                Layout.fillWidth: true
            }

            PlasmaComponents.Label {
                id: freqLabel
                visible: subDialog.showFrequentSection
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.smallSpacing * 1.5
                Layout.rightMargin: Kirigami.Units.smallSpacing * 1.5
                text: "Frequent"
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                font.weight: Font.DemiBold
                opacity: 0.62
            }

            ColumnLayout {
                visible: subDialog.showFrequentSection
                Layout.fillWidth: true
                spacing: 1

                Repeater {
                    model: subDialog.showFrequentSection ? subDialog.frequentItems : []

                    delegate: Item {
                        id: freqRow

                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: subContent.rowH

                        PlasmaExtras.Highlight {
                            anchors.fill: parent
                            hovered: true
                            visible: freqMouse.containsMouse
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
                            anchors.rightMargin: Kirigami.Units.smallSpacing * 1.5
                            spacing: Kirigami.Units.smallSpacing * 1.5

                            Kirigami.Icon {
                                source: freqRow.modelData.decoration || "application-x-executable"
                                implicitWidth: 20
                                implicitHeight: 20
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                                Layout.alignment: Qt.AlignVCenter
                            }

                            PlasmaComponents.Label {
                                Layout.fillWidth: true
                                text: freqRow.modelData.display || ""
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                color: Kirigami.Theme.textColor
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }

                        MouseArea {
                            id: freqMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor

                            onEntered: subList.currentIndex = -1

                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) {
                                    const fId = String(freqRow.modelData.favId || "");
                                    if (fId.length > 0 && subDialog.rootModelRef && subDialog.rootModelRef.favoritesModel) {
                                        subDialog.ctxFavId = fId;
                                        subDialog.ctxIsFav = subDialog.rootModelRef.favoritesModel.isFavorite(fId);
                                        subDialog.ctxRow = -1;
                                        itemContextMenu.visualParent = freqRow;
                                        itemContextMenu.open(mouse.x, mouse.y);
                                    }
                                    return;
                                }
                                subDialog.resetAndClose();
                                subDialog.frequentItemClicked(freqRow.modelData);
                            }
                        }

                        PlasmaComponents.ToolTip.text: freqRow.modelData.description || ""
                        PlasmaComponents.ToolTip.visible: freqMouse.containsMouse
                            && (freqRow.modelData.description || "").length > 0
                            && freqRow.modelData.description !== freqRow.modelData.display
                        PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                    }
                }
            }
        }
    }
}
