import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.taskmanager as TaskManager
import org.kde.plasma.workspace.dbus as DBus

PlasmoidItem {
    id: root

    // Inline panel widget — no popup representation needed
    preferredRepresentation: fullRepresentation

    // --- KWin Virtual Desktop & Activity Models ---
    TaskManager.VirtualDesktopInfo {
        id: vdInfo
    }

    TaskManager.ActivityInfo {
        id: activityInfo
    }

    readonly property int totalDesktops: Math.max(1, vdInfo.numberOfDesktops)
    readonly property var desktopIds: vdInfo.desktopIds
    readonly property var desktopNames: vdInfo.desktopNames
    readonly property int currentDesktopIndex: {
        const ids = vdInfo.desktopIds;
        if (!ids || ids.length === 0) {
            return 0;
        }
        const idx = ids.indexOf(vdInfo.currentDesktop);
        return idx >= 0 ? idx : 0;
    }

    // --- Sliding Window (max N visible + left/right overflow indicators) ---
    readonly property int maxVisible: Math.max(1, Plasmoid.configuration.maxVisibleDesktops || 3)
    property int windowStart: 0

    function syncWindowToActive() {
        const maxStart = Math.max(0, totalDesktops - maxVisible);
        let start = Math.max(0, Math.min(windowStart, maxStart));
        if (currentDesktopIndex < start) {
            start = currentDesktopIndex;
        } else if (currentDesktopIndex >= start + maxVisible) {
            start = currentDesktopIndex - maxVisible + 1;
        }
        windowStart = Math.max(0, Math.min(start, maxStart));
    }

    onCurrentDesktopIndexChanged: syncWindowToActive()
    onTotalDesktopsChanged: syncWindowToActive()
    onMaxVisibleChanged: syncWindowToActive()
    Component.onCompleted: syncWindowToActive()

    readonly property int visibleCount: Math.min(maxVisible, totalDesktops)
    readonly property bool hasLeftOverflow: windowStart > 0
    readonly property bool hasRightOverflow: (windowStart + visibleCount) < totalDesktops
    readonly property int leftOverflowCount: windowStart
    readonly property int rightOverflowCount: Math.max(0, totalDesktops - (windowStart + visibleCount))

    // --- Theme-reactive luminance check (works on Breeze Dark, Breeze Light, Twilight, etc.) ---
    readonly property bool isDarkTheme: (
        Kirigami.Theme.backgroundColor.r * 0.299 +
        Kirigami.Theme.backgroundColor.g * 0.587 +
        Kirigami.Theme.backgroundColor.b * 0.114
    ) < 0.5

    readonly property real darkenFactor: Math.max(0.15, Math.min(0.80, (Plasmoid.configuration.activeDarkenPercent || 56) / 100.0))

    // --- KWin D-Bus Navigation (Wayland VirtualDesktopManager + /KWin fallback) ---
    function switchToDesktop(zeroIdx) {
        const clamped = Math.max(0, Math.min(totalDesktops - 1, zeroIdx));
        const ids = vdInfo.desktopIds;
        const targetUuid = (ids && clamped < ids.length && typeof ids[clamped] === "string")
            ? ids[clamped]
            : "";

        function callLegacyFallback() {
            const legacyMsg = {
                service: "org.kde.KWin",
                path: "/KWin",
                iface: "org.kde.KWin",
                member: "setCurrentDesktop",
                arguments: [new DBus.int32(clamped + 1)]
            } as DBus.dbusMessage;
            const legacyReply = DBus.SessionBus.asyncCall(legacyMsg);
            if (legacyReply) {
                legacyReply.finished.connect(() => {
                    if (legacyReply.isError) {
                        console.warn("bioshock.pager setCurrentDesktop failed:", legacyReply.error.message);
                    }
                    legacyReply.destroy();
                });
            }
        }

        if (targetUuid.length > 0) {
            const msg = {
                service: "org.kde.KWin",
                path: "/VirtualDesktopManager",
                iface: "org.freedesktop.DBus.Properties",
                member: "Set",
                arguments: [
                    new DBus.string("org.kde.KWin.VirtualDesktopManager"),
                    new DBus.string("current"),
                    new DBus.variant(new DBus.string(targetUuid))
                ]
            } as DBus.dbusMessage;
            const reply = DBus.SessionBus.asyncCall(msg);
            if (reply) {
                reply.finished.connect(() => {
                    const failed = reply.isError;
                    reply.destroy();
                    if (failed) {
                        callLegacyFallback();
                    }
                });
                return;
            }
        }

        callLegacyFallback();
    }

    function stepDesktop(delta) {
        let next = currentDesktopIndex + delta;
        if (Plasmoid.configuration.wrapScroll) {
            next = (next + totalDesktops) % totalDesktops;
        } else {
            next = Math.max(0, Math.min(totalDesktops - 1, next));
        }
        if (next !== currentDesktopIndex) {
            switchToDesktop(next);
        }
    }

    function shiftAndStep(delta) {
        const maxStart = Math.max(0, totalDesktops - maxVisible);
        const newStart = Math.max(0, Math.min(maxStart, windowStart + delta));
        windowStart = newStart;
        const target = Math.max(0, Math.min(totalDesktops - 1, currentDesktopIndex + delta));
        switchToDesktop(target);
    }

    function addVirtualDesktop() {
        const nextNum = totalDesktops + 1;
        const msg = {
            service: "org.kde.KWin",
            path: "/VirtualDesktopManager",
            iface: "org.kde.KWin.VirtualDesktopManager",
            member: "createDesktop",
            arguments: [
                new DBus.uint32(totalDesktops),
                new DBus.string("Desktop " + nextNum)
            ]
        } as DBus.dbusMessage;
        const reply = DBus.SessionBus.asyncCall(msg);
        if (reply) {
            reply.finished.connect(() => reply.destroy());
        }
    }

    toolTipMainText: {
        const names = desktopNames;
        if (names && currentDesktopIndex < names.length && names[currentDesktopIndex]) {
            return names[currentDesktopIndex];
        }
        return "Desktop " + (currentDesktopIndex + 1);
    }
    toolTipSubText: "Workspace " + (currentDesktopIndex + 1) + " of " + totalDesktops

    // =========================================================================
    // Inline Top Bar Pager
    // =========================================================================
    fullRepresentation: Item {
        id: pagerRoot

        readonly property int boxGap: Math.max(0, Math.min(8, Plasmoid.configuration.boxSpacing !== undefined ? Plasmoid.configuration.boxSpacing : 1))
        readonly property real screenRatio: {
            const w = Screen.width > 0 ? Screen.width : 16;
            const h = Screen.height > 0 ? Screen.height : 10;
            return Math.max(1.3, Math.min(2.2, w / h));
        }
        readonly property real heightScale: Math.max(0.55, Math.min(1.0, (Plasmoid.configuration.boxHeightPercent || 100) / 100.0))
        readonly property int boxHeight: Math.max(16, Math.round(height * heightScale))
        readonly property int boxWidth: Math.round(boxHeight * screenRatio)
        property int wheelAccum: 0

        Layout.minimumWidth: mainRow.implicitWidth
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.fillHeight: true

        Timer {
            id: wheelResetTimer
            interval: 250
            onTriggered: pagerRoot.wheelAccum = 0
        }

        // Mouse wheel / touchpad scroll across the pager switches desktops (1 detent = 120)
        WheelHandler {
            enabled: Plasmoid.configuration.scrollSwitchesDesktop !== false
            onWheel: (event) => {
                const delta = Math.abs(event.angleDelta.y) >= Math.abs(event.angleDelta.x)
                    ? event.angleDelta.y
                    : event.angleDelta.x;
                pagerRoot.wheelAccum += delta;
                wheelResetTimer.restart();
                if (pagerRoot.wheelAccum >= 120) {
                    pagerRoot.wheelAccum = 0;
                    root.stepDesktop(-1);
                } else if (pagerRoot.wheelAccum <= -120) {
                    pagerRoot.wheelAccum = 0;
                    root.stepDesktop(1);
                }
            }
        }

        RowLayout {
            id: mainRow
            anchors.centerIn: parent
            spacing: pagerRoot.boxGap

            // --- Left Overflow Indicator (<) ---
            Rectangle {
                visible: root.hasLeftOverflow
                implicitWidth: Math.max(16, Math.round(pagerRoot.boxHeight * 0.62))
                implicitHeight: pagerRoot.boxHeight
                radius: Math.min(3, Kirigami.Units.cornerRadius)
                color: leftArrowMouse.containsMouse
                    ? Qt.alpha(Kirigami.Theme.textColor, 0.14)
                    : Qt.alpha(Kirigami.Theme.textColor, 0.04)
                border.width: 1
                border.color: Qt.alpha(Kirigami.Theme.textColor, 0.16)

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "go-previous-symbolic"
                    isMask: true
                    color: Kirigami.Theme.textColor
                    opacity: leftArrowMouse.containsMouse ? 1.0 : 0.78
                    implicitWidth: Math.max(12, Math.round(pagerRoot.boxHeight * 0.45))
                    implicitHeight: implicitWidth
                }

                MouseArea {
                    id: leftArrowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shiftAndStep(-1)
                }

                PlasmaComponents.ToolTip.text: root.leftOverflowCount === 1
                    ? "1 more desktop to the left"
                    : (root.leftOverflowCount + " more desktops to the left")
                PlasmaComponents.ToolTip.visible: leftArrowMouse.containsMouse
                PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
            }

            // --- Visible Desktop Slots (max N) ---
            Repeater {
                model: root.visibleCount

                delegate: Rectangle {
                    id: desktopBox

                    required property int index
                    readonly property int desktopIdx: root.windowStart + index
                    readonly property var desktopId: (root.desktopIds && desktopIdx < root.desktopIds.length)
                        ? root.desktopIds[desktopIdx]
                        : (desktopIdx + 1)
                    readonly property string desktopName: (root.desktopNames && desktopIdx < root.desktopNames.length && root.desktopNames[desktopIdx])
                        ? root.desktopNames[desktopIdx]
                        : ("Desktop " + (desktopIdx + 1))
                    readonly property bool isCurrent: desktopIdx === root.currentDesktopIndex

                    implicitWidth: pagerRoot.boxWidth
                    implicitHeight: pagerRoot.boxHeight
                    radius: Math.min(3, Kirigami.Units.cornerRadius)

                    // Fedora Xfce gray-on-gray look: inactive desktops stay calm gray,
                    // selected desktop darkens its background clearly in both Light & Dark themes.
                    color: {
                        if (isCurrent) {
                            const alpha = root.isDarkTheme
                                ? root.darkenFactor
                                : (root.darkenFactor * 0.45);
                            return Qt.rgba(0, 0, 0, alpha);
                        }
                        if (boxMouse.containsMouse) {
                            return root.isDarkTheme
                                ? Qt.alpha(Kirigami.Theme.textColor, 0.16)
                                : Qt.rgba(0, 0, 0, 0.10);
                        }
                        return root.isDarkTheme
                            ? Qt.alpha(Kirigami.Theme.textColor, 0.10)
                            : Qt.rgba(0, 0, 0, 0.05);
                    }

                    border.width: 1
                    border.color: {
                        if (isCurrent) {
                            return root.isDarkTheme
                                ? Qt.alpha(Kirigami.Theme.textColor, 0.42)
                                : Qt.rgba(0, 0, 0, 0.45);
                        }
                        if (boxMouse.containsMouse) {
                            return Qt.alpha(Kirigami.Theme.textColor, 0.34);
                        }
                        return Qt.alpha(Kirigami.Theme.textColor, 0.22);
                    }

                    Behavior on color {
                        ColorAnimation { duration: Kirigami.Units.shortDuration }
                    }
                    Behavior on border.color {
                        ColorAnimation { duration: Kirigami.Units.shortDuration }
                    }

                    // Per-desktop window list (only active when showWindows is enabled)
                    TaskManager.TasksModel {
                        id: desktopTasks
                        virtualDesktop: desktopBox.desktopId
                        activity: activityInfo.currentActivity
                        filterByVirtualDesktop: true
                        filterByActivity: true
                        filterMinimized: true
                        filterHidden: true
                        groupMode: TaskManager.TasksModel.GroupDisabled
                        sortMode: TaskManager.TasksModel.SortDisabled
                    }

                    // Miniature window canvas
                    Item {
                        id: windowCanvas
                        visible: Plasmoid.configuration.showWindows !== false
                        anchors.fill: parent
                        anchors.margins: 1
                        clip: true

                        Repeater {
                            model: windowCanvas.visible ? desktopTasks : null

                            delegate: Rectangle {
                                readonly property rect scrGeo: (model.ScreenGeometry && model.ScreenGeometry.width > 0 && model.ScreenGeometry.height > 0)
                                    ? model.ScreenGeometry
                                    : Qt.rect(0, 0, Math.max(1, Screen.width), Math.max(1, Screen.height))
                                readonly property rect winGeo: model.Geometry ?? Qt.rect(0, 0, 0, 0)
                                readonly property bool winActive: Boolean(model.IsActive)
                                readonly property bool winUrgent: Boolean(model.IsDemandingAttention)
                                // TasksModel's internal demandingAttentionSkipsFilters=true lets
                                // urgent windows bypass filterByVirtualDesktop (for taskbars);
                                // explicitly verify desktop membership so an urgent window only
                                // highlights on the virtual desktop(s) it actually lives on.
                                readonly property bool onThisDesktop: {
                                    if (Boolean(model.IsOnAllVirtualDesktops)) {
                                        return true;
                                    }
                                    const vds = model.VirtualDesktops;
                                    if (!vds || typeof vds.length !== "number" || vds.length === 0) {
                                        return false;
                                    }
                                    const target = String(desktopBox.desktopId);
                                    for (let i = 0; i < vds.length; ++i) {
                                        if (vds[i] === desktopBox.desktopId || String(vds[i]) === target) {
                                            return true;
                                        }
                                    }
                                    return false;
                                }

                                visible: Boolean(model.IsWindow)
                                    && onThisDesktop
                                    && !Boolean(model.IsMinimized)
                                    && !Boolean(model.SkipPager)
                                    && winGeo.width > 0
                                    && winGeo.height > 0

                                z: model.StackingOrder ?? 0

                                x: Math.max(0, Math.min(windowCanvas.width - 2,
                                    Math.round(((winGeo.x - scrGeo.x) / scrGeo.width) * windowCanvas.width)))
                                y: Math.max(0, Math.min(windowCanvas.height - 2,
                                    Math.round(((winGeo.y - scrGeo.y) / scrGeo.height) * windowCanvas.height)))
                                width: Math.max(3, Math.min(windowCanvas.width - x,
                                    Math.round((winGeo.width / scrGeo.width) * windowCanvas.width)))
                                height: Math.max(3, Math.min(windowCanvas.height - y,
                                    Math.round((winGeo.height / scrGeo.height) * windowCanvas.height)))

                                radius: 1

                                // Calm, modern-Xfce window rectangles (no bright whiteish blobs)
                                color: {
                                    if (root.isDarkTheme) {
                                        return winActive
                                            ? Qt.alpha(Kirigami.Theme.textColor, 0.28)
                                            : Qt.alpha(Kirigami.Theme.textColor, 0.14);
                                    }
                                    return winActive
                                        ? Qt.alpha(Kirigami.Theme.backgroundColor, 0.92)
                                        : Qt.alpha(Kirigami.Theme.backgroundColor, 0.65);
                                }

                                border.width: 1
                                border.color: {
                                    if (winUrgent) {
                                        return Kirigami.Theme.neutralTextColor;
                                    }
                                    if (root.isDarkTheme) {
                                        return winActive
                                            ? Qt.alpha(Kirigami.Theme.textColor, 0.56)
                                            : Qt.alpha(Kirigami.Theme.textColor, 0.28);
                                    }
                                    return winActive
                                        ? Qt.rgba(0, 0, 0, 0.48)
                                        : Qt.rgba(0, 0, 0, 0.24);
                                }
                            }
                        }
                    }

                    // Optional Fedora-KDE blue desktop counter in the top-right corner
                    PlasmaComponents.Label {
                        visible: Plasmoid.configuration.showDesktopNumbers === true
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 1
                        anchors.rightMargin: 3
                        z: 100
                        text: String(desktopBox.desktopIdx + 1)
                        font.pixelSize: Math.max(8, Math.round(pagerRoot.boxHeight * 0.28))
                        font.weight: Font.Bold
                        color: Kirigami.Theme.highlightColor
                        opacity: desktopBox.isCurrent ? 1.0 : 0.85
                    }

                    MouseArea {
                        id: boxMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.switchToDesktop(desktopBox.desktopIdx)
                    }

                    PlasmaComponents.ToolTip.text: desktopBox.desktopName
                    PlasmaComponents.ToolTip.visible: boxMouse.containsMouse
                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                }
            }

            // --- Right Overflow Indicator (>) ---
            Rectangle {
                visible: root.hasRightOverflow
                implicitWidth: Math.max(16, Math.round(pagerRoot.boxHeight * 0.62))
                implicitHeight: pagerRoot.boxHeight
                radius: Math.min(3, Kirigami.Units.cornerRadius)
                color: rightArrowMouse.containsMouse
                    ? Qt.alpha(Kirigami.Theme.textColor, 0.14)
                    : Qt.alpha(Kirigami.Theme.textColor, 0.04)
                border.width: 1
                border.color: Qt.alpha(Kirigami.Theme.textColor, 0.16)

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "go-next-symbolic"
                    isMask: true
                    color: Kirigami.Theme.textColor
                    opacity: rightArrowMouse.containsMouse ? 1.0 : 0.78
                    implicitWidth: Math.max(12, Math.round(pagerRoot.boxHeight * 0.45))
                    implicitHeight: implicitWidth
                }

                MouseArea {
                    id: rightArrowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.shiftAndStep(1)
                }

                PlasmaComponents.ToolTip.text: root.rightOverflowCount === 1
                    ? "1 more desktop to the right"
                    : (root.rightOverflowCount + " more desktops to the right")
                PlasmaComponents.ToolTip.visible: rightArrowMouse.containsMouse
                PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
            }

            // --- Optional '+' Button to Add a Virtual Desktop ---
            Rectangle {
                visible: Plasmoid.configuration.showAddButton === true
                implicitWidth: pagerRoot.boxHeight
                implicitHeight: pagerRoot.boxHeight
                radius: Math.min(3, Kirigami.Units.cornerRadius)
                color: addMouse.containsMouse
                    ? Qt.alpha(Kirigami.Theme.textColor, 0.12)
                    : "transparent"
                border.width: addMouse.containsMouse ? 1 : 0
                border.color: Qt.alpha(Kirigami.Theme.textColor, 0.20)

                Kirigami.Icon {
                    anchors.centerIn: parent
                    source: "list-add-symbolic"
                    isMask: true
                    color: Kirigami.Theme.textColor
                    opacity: addMouse.containsMouse ? 1.0 : 0.7
                    implicitWidth: Math.max(12, Math.round(pagerRoot.boxHeight * 0.45))
                    implicitHeight: implicitWidth
                }

                MouseArea {
                    id: addMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.addVirtualDesktop()
                }

                PlasmaComponents.ToolTip.text: "Add virtual desktop"
                PlasmaComponents.ToolTip.visible: addMouse.containsMouse
                PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
        }
    }
}
