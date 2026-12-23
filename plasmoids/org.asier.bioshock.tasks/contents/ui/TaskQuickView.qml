import QtQuick
import QtQuick.Layouts
import QtQml.Models
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents
import org.kde.taskmanager as TaskManager
import org.kde.pipewire as PipeWire

// Live KDE Breeze window quickview shown inside PlasmaCore.ToolTipArea on hover.
Item {
    id: quickView

    required property var tasksModel
    required property var vdInfo
    required property var cleanTitleFn

    property bool active: false
    property int groupRow: -1
    property int childRow: -1   // -1 => single window, launcher, or full group
    property bool isGroup: false
    property bool isLauncher: false
    property string mainTitle: ""
    property string appName: ""
    property var appIcon: ""
    property string singleWinUuid: ""
    property string singleDesktopBadge: ""
    property bool singleClosable: false

    signal requestHide()

    readonly property bool popupHovered: popupHoverHandler.hovered
    readonly property int cardWidth: Math.round(Kirigami.Units.gridUnit * 11.5)
    readonly property int previewHeight: Math.round(Kirigami.Units.gridUnit * 6.5)

    HoverHandler {
        id: popupHoverHandler
    }

    Kirigami.Theme.colorSet: Kirigami.Theme.Window
    Kirigami.Theme.inherit: false

    implicitWidth: contentLayout.implicitWidth + Kirigami.Units.smallSpacing * 2
    implicitHeight: contentLayout.implicitHeight + Kirigami.Units.smallSpacing * 2

    function desktopTagForList(vdList) {
        if (!vdList || vdList.length === 0 || !vdInfo || !vdInfo.desktopIds) {
            return "";
        }
        const ids = vdInfo.desktopIds;
        if (ids.length <= 1) {
            return "";
        }
        const cur = vdInfo.currentDesktop;
        if (vdList.indexOf(cur) !== -1) {
            return "";
        }
        const idx = ids.indexOf(vdList[0]);
        return idx >= 0 ? ("D" + (idx + 1)) : "";
    }

    function syncPreviewModel() {
        if (quickView.active && quickView.isGroup && quickView.childRow < 0 && quickView.groupRow >= 0) {
            if (groupPreviewModel.model !== quickView.tasksModel) {
                groupPreviewModel.model = quickView.tasksModel;
            }
            groupPreviewModel.rootIndex = quickView.tasksModel.makeModelIndex(quickView.groupRow);
        } else {
            groupPreviewModel.model = null;
        }
    }

    onActiveChanged: syncPreviewModel()
    onIsGroupChanged: syncPreviewModel()
    onChildRowChanged: syncPreviewModel()
    onGroupRowChanged: syncPreviewModel()

    DelegateModel {
        id: groupPreviewModel
    }

    component WindowPreviewCard: Rectangle {
        id: card

        property string titleText: ""
        property string desktopTag: ""
        property var iconSource: ""
        property string winUuid: ""
        property bool isActiveWin: false
        property bool isClosable: true
        property bool streamEnabled: false

        signal activateRequested()
        signal closeRequested()

        implicitWidth: quickView.cardWidth
        implicitHeight: cardCol.implicitHeight + Kirigami.Units.smallSpacing * 2
        radius: Kirigami.Units.cornerRadius
        color: cardMouse.containsMouse || closeBtn.hovered
            ? Qt.alpha(Kirigami.Theme.highlightColor, 0.14)
            : Qt.alpha(Kirigami.Theme.textColor, 0.04)
        border.width: 1
        border.color: {
            if (cardMouse.containsMouse || closeBtn.hovered) {
                return Kirigami.Theme.highlightColor;
            }
            if (isActiveWin) {
                return Qt.alpha(Kirigami.Theme.highlightColor, 0.65);
            }
            return Qt.alpha(Kirigami.Theme.textColor, 0.14);
        }

        TaskManager.ScreencastingRequest {
            id: screencast
            uuid: (card.streamEnabled && card.winUuid.length > 0) ? card.winUuid : ""
        }

        MouseArea {
            id: cardMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: card.activateRequested()
        }

        ColumnLayout {
            id: cardCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Icon {
                    source: card.iconSource || "application-x-executable"
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: Kirigami.Units.iconSizes.small
                    Layout.alignment: Qt.AlignVCenter
                }

                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: card.titleText
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    font.weight: card.isActiveWin ? Font.DemiBold : Font.Normal
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    Layout.alignment: Qt.AlignVCenter
                }

                Rectangle {
                    visible: card.desktopTag.length > 0
                    implicitWidth: dTagLabel.implicitWidth + 8
                    implicitHeight: dTagLabel.implicitHeight + 2
                    radius: 3
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
                    Layout.alignment: Qt.AlignVCenter

                    PlasmaComponents.Label {
                        id: dTagLabel
                        anchors.centerIn: parent
                        text: card.desktopTag
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        opacity: 0.85
                    }
                }

                PlasmaComponents.ToolButton {
                    id: closeBtn
                    visible: card.isClosable
                    icon.name: "window-close-symbolic"
                    icon.width: 14
                    icon.height: 14
                    display: PlasmaComponents.AbstractButton.IconOnly
                    flat: true
                    padding: 2
                    implicitWidth: 20
                    implicitHeight: 20
                    Layout.alignment: Qt.AlignVCenter
                    onClicked: card.closeRequested()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: quickView.previewHeight
                radius: Math.max(2, Kirigami.Units.cornerRadius - 1)
                color: Qt.alpha(Kirigami.Theme.textColor, 0.06)
                clip: true

                // Must remain visible with full opacity when nodeId > 0 so Qt SceneGraph
                // mounts updatePaintNode() and starts pumping PipeWire DMABuf frames.
                PipeWire.PipeWireSourceItem {
                    id: pwThumb
                    readonly property bool streaming: ready || state === PipeWire.PipeWireSourceItem.Streaming
                    anchors.fill: parent
                    anchors.margins: 1
                    visible: card.streamEnabled && screencast.nodeId > 0
                    nodeId: screencast.nodeId
                    objectSerial: screencast.objectSerial
                    allowDmaBuf: true
                    smooth: true
                }

                Kirigami.Icon {
                    anchors.centerIn: parent
                    z: 1
                    visible: !pwThumb.streaming
                    source: card.iconSource || "application-x-executable"
                    implicitWidth: Kirigami.Units.iconSizes.large
                    implicitHeight: Kirigami.Units.iconSizes.large
                    opacity: 0.72
                }
            }
        }
    }

    RowLayout {
        id: contentLayout
        anchors.centerIn: parent
        spacing: Kirigami.Units.smallSpacing * 1.5

        // Mode 1: Pinned launcher
        RowLayout {
            visible: quickView.isLauncher
            spacing: Kirigami.Units.smallSpacing * 1.5
            Layout.margins: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                source: quickView.appIcon || "application-x-executable"
                implicitWidth: Kirigami.Units.iconSizes.medium
                implicitHeight: Kirigami.Units.iconSizes.medium
            }

            ColumnLayout {
                spacing: 0
                PlasmaComponents.Label {
                    text: quickView.mainTitle || quickView.appName
                    font.weight: Font.Medium
                }
                PlasmaComponents.Label {
                    text: "Launch application"
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    opacity: 0.65
                }
            }
        }

        // Mode 2: Single window or unfolded child window
        WindowPreviewCard {
            visible: !quickView.isLauncher && (!quickView.isGroup || quickView.childRow >= 0)
            streamEnabled: quickView.active && visible
            titleText: quickView.mainTitle
            desktopTag: quickView.singleDesktopBadge
            iconSource: quickView.appIcon
            winUuid: quickView.singleWinUuid
            isActiveWin: true
            isClosable: quickView.singleClosable
            onActivateRequested: {
                if (quickView.groupRow >= 0) {
                    const idx = quickView.childRow >= 0
                        ? quickView.tasksModel.makeModelIndex(quickView.groupRow, quickView.childRow)
                        : quickView.tasksModel.makeModelIndex(quickView.groupRow);
                    quickView.tasksModel.requestActivate(idx);
                }
                quickView.requestHide();
            }
            onCloseRequested: {
                if (quickView.groupRow >= 0) {
                    const idx = quickView.childRow >= 0
                        ? quickView.tasksModel.makeModelIndex(quickView.groupRow, quickView.childRow)
                        : quickView.tasksModel.makeModelIndex(quickView.groupRow);
                    quickView.tasksModel.requestClose(idx);
                }
                quickView.requestHide();
            }
        }

        // Mode 3: Folded multi-window group -> side-by-side live previews
        Repeater {
            model: (!quickView.isLauncher && quickView.isGroup && quickView.childRow < 0)
                ? groupPreviewModel
                : null

            delegate: WindowPreviewCard {
                required property int index
                required property var model

                visible: index < 5
                streamEnabled: quickView.active && visible
                titleText: quickView.cleanTitleFn(String(model.display ?? ""), String(model.AppName ?? ""))
                desktopTag: quickView.desktopTagForList(model.VirtualDesktops)
                iconSource: model.decoration ?? quickView.appIcon
                winUuid: (model.WinIdList && model.WinIdList.length > 0) ? String(model.WinIdList[0]) : ""
                isActiveWin: Boolean(model.IsActive)
                isClosable: model.IsClosable !== false
                onActivateRequested: {
                    if (quickView.groupRow >= 0) {
                        quickView.tasksModel.requestActivate(
                            quickView.tasksModel.makeModelIndex(quickView.groupRow, index)
                        );
                    }
                    quickView.requestHide();
                }
                onCloseRequested: {
                    if (quickView.groupRow >= 0) {
                        quickView.tasksModel.requestClose(
                            quickView.tasksModel.makeModelIndex(quickView.groupRow, index)
                        );
                    }
                }
            }
        }
    }
}
