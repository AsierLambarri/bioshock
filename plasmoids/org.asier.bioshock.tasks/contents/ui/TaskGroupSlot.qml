import QtQuick
import QtQuick.Layouts
import QtQml.Models
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents

// Single top-level entry in the Bioshock Accordion Taskbar:
//   - Closed fixed/pinned apps: full-height square icons on the left (CanFillArea)
//   - Single opened window: flush full-height flat Breeze tab w/ 3px top indicator bar
//   - Folded multi-window app: front flat Breeze tab + 1 or 2 clipped non-overlapping
//     right-edge peek layers (1-2-3 layers max, zero translucency bleed)
//   - Expanded active multi-window app: seamless flat Breeze child tabs inside one
//     crisp 1px Plasma-blue outer frame, with a 3px Plasma-blue top bar on the active
//     child and neutral gray top bars on inactive children.
Item {
    id: groupSlot

    required property int rowIndex
    required property var taskData        // top-level TasksModel delegate `model`
    required property var rootController  // main.qml PlasmoidItem
    required property var barController   // fullRepresentation barContainer (owns tooltips)

    readonly property bool isLauncher: Boolean(taskData.IsLauncher) && !Boolean(taskData.IsWindow) && !Boolean(taskData.IsGroupParent)
    readonly property bool isGroup: Boolean(taskData.IsGroupParent) && (taskData.ChildCount ?? 0) > 1
    readonly property int childCount: isGroup ? (taskData.ChildCount ?? 0) : (isLauncher ? 0 : 1)
    readonly property bool isActive: Boolean(taskData.IsActive)
    readonly property bool isMinimized: Boolean(taskData.IsMinimized)
    readonly property bool isUrgent: Boolean(taskData.IsDemandingAttention)
    readonly property string appId: String(taskData.AppId ?? "")
    readonly property string appName: String(taskData.AppName ?? "")
    readonly property int appPid: Number(taskData.AppPid ?? -1)
    readonly property string rawTitle: String(taskData.display ?? "")
    readonly property var appIcon: taskData.decoration ?? "application-x-executable"
    readonly property string launcherUrl: String(taskData.LauncherUrlWithoutIcon ?? taskData.LauncherUrl ?? "")
    readonly property bool hasLauncher: Boolean(taskData.HasLauncher) || isLauncher
    readonly property var winIdList: taskData.WinIdList ?? []
    readonly property var virtualDesktops: taskData.VirtualDesktops ?? []
    readonly property bool canNewInstance: taskData.CanLaunchNewInstance !== false
    readonly property bool isClosable: taskData.IsClosable !== false

    // 1 layer (single), 2 layers (2 windows), 3 layers max (3+ windows)
    readonly property int stackLayers: isGroup ? Math.min(3, childCount) : 1
    readonly property int stackPeekWidth: isGroup ? ((stackLayers - 1) * 5) : 0

    // Snapshot of child windows for per-window audio matching
    property var siblingSnapshots: []

    // Collapsed / single-window audio state (mutes/unmutes entire app when Accordion is collapsed)
    readonly property var audioState: {
        const _rev = rootController.audioRevision;
        if (isLauncher) {
            return { hasAudio: false, muted: false };
        }
        return rootController.getAppAudioState(appPid, appName, appId);
    }

    function taskSvgPrefix(stateName) {
        let edge = "north-";
        if (Plasmoid.location === PlasmaCore.Types.TopEdge) {
            edge = "south-";
        } else if (Plasmoid.location === PlasmaCore.Types.LeftEdge) {
            edge = "east-";
        } else if (Plasmoid.location === PlasmaCore.Types.RightEdge) {
            edge = "west-";
        }
        return [edge + stateName, stateName];
    }

    readonly property string groupKey: {
        if (appId.length > 0) return "app:" + appId;
        if (launcherUrl.length > 0) return "url:" + launcherUrl;
        if (appName.length > 0) return "name:" + appName;
        return "row:" + rowIndex;
    }

    // --- Track live child windows when this slot is a multi-window group ---
    property int bestChildIdx: 0
    property int activeChildIdx: -1
    property string bestChildTitle: ""
    property int overflowScrollOffset: 0
    property int wheelAccum: 0

    Timer {
        id: wheelResetTimer
        interval: 250
        onTriggered: groupSlot.wheelAccum = 0
    }

    function handleWheelStep(angleY) {
        if (!isGroup || childCount <= 1) {
            return;
        }
        wheelAccum += angleY;
        wheelResetTimer.restart();
        if (wheelAccum >= 120) {
            wheelAccum = 0;
            cycleChild(-1);
        } else if (wheelAccum <= -120) {
            wheelAccum = 0;
            cycleChild(1);
        }
    }

    // True when this multi-window app is acting as an Accordion:
    //   - Always when childCount > ungroupedMaxWindows (default: 3+ windows)
    //   - Selectively (right-to-left, only as needed) when the bar is crowded
    readonly property bool isAccordioned: isGroup && (
        childCount > rootController.ungroupedMaxWindows
        || rootController.isGroupCrowdAccordioned(groupKey)
    )

    readonly property bool isExpanded: isAccordioned && (
        isActive
        || (rootController.keepLastExpanded && rootController.lastActiveGroupKey === groupKey)
    )

    // Renders individual child tabs when either un-accordioned (e.g. 2 windows on
    // a spacious bar) OR when an Accordion is deployed/focused.
    readonly property bool showChildTabs: isGroup && (!isAccordioned || isExpanded)

    readonly property int visibleExpandedCount: showChildTabs
        ? Math.min(childCount, isAccordioned ? rootController.maxExpandedSlots : childCount)
        : 0
    readonly property bool hasHiddenExpanded: isAccordioned && isExpanded && childCount > rootController.maxExpandedSlots
    readonly property int hiddenExpandedCount: Math.max(0, childCount - rootController.maxExpandedSlots)

    readonly property int expandedStart: {
        if (!hasHiddenExpanded) {
            return 0;
        }
        const maxStart = Math.max(0, childCount - rootController.maxExpandedSlots);
        const focusIdx = activeChildIdx >= 0 ? activeChildIdx : bestChildIdx;
        let start = Math.max(0, Math.min(maxStart, overflowScrollOffset));
        if (focusIdx < start) {
            start = focusIdx;
        } else if (focusIdx >= start + rootController.maxExpandedSlots) {
            start = focusIdx - rootController.maxExpandedSlots + 1;
        }
        return Math.max(0, Math.min(maxStart, start));
    }

    // Slot contribution to barContainer's dynamic width layout
    readonly property int textPillSlots: {
        if (isLauncher) return 0;
        if (showChildTabs) return visibleExpandedCount;
        return 1;
    }

    readonly property int extraFixedWidth: {
        if (isLauncher) return rootController.launcherWidth;
        if (showChildTabs) {
            if (!isAccordioned) {
                return Math.max(0, visibleExpandedCount - 1) * rootController.slotSpacing;
            }
            const overflowW = hasHiddenExpanded ? 28 : 0;
            return 2 + overflowW;
        }
        return stackPeekWidth;
    }

    readonly property int targetWidth: {
        if (isLauncher) {
            return rootController.launcherWidth;
        }
        if (showChildTabs) {
            return (visibleExpandedCount * rootController.effectiveSlotWidth) + extraFixedWidth;
        }
        return rootController.effectiveSlotWidth + extraFixedWidth;
    }

    implicitWidth: targetWidth
    width: implicitWidth
    height: parent ? parent.height : 44

    Behavior on implicitWidth {
        NumberAnimation {
            duration: Kirigami.Units.shortDuration
            easing.type: Easing.OutCubic
        }
    }

    function recomputeChildSummary() {
        if (!isGroup || childMetaRepeater.count <= 0) {
            activeChildIdx = -1;
            bestChildIdx = 0;
            bestChildTitle = rootController.cleanTitle(rawTitle, appName);
            siblingSnapshots = [];
            return;
        }

        let foundActive = -1;
        let newestIdx = 0;
        let newestTs = -1;
        const snaps = [];

        for (let i = 0; i < childMetaRepeater.count; ++i) {
            const item = childMetaRepeater.itemAt(i);
            if (!item) continue;
            snaps.push({
                winUuid: item.childWinUuid,
                pid: item.childPid,
                rawTitle: item.childTitle
            });
            if (item.childIsActive) {
                foundActive = i;
            }
            const ts = item.childLastActivated ? Number(item.childLastActivated) : 0;
            if (!isNaN(ts) && ts > newestTs) {
                newestTs = ts;
                newestIdx = i;
            }
        }

        siblingSnapshots = snaps;
        activeChildIdx = foundActive;
        const chosen = foundActive >= 0
            ? foundActive
            : (bestChildIdx >= 0 && bestChildIdx < childMetaRepeater.count && newestTs <= 0
                ? bestChildIdx
                : newestIdx);
        bestChildIdx = chosen;

        const chosenItem = childMetaRepeater.itemAt(chosen);
        if (chosenItem) {
            bestChildTitle = rootController.cleanTitle(chosenItem.childTitle, chosenItem.childAppName || appName);
        } else {
            bestChildTitle = rootController.cleanTitle(rawTitle, appName);
        }
    }

    function cycleChild(delta) {
        if (!isGroup || childCount <= 1) {
            return;
        }
        const cur = activeChildIdx >= 0 ? activeChildIdx : bestChildIdx;
        const next = (cur + delta + childCount) % childCount;
        bestChildIdx = next;
        rootController.lastActiveGroupKey = groupKey;
        rootController.tasksModel.requestActivate(
            rootController.tasksModel.makeModelIndex(rowIndex, next)
        );
    }

    function syncMetaModel() {
        if (groupSlot.isGroup && groupSlot.rowIndex >= 0) {
            if (metaDelegateModel.model !== rootController.tasksModel) {
                metaDelegateModel.model = rootController.tasksModel;
            }
            metaDelegateModel.rootIndex = rootController.tasksModel.makeModelIndex(groupSlot.rowIndex);
        } else {
            metaDelegateModel.model = null;
        }
        recomputeChildSummary();
    }

    function syncExpandedModel() {
        if (groupSlot.isGroup && groupSlot.showChildTabs && groupSlot.rowIndex >= 0) {
            if (expandedDelegateModel.model !== rootController.tasksModel) {
                expandedDelegateModel.model = rootController.tasksModel;
            }
            expandedDelegateModel.rootIndex = rootController.tasksModel.makeModelIndex(groupSlot.rowIndex);
        } else {
            expandedDelegateModel.model = null;
        }
    }

    onIsActiveChanged: {
        if (isActive && !isLauncher) {
            rootController.lastActiveGroupKey = groupKey;
        }
        recomputeChildSummary();
    }

    onIsGroupChanged: {
        syncMetaModel();
        syncExpandedModel();
    }
    onShowChildTabsChanged: syncExpandedModel()
    onRowIndexChanged: {
        syncMetaModel();
        syncExpandedModel();
    }
    onRawTitleChanged: if (!isGroup) bestChildTitle = rootController.cleanTitle(rawTitle, appName)

    Component.onCompleted: {
        if (isActive && !isLauncher) {
            rootController.lastActiveGroupKey = groupKey;
        }
        syncMetaModel();
        syncExpandedModel();
    }

    // Dedicated DelegateModel #1 (ONLY for child metadata tracking — never shared!)
    DelegateModel {
        id: metaDelegateModel

        delegate: Item {
            required property int index
            required property var model
            readonly property string childTitle: String(model.display ?? "")
            readonly property string childAppName: String(model.AppName ?? "")
            readonly property int childPid: Number(model.AppPid ?? groupSlot.appPid)
            readonly property string childWinUuid: {
                const wins = model.WinIdList;
                if (wins && wins.length > 0) return String(wins[0]);
                return "child:" + groupSlot.rowIndex + ":" + index;
            }
            readonly property bool childIsActive: Boolean(model.IsActive)
            readonly property var childLastActivated: model.LastActivated

            onChildIsActiveChanged: {
                if (childIsActive) {
                    groupSlot.bestChildIdx = index;
                    rootController.lastActiveGroupKey = groupSlot.groupKey;
                }
                groupSlot.recomputeChildSummary();
            }
            onChildTitleChanged: groupSlot.recomputeChildSummary()
            onChildLastActivatedChanged: groupSlot.recomputeChildSummary()
        }
    }

    Item {
        visible: false
        Repeater {
            id: childMetaRepeater
            model: metaDelegateModel
            onCountChanged: Qt.callLater(groupSlot.recomputeChildSummary)
        }
    }

    // Dedicated DelegateModel #2 (ONLY for unfolded Accordion child tabs!)
    DelegateModel {
        id: expandedDelegateModel

        delegate: Item {
            id: childPill

            required property int index
            required property var model

            readonly property bool childActive: Boolean(model.IsActive)
            readonly property bool childMinimized: Boolean(model.IsMinimized)
            readonly property bool childUrgent: Boolean(model.IsDemandingAttention)
            readonly property int childPid: Number(model.AppPid ?? groupSlot.appPid)
            readonly property string childAppName: String(model.AppName ?? groupSlot.appName)
            readonly property string childAppId: String(model.AppId ?? groupSlot.appId)
            readonly property string childRawTitle: String(model.display ?? "")
            readonly property string childTitle: rootController.cleanTitle(childRawTitle, childAppName)
            readonly property var childIcon: model.decoration ?? groupSlot.appIcon
            readonly property var childWins: model.WinIdList ?? []
            readonly property string childWinUuid: (childWins.length > 0)
                ? String(childWins[0])
                : ("child:" + groupSlot.rowIndex + ":" + index)
            readonly property var childDesktops: model.VirtualDesktops ?? []
            readonly property bool childClosable: model.IsClosable !== false

            readonly property var childAudioState: {
                const _rev = rootController.audioRevision;
                const _snaps = groupSlot.siblingSnapshots;
                return rootController.getWindowAudioState(
                    childWinUuid,
                    childPid,
                    childRawTitle,
                    childAppName,
                    childAppId,
                    _snaps
                );
            }

            visible: !groupSlot.isAccordioned
                || (index >= groupSlot.expandedStart
                    && index < (groupSlot.expandedStart + rootController.maxExpandedSlots))
            width: visible ? rootController.effectiveSlotWidth : 0
            height: accordionRow.height

            // Flat full-height Breeze tab:
            //   - Inside deployed Accordion: neutral gray active tint + 1px hairlines
            //   - Un-accordioned (e.g. 2 windows on spacious bar): exact standalone tab look
            Rectangle {
                anchors.fill: parent
                color: {
                    if (childPill.childUrgent) {
                        return Qt.alpha(Kirigami.Theme.neutralTextColor, 0.18);
                    }
                    if (!groupSlot.isAccordioned) {
                        if (childPill.childActive) {
                            return childMouse.containsMouse
                                ? Qt.alpha(Kirigami.Theme.highlightColor, 0.16)
                                : Qt.alpha(Kirigami.Theme.highlightColor, 0.11);
                        }
                        if (childMouse.pressed) {
                            return Qt.alpha(Kirigami.Theme.textColor, 0.14);
                        }
                        if (childMouse.containsMouse) {
                            return Qt.alpha(Kirigami.Theme.textColor, 0.09);
                        }
                        return Qt.alpha(Kirigami.Theme.textColor, 0.04);
                    }
                    if (childMouse.pressed) {
                        return Qt.alpha(Kirigami.Theme.textColor, 0.15);
                    }
                    if (childPill.childActive) {
                        return childMouse.containsMouse
                            ? Qt.alpha(Kirigami.Theme.textColor, 0.13)
                            : Qt.alpha(Kirigami.Theme.textColor, 0.09);
                    }
                    if (childMouse.containsMouse) {
                        return Qt.alpha(Kirigami.Theme.textColor, 0.08);
                    }
                    return Qt.alpha(Kirigami.Theme.textColor, 0.03);
                }
                border.width: groupSlot.isAccordioned ? 0 : 1
                border.color: {
                    if (childPill.childUrgent) {
                        return Kirigami.Theme.neutralTextColor;
                    }
                    if (childPill.childActive) {
                        return Qt.alpha(Kirigami.Theme.highlightColor, 0.28);
                    }
                    if (childMouse.containsMouse) {
                        return Qt.alpha(Kirigami.Theme.textColor, 0.18);
                    }
                    return Qt.alpha(Kirigami.Theme.textColor, 0.09);
                }

                Behavior on color {
                    ColorAnimation { duration: Kirigami.Units.shortDuration }
                }
            }

            // Crisp 1px vertical Breeze divider between adjacent tabs inside a framed Accordion
            Rectangle {
                visible: groupSlot.isAccordioned && childPill.index > groupSlot.expandedStart
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.topMargin: 3
                width: 1
                color: Qt.alpha(Kirigami.Theme.textColor, 0.14)
            }

            // Full-width flat 3px top indicator bar (identical to standalone Breeze tabs):
            // vivid Plasma-blue on active child, crisp gray on inactive children.
            Rectangle {
                z: 5
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 3
                color: {
                    if (childPill.childUrgent) {
                        return Kirigami.Theme.neutralTextColor;
                    }
                    if (childPill.childActive) {
                        return Kirigami.Theme.highlightColor;
                    }
                    return Qt.alpha(Kirigami.Theme.textColor, childPill.childMinimized ? 0.16 : 0.36);
                }
            }

            MouseArea {
                id: childMouse
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor

                onPressed: (mouse) => {
                    if (mouse.button === Qt.MiddleButton) {
                        mouse.accepted = true;
                    }
                }

                onEntered: barController.showTooltipFor(childPill, {
                    groupRow: groupSlot.rowIndex,
                    childRow: childPill.index,
                    isGroup: true,
                    isLauncher: false,
                    mainTitle: childPill.childTitle,
                    appName: childPill.childAppName,
                    appIcon: childPill.childIcon,
                    singleWinUuid: (childPill.childWins.length > 0) ? String(childPill.childWins[0]) : "",
                    singleDesktopBadge: rootController.desktopTagForList(childPill.childDesktops),
                    singleClosable: childPill.childClosable
                })
                onExited: barController.scheduleTooltipHide()

                onWheel: (wheel) => groupSlot.handleWheelStep(wheel.angleDelta.y)

                onClicked: (mouse) => {
                    barController.hideTooltipNow();
                    const idx = rootController.tasksModel.makeModelIndex(groupSlot.rowIndex, childPill.index);
                    if (mouse.button === Qt.RightButton) {
                        rootController.openContextMenu(childPill, {
                            groupRow: groupSlot.rowIndex,
                            childRow: childPill.index,
                            isLauncher: false,
                            isGroup: false,
                            hasLauncher: groupSlot.hasLauncher,
                            launcherUrl: groupSlot.launcherUrl,
                            isMinimized: childPill.childMinimized,
                            isKeepAbove: Boolean(childPill.model.IsKeepAbove),
                            canNewInstance: groupSlot.canNewInstance,
                            isClosable: childPill.childClosable,
                            childCount: 1
                        });
                        return;
                    }
                    if (mouse.button === Qt.MiddleButton) {
                        rootController.handleMiddleClick(
                            groupSlot.rowIndex,
                            childPill.index,
                            false,
                            false,
                            childPill.childClosable
                        );
                        return;
                    }
                    if ((mouse.modifiers & Qt.ControlModifier) && rootController.ctrlClickCloses) {
                        if (mouse.modifiers & Qt.ShiftModifier) {
                            rootController.closeTaskOrGroup(groupSlot.rowIndex, -1, groupSlot.isClosable);
                        } else {
                            rootController.closeTaskOrGroup(groupSlot.rowIndex, childPill.index, childPill.childClosable);
                        }
                        return;
                    }
                    if (mouse.modifiers & Qt.ShiftModifier) {
                        rootController.tasksModel.requestNewInstance(idx);
                        return;
                    }
                    groupSlot.bestChildIdx = childPill.index;
                    rootController.lastActiveGroupKey = groupSlot.groupKey;
                    if (childPill.childActive && !childPill.childMinimized) {
                        rootController.tasksModel.requestToggleMinimized(idx);
                    } else {
                        rootController.tasksModel.requestActivate(idx);
                    }
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 7
                anchors.rightMargin: 6
                anchors.topMargin: 4
                anchors.bottomMargin: 2
                spacing: 7
                opacity: childPill.childMinimized ? 0.60 : 1.0

                Kirigami.Icon {
                    readonly property int iconPx: Math.max(24, childPill.height - 8)
                    source: childPill.childIcon
                    roundToIconSize: false
                    implicitWidth: iconPx
                    implicitHeight: iconPx
                    Layout.preferredWidth: iconPx
                    Layout.preferredHeight: iconPx
                    Layout.alignment: Qt.AlignVCenter
                }

                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    verticalAlignment: Text.AlignVCenter
                    text: childPill.childTitle
                    font.pointSize: Math.max(8.5, Kirigami.Theme.defaultFont.pointSize - 0.5)
                    color: Kirigami.Theme.textColor
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    lineHeight: 0.95
                }

                // Compact 16px clickable per-window speaker icon (no tooltip text)
                Item {
                    visible: childPill.childAudioState.hasAudio
                    implicitWidth: 22
                    implicitHeight: 22
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: childAudioMouse.pressed
                            ? Qt.alpha(Kirigami.Theme.textColor, 0.22)
                            : (childAudioMouse.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.12) : "transparent")
                    }

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: childPill.childAudioState.muted
                            ? "audio-volume-muted-symbolic"
                            : "audio-volume-high-symbolic"
                        isMask: true
                        roundToIconSize: false
                        color: Kirigami.Theme.textColor
                        opacity: childPill.childAudioState.muted ? 0.55 : 0.92
                        implicitWidth: 16
                        implicitHeight: 16
                        width: 16
                        height: 16
                    }

                    MouseArea {
                        id: childAudioMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            barController.hideTooltipNow();
                            rootController.toggleWindowAudioMute(
                                childPill.childWinUuid,
                                childPill.childPid,
                                childPill.childRawTitle,
                                childPill.childAppName,
                                childPill.childAppId,
                                groupSlot.siblingSnapshots
                            );
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 1. Closed Fixed/Pinned Launcher Icon (crisp full-size launcher icon)
    // =========================================================================
    Item {
        id: launcherButton
        visible: groupSlot.isLauncher
        anchors.fill: parent

        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 1
            anchors.bottomMargin: 1
            radius: Kirigami.Units.cornerRadius
            color: launcherMouse.pressed
                ? Qt.alpha(Kirigami.Theme.textColor, 0.14)
                : (launcherMouse.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.08) : "transparent")
            border.width: launcherMouse.containsMouse ? 1 : 0
            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.14)

            Behavior on color {
                ColorAnimation { duration: Kirigami.Units.shortDuration }
            }
        }

        Kirigami.Icon {
            readonly property int iconPx: Math.max(24, launcherButton.height - 6)
            anchors.centerIn: parent
            source: groupSlot.appIcon
            roundToIconSize: false
            implicitWidth: iconPx
            implicitHeight: iconPx
            width: iconPx
            height: iconPx
        }

        MouseArea {
            id: launcherMouse
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor

            onPressed: (mouse) => {
                if (mouse.button === Qt.MiddleButton) {
                    mouse.accepted = true;
                }
            }

            onEntered: barController.showTooltipFor(launcherButton, {
                groupRow: groupSlot.rowIndex,
                childRow: -1,
                isGroup: false,
                isLauncher: true,
                mainTitle: groupSlot.appName || groupSlot.rawTitle,
                appName: groupSlot.appName,
                appIcon: groupSlot.appIcon,
                singleWinUuid: "",
                singleDesktopBadge: "",
                singleClosable: false
            })
            onExited: barController.scheduleTooltipHide()

            onClicked: (mouse) => {
                barController.hideTooltipNow();
                if (mouse.button === Qt.RightButton) {
                    rootController.openContextMenu(launcherButton, {
                        groupRow: groupSlot.rowIndex,
                        childRow: -1,
                        isLauncher: true,
                        isGroup: false,
                        hasLauncher: true,
                        launcherUrl: groupSlot.launcherUrl,
                        isMinimized: false,
                        isKeepAbove: false,
                        canNewInstance: false,
                        isClosable: false,
                        childCount: 0
                    });
                    return;
                }
                if ((mouse.modifiers & Qt.ControlModifier) && rootController.ctrlClickCloses) {
                    return;
                }
                if (mouse.button === Qt.MiddleButton || (mouse.modifiers & Qt.ShiftModifier)) {
                    rootController.openNewInstance(groupSlot.rowIndex, false, true);
                    return;
                }
                const idx = rootController.tasksModel.makeModelIndex(groupSlot.rowIndex);
                rootController.tasksModel.requestActivate(idx);
            }
        }
    }

    // =========================================================================
    // 2 & 3. Single Opened Window (1 layer) OR Folded Stack (2 or 3 layers max)
    //        Built directly with KDE's native `widgets/tasks` Breeze SVG!
    // =========================================================================
    Item {
        id: singleOrFoldedItem
        visible: !groupSlot.isLauncher && !groupSlot.showChildTabs
        anchors.fill: parent

        // Front tab (Layer 1) — flush flat Breeze tab matching stock `widgets/tasks`
        Item {
            id: pillBg
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.rightMargin: groupSlot.stackPeekWidth

            Rectangle {
                anchors.fill: parent
                color: {
                    if (groupSlot.isUrgent) {
                        return Qt.alpha(Kirigami.Theme.neutralTextColor, 0.18);
                    }
                    if (groupSlot.isActive) {
                        return pillMouse.containsMouse
                            ? Qt.alpha(Kirigami.Theme.highlightColor, 0.16)
                            : Qt.alpha(Kirigami.Theme.highlightColor, 0.11);
                    }
                    if (pillMouse.pressed) {
                        return Qt.alpha(Kirigami.Theme.textColor, 0.14);
                    }
                    if (pillMouse.containsMouse) {
                        return Qt.alpha(Kirigami.Theme.textColor, 0.09);
                    }
                    return Qt.alpha(Kirigami.Theme.textColor, 0.04);
                }
                border.width: 1
                border.color: {
                    if (groupSlot.isUrgent) {
                        return Kirigami.Theme.neutralTextColor;
                    }
                    if (groupSlot.isActive) {
                        return Qt.alpha(Kirigami.Theme.highlightColor, 0.28);
                    }
                    if (pillMouse.containsMouse) {
                        return Qt.alpha(Kirigami.Theme.textColor, 0.18);
                    }
                    return Qt.alpha(Kirigami.Theme.textColor, 0.09);
                }

                Behavior on color {
                    ColorAnimation { duration: Kirigami.Units.shortDuration }
                }
            }

            // Full-width flat 3px top indicator bar strictly on TOP ONLY:
            // vivid Plasma-blue when active, neutral gray when inactive.
            Rectangle {
                z: 5
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 3
                color: {
                    if (groupSlot.isUrgent) {
                        return Kirigami.Theme.neutralTextColor;
                    }
                    if (groupSlot.isActive) {
                        return Kirigami.Theme.highlightColor;
                    }
                    return Qt.alpha(Kirigami.Theme.textColor, (!groupSlot.isGroup && groupSlot.isMinimized) ? 0.16 : 0.36);
                }
            }

            MouseArea {
                id: pillMouse
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor

                onPressed: (mouse) => {
                    if (mouse.button === Qt.MiddleButton) {
                        mouse.accepted = true;
                    }
                }

                onEntered: barController.showTooltipFor(pillBg, {
                    groupRow: groupSlot.rowIndex,
                    childRow: -1,
                    isGroup: groupSlot.isGroup,
                    isLauncher: false,
                    mainTitle: groupSlot.isGroup
                        ? (groupSlot.appName || groupSlot.bestChildTitle)
                        : rootController.cleanTitle(groupSlot.rawTitle, groupSlot.appName),
                    appName: groupSlot.appName,
                    appIcon: groupSlot.appIcon,
                    singleWinUuid: (groupSlot.winIdList.length > 0) ? String(groupSlot.winIdList[0]) : "",
                    singleDesktopBadge: rootController.desktopTagForList(groupSlot.virtualDesktops),
                    singleClosable: groupSlot.isClosable
                })
                onExited: barController.scheduleTooltipHide()

                onWheel: (wheel) => groupSlot.handleWheelStep(wheel.angleDelta.y)

                onClicked: (mouse) => {
                    barController.hideTooltipNow();
                    if (mouse.button === Qt.RightButton) {
                        rootController.openContextMenu(pillBg, {
                            groupRow: groupSlot.rowIndex,
                            childRow: -1,
                            isLauncher: false,
                            isGroup: groupSlot.isGroup,
                            hasLauncher: groupSlot.hasLauncher,
                            launcherUrl: groupSlot.launcherUrl,
                            isMinimized: groupSlot.isMinimized,
                            isKeepAbove: Boolean(groupSlot.taskData.IsKeepAbove),
                            canNewInstance: groupSlot.canNewInstance,
                            isClosable: groupSlot.isClosable,
                            childCount: groupSlot.childCount
                        });
                        return;
                    }
                    if (mouse.button === Qt.MiddleButton) {
                        rootController.handleMiddleClick(
                            groupSlot.rowIndex,
                            -1,
                            groupSlot.isGroup,
                            false,
                            groupSlot.isClosable
                        );
                        return;
                    }
                    if ((mouse.modifiers & Qt.ControlModifier) && rootController.ctrlClickCloses) {
                        rootController.closeTaskOrGroup(groupSlot.rowIndex, -1, groupSlot.isClosable);
                        return;
                    }
                    if (mouse.modifiers & Qt.ShiftModifier) {
                        rootController.openNewInstance(groupSlot.rowIndex, groupSlot.isGroup, false);
                        return;
                    }
                    if (groupSlot.isGroup) {
                        rootController.lastActiveGroupKey = groupSlot.groupKey;
                        const childIdx = Math.max(0, Math.min(groupSlot.childCount - 1, groupSlot.bestChildIdx));
                        rootController.tasksModel.requestActivate(
                            rootController.tasksModel.makeModelIndex(groupSlot.rowIndex, childIdx)
                        );
                    } else {
                        const idx = rootController.tasksModel.makeModelIndex(groupSlot.rowIndex);
                        if (groupSlot.isActive && !groupSlot.isMinimized) {
                            rootController.tasksModel.requestToggleMinimized(idx);
                        } else {
                            rootController.lastActiveGroupKey = groupSlot.groupKey;
                            rootController.tasksModel.requestActivate(idx);
                        }
                    }
                }
            }

            RowLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.leftMargin: 7
                anchors.rightMargin: 6
                anchors.topMargin: 4
                anchors.bottomMargin: (groupSlot.isGroup && rootController.showSegments) ? 5 : 2
                spacing: 8
                opacity: (!groupSlot.isGroup && groupSlot.isMinimized) ? 0.60 : 1.0

                Item {
                    readonly property int iconPx: Math.max(24, pillBg.height - 8)
                    implicitWidth: iconPx
                    implicitHeight: iconPx
                    Layout.preferredWidth: iconPx
                    Layout.preferredHeight: iconPx
                    Layout.alignment: Qt.AlignVCenter

                    Kirigami.Icon {
                        anchors.fill: parent
                        source: groupSlot.appIcon
                        roundToIconSize: false
                    }

                    Rectangle {
                        visible: groupSlot.isGroup && rootController.showCountBadge
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.rightMargin: -3
                        anchors.bottomMargin: -2
                        implicitWidth: Math.max(14, badgeNum.implicitWidth + 5)
                        implicitHeight: 14
                        radius: 7
                        color: Kirigami.Theme.highlightColor
                        border.width: 1
                        border.color: Kirigami.Theme.backgroundColor

                        PlasmaComponents.Label {
                            id: badgeNum
                            anchors.centerIn: parent
                            text: String(groupSlot.childCount)
                            font.pixelSize: 9
                            font.weight: Font.Bold
                            color: Kirigami.Theme.highlightedTextColor
                        }
                    }
                }

                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    verticalAlignment: Text.AlignVCenter
                    text: groupSlot.isGroup
                        ? (groupSlot.bestChildTitle || rootController.cleanTitle(groupSlot.rawTitle, groupSlot.appName))
                        : rootController.cleanTitle(groupSlot.rawTitle, groupSlot.appName)
                    font.pointSize: Math.max(8.5, Kirigami.Theme.defaultFont.pointSize - 0.5)
                    color: Kirigami.Theme.textColor
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    lineHeight: 0.95
                }

                // Compact 16px clickable speaker icon (no tooltip text)
                Item {
                    id: pillAudioBtn
                    visible: groupSlot.audioState.hasAudio
                    implicitWidth: 22
                    implicitHeight: 22
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: pillAudioMouse.pressed
                            ? Qt.alpha(Kirigami.Theme.textColor, 0.22)
                            : (pillAudioMouse.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.12) : "transparent")
                    }

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        source: groupSlot.audioState.muted
                            ? "audio-volume-muted-symbolic"
                            : "audio-volume-high-symbolic"
                        isMask: true
                        roundToIconSize: false
                        color: Kirigami.Theme.textColor
                        opacity: groupSlot.audioState.muted ? 0.55 : 0.92
                        implicitWidth: 16
                        implicitHeight: 16
                        width: 16
                        height: 16
                    }

                    MouseArea {
                        id: pillAudioMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            barController.hideTooltipNow();
                            rootController.toggleAppAudioMute(groupSlot.appPid, groupSlot.appName, groupSlot.appId);
                        }
                    }
                }
            }

            // Optional bottom micro-segments (off by default; selectable in Configure)
            RowLayout {
                visible: groupSlot.isGroup && rootController.showSegments
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 7
                anchors.rightMargin: 7
                anchors.bottomMargin: 2
                height: 2
                spacing: 3

                Repeater {
                    model: Math.min(groupSlot.childCount, 6)

                    delegate: Rectangle {
                        required property int index
                        Layout.fillWidth: true
                        height: 2
                        radius: 1
                        color: index === Math.min(groupSlot.bestChildIdx, 5)
                            ? Kirigami.Theme.highlightColor
                            : Qt.alpha(Kirigami.Theme.textColor, 0.30)
                    }
                }
            }
        }

        // Layer 2 right-edge peek (matching flat Breeze tab sliver with top gray cap — zero bleed!)
        Item {
            id: layer2Peek
            visible: groupSlot.stackLayers >= 2
            anchors.left: pillBg.right
            anchors.top: pillBg.top
            anchors.bottom: pillBg.bottom
            anchors.topMargin: 2
            anchors.bottomMargin: 2
            width: 5
            clip: true

            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                width: 14
                color: pillMouse.containsMouse
                    ? Qt.alpha(Kirigami.Theme.textColor, 0.08)
                    : Qt.alpha(Kirigami.Theme.textColor, 0.04)
                border.width: 1
                border.color: pillMouse.containsMouse
                    ? Qt.alpha(Kirigami.Theme.textColor, 0.22)
                    : Qt.alpha(Kirigami.Theme.textColor, 0.14)

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 3
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.30)
                }
            }
        }

        // Layer 3 right-edge peek (3+ windows, max 3 layers total, zero bleed!)
        Item {
            id: layer3Peek
            visible: groupSlot.stackLayers >= 3
            anchors.left: layer2Peek.right
            anchors.top: pillBg.top
            anchors.bottom: pillBg.bottom
            anchors.topMargin: 4
            anchors.bottomMargin: 4
            width: 5
            clip: true

            Rectangle {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                width: 14
                color: pillMouse.containsMouse
                    ? Qt.alpha(Kirigami.Theme.textColor, 0.06)
                    : Qt.alpha(Kirigami.Theme.textColor, 0.03)
                border.width: 1
                border.color: pillMouse.containsMouse
                    ? Qt.alpha(Kirigami.Theme.textColor, 0.16)
                    : Qt.alpha(Kirigami.Theme.textColor, 0.11)

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 3
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.22)
                }
            }
        }
    }

    // =========================================================================
    // 4. Child Tabs View:
    //    - Un-accordioned (<= ungroupedMaxWindows on uncrowded bar): normal flat tabs
    //    - Deployed Accordion: seamless flat tabs inside crisp Plasma-blue outer frame
    // =========================================================================
    Item {
        id: accordionFrame
        visible: groupSlot.showChildTabs
        anchors.fill: parent

        // Light airy blue outer backdrop tying deployed Accordion tabs together
        Rectangle {
            visible: groupSlot.isAccordioned
            anchors.fill: parent
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.06)
        }

        Row {
            id: accordionRow
            anchors.fill: parent
            anchors.leftMargin: groupSlot.isAccordioned ? 1 : 0
            anchors.rightMargin: groupSlot.isAccordioned ? 1 : 0
            anchors.topMargin: 0
            anchors.bottomMargin: groupSlot.isAccordioned ? 1 : 0
            spacing: groupSlot.isAccordioned ? 0 : rootController.slotSpacing

            Repeater {
                model: expandedDelegateModel
            }

            Rectangle {
                id: overflowChip
                visible: groupSlot.hasHiddenExpanded
                width: visible ? 28 : 0
                height: accordionRow.height
                color: overflowMouse.containsMouse
                    ? Qt.alpha(Kirigami.Theme.highlightColor, 0.20)
                    : Qt.alpha(Kirigami.Theme.textColor, 0.05)

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.topMargin: 3
                    width: 1
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.14)
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: 3
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.26)
                }

                PlasmaComponents.Label {
                    anchors.centerIn: parent
                    text: "+" + groupSlot.hiddenExpandedCount
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    font.weight: Font.Bold
                    color: Kirigami.Theme.textColor
                }

                MouseArea {
                    id: overflowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onPressed: (mouse) => {
                        if (mouse.button === Qt.MiddleButton) {
                            mouse.accepted = true;
                        }
                    }
                    onEntered: barController.showTooltipFor(overflowChip, {
                        groupRow: groupSlot.rowIndex,
                        childRow: -1,
                        isGroup: true,
                        isLauncher: false,
                        mainTitle: groupSlot.appName,
                        appName: groupSlot.appName,
                        appIcon: groupSlot.appIcon,
                        singleWinUuid: "",
                        singleDesktopBadge: "",
                        singleClosable: false
                    })
                    onExited: barController.scheduleTooltipHide()
                    onClicked: (mouse) => {
                        barController.hideTooltipNow();
                        if ((mouse.modifiers & Qt.ControlModifier) && rootController.ctrlClickCloses) {
                            rootController.closeTaskOrGroup(groupSlot.rowIndex, -1, groupSlot.isClosable);
                        } else if (mouse.button === Qt.MiddleButton || (mouse.modifiers & Qt.ShiftModifier)) {
                            rootController.openNewInstance(groupSlot.rowIndex, true, false);
                        } else {
                            groupSlot.cycleChild(1);
                        }
                    }
                }
            }
        }

        // Crisp 1px Plasma-blue outer perimeter framing a deployed Accordion (left, right, bottom)
        Rectangle {
            visible: groupSlot.isAccordioned
            z: 10
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.72)
        }
        Rectangle {
            visible: groupSlot.isAccordioned
            z: 10
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.72)
        }
        Rectangle {
            visible: groupSlot.isAccordioned
            z: 10
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: Qt.alpha(Kirigami.Theme.highlightColor, 0.72)
        }
    }
}
