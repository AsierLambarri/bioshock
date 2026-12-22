import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kcmutils as KCM
import org.kde.notificationmanager as NotificationManager
import org.kde.plasma.workspace.calendar as PlasmaCalendar

PlasmoidItem {
    id: root

    switchWidth: Kirigami.Units.gridUnit * 20
    switchHeight: Kirigami.Units.gridUnit * 14
    preferredRepresentation: compactRepresentation

    property bool pinned: false
    hideOnWindowDeactivate: !pinned

    // --- Live Clock ---
    property date now: new Date()
    property date currentDay: new Date()

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const d = new Date();
            root.now = d;
            if (d.toDateString() !== root.currentDay.toDateString()) {
                root.currentDay = d;
            }
        }
    }

    readonly property string datePattern: (Plasmoid.configuration.dateFormat && Plasmoid.configuration.dateFormat.length > 0)
        ? Plasmoid.configuration.dateFormat
        : "MMM d"
    readonly property string timePattern: Plasmoid.configuration.use24hFormat !== false
        ? "HH:mm"
        : "h:mm ap"
    readonly property string formattedDate: Qt.formatDateTime(root.now, datePattern)
    readonly property string formattedTime: Qt.formatDateTime(root.now, timePattern)

    // --- Notifications Backend ---
    NotificationManager.Settings {
        id: notifSettings
        live: true
    }

    NotificationManager.Notifications {
        id: notifModel
        showExpired: true
        showDismissed: false
        showNotifications: true
        showJobs: true
        sortMode: NotificationManager.Notifications.SortByDate
        groupMode: NotificationManager.Notifications.GroupDisabled
    }

    PlasmaCalendar.EventPluginsManager {
        id: eventPluginsManager
    }

    readonly property bool dndActive: {
        const until = notifSettings.notificationsInhibitedUntil;
        return Boolean(until) && !isNaN(until.getTime()) && until.getTime() > Date.now();
    }

    readonly property int unreadCount: notifModel.unreadNotificationsCount
    readonly property int totalCount: notifModel.count

    function toggleDnd() {
        if (dndActive) {
            notifSettings.notificationsInhibitedUntil = new Date(NaN);
        } else {
            notifSettings.notificationsInhibitedUntil = new Date(2099, 0, 1, 0, 0, 0);
        }
        notifSettings.save();
    }

    function clearAll() {
        notifModel.clear(NotificationManager.Notifications.ClearExpired);
        for (let i = notifModel.count - 1; i >= 0; --i) {
            notifModel.close(notifModel.index(i, 0));
        }
    }

    function openKcm(kcmName) {
        if (!root.pinned) {
            root.expanded = false;
        }
        KCM.KCMLauncher.openSystemSettings(kcmName);
    }

    onExpandedChanged: {
        if (expanded) {
            notifModel.lastRead = new Date();
        }
    }

    toolTipMainText: Qt.formatDateTime(root.now, "dddd, MMMM d, yyyy · " + timePattern)
    toolTipSubText: {
        const parts = [];
        parts.push(dndActive ? "Do Not Disturb ON" : "Do Not Disturb OFF");
        if (totalCount === 0) {
            parts.push("No notifications");
        } else if (totalCount === 1) {
            parts.push("1 notification");
        } else {
            parts.push(totalCount + " notifications");
        }
        parts.push("Middle-click to toggle Do Not Disturb");
        return parts.join(" · ");
    }

    // =========================================================================
    // Compact Representation (Panel Button: Minimal Bell/Dot + Crisp Date/Time)
    // =========================================================================
    compactRepresentation: Item {
        id: compactRoot

        readonly property string style: Plasmoid.configuration.iconStyle || "bell"
        readonly property int configuredIconSize: Math.max(10, Math.min(24, Plasmoid.configuration.iconSize || 18))
        readonly property int effectiveIconSize: Math.min(configuredIconSize, Math.max(10, height - 4))
        readonly property int fontPt: Math.max(8, Math.min(14, Plasmoid.configuration.clockFontSize || 10))
        readonly property bool isStacked: Plasmoid.configuration.stackedClock === true

        Layout.minimumWidth: buttonRow.implicitWidth + Kirigami.Units.smallSpacing * 3
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.fillHeight: true

        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 2
            anchors.bottomMargin: 2
            radius: Kirigami.Units.cornerRadius
            color: {
                if (root.expanded) {
                    return Qt.alpha(Kirigami.Theme.highlightColor, 0.18);
                }
                if (compactMouse.containsMouse) {
                    return Qt.alpha(Kirigami.Theme.textColor, 0.09);
                }
                return "transparent";
            }
            border.width: root.expanded ? 1 : 0
            border.color: Kirigami.Theme.highlightColor

            Behavior on color {
                ColorAnimation { duration: Kirigami.Units.shortDuration }
            }
        }

        RowLayout {
            id: buttonRow
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing * 2

            // Notification indicator (bell / dot / bell+count)
            RowLayout {
                spacing: 4
                Layout.alignment: Qt.AlignVCenter

                Item {
                    visible: compactRoot.style === "dot"
                    implicitWidth: Math.max(10, compactRoot.effectiveIconSize - 2)
                    implicitHeight: implicitWidth
                    Layout.alignment: Qt.AlignVCenter

                    Rectangle {
                        anchors.centerIn: parent
                        width: root.unreadCount > 0 ? 8 : 7
                        height: width
                        radius: width / 2
                        color: {
                            if (root.unreadCount > 0) {
                                return Kirigami.Theme.highlightColor;
                            }
                            if (root.dndActive) {
                                return "transparent";
                            }
                            return Qt.alpha(Kirigami.Theme.textColor, 0.72);
                        }
                        border.width: root.dndActive && root.unreadCount === 0 ? 1.5 : 0
                        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.55)
                    }
                }

                Item {
                    visible: compactRoot.style !== "dot"
                    implicitWidth: compactRoot.effectiveIconSize
                    implicitHeight: compactRoot.effectiveIconSize
                    Layout.alignment: Qt.AlignVCenter

                    Kirigami.Icon {
                        anchors.fill: parent
                        source: root.dndActive ? "notifications-disabled" : "notifications"
                        isMask: true
                        color: root.unreadCount > 0 && !root.dndActive
                            ? Kirigami.Theme.highlightColor
                            : Kirigami.Theme.textColor
                        opacity: root.dndActive ? 0.58 : 0.92
                    }

                    Rectangle {
                        visible: root.unreadCount > 0 && compactRoot.style === "bell"
                        width: 5
                        height: 5
                        radius: 2.5
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.rightMargin: -1
                        anchors.topMargin: -1
                        color: Kirigami.Theme.highlightColor
                    }
                }

                PlasmaComponents.Label {
                    visible: compactRoot.style === "bellCount" && root.unreadCount > 0
                    text: String(root.unreadCount)
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    font.weight: Font.Medium
                    color: Kirigami.Theme.highlightColor
                    Layout.alignment: Qt.AlignVCenter
                }
            }

            // Single-line clock (e.g. "Dec 22 16:44")
            PlasmaComponents.Label {
                visible: !compactRoot.isStacked
                text: root.formattedDate + "  " + root.formattedTime
                font.pointSize: compactRoot.fontPt
                font.weight: Font.Medium
                color: Kirigami.Theme.textColor
                Layout.alignment: Qt.AlignVCenter
            }

            // Optional two-line stacked clock
            ColumnLayout {
                visible: compactRoot.isStacked
                spacing: 0
                Layout.alignment: Qt.AlignVCenter

                PlasmaComponents.Label {
                    text: root.formattedTime
                    font.pointSize: compactRoot.fontPt
                    font.weight: Font.Medium
                    color: Kirigami.Theme.textColor
                    Layout.alignment: Qt.AlignHCenter
                }

                PlasmaComponents.Label {
                    text: root.formattedDate
                    font.pointSize: Math.max(7, compactRoot.fontPt - 2)
                    opacity: 0.78
                    color: Kirigami.Theme.textColor
                    Layout.alignment: Qt.AlignHCenter
                }
            }
        }

        MouseArea {
            id: compactMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: (mouse) => {
                if (mouse.button === Qt.MiddleButton) {
                    root.toggleDnd();
                } else {
                    root.expanded = !root.expanded;
                }
            }
        }
    }

    // =========================================================================
    // Full Representation: Side-by-Side 65% Notifications | 35% KDE Calendar
    // =========================================================================
    fullRepresentation: PlasmaExtras.Representation {
        id: fullRoot
        collapseMarginsHint: true

        readonly property real splitRatio: Math.max(0.45, Math.min(0.75, (Plasmoid.configuration.splitPercent || 60) / 100.0))
        readonly property int popupW: Math.max(34, Plasmoid.configuration.popupWidthUnits || 43)
        readonly property int popupH: Math.max(18, Plasmoid.configuration.popupHeightUnits || 24)

        Layout.minimumWidth: Kirigami.Units.gridUnit * popupW
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.minimumHeight: Kirigami.Units.gridUnit * popupH
        Layout.preferredHeight: Layout.minimumHeight

        // Reset calendar to today each time popup re-opens (unless pinned)
        Connections {
            target: root
            function onExpandedChanged() {
                if (root.expanded && !root.pinned) {
                    monthView.resetToToday();
                }
            }
        }

        header: PlasmaExtras.PlasmoidHeading {
            contentItem: RowLayout {
                id: headerRow
                spacing: 0

                // --- Left Header (65%): Notifications controls ---
                Item {
                    Layout.preferredWidth: Math.round(headerRow.width * fullRoot.splitRatio)
                    Layout.fillHeight: true
                    implicitHeight: leftHeaderRow.implicitHeight

                    RowLayout {
                        id: leftHeaderRow
                        anchors.fill: parent
                        anchors.rightMargin: Kirigami.Units.smallSpacing * 2
                        spacing: Kirigami.Units.smallSpacing

                        PlasmaExtras.Heading {
                            level: 3
                            text: "Notifications"
                        }

                        PlasmaComponents.Label {
                            visible: root.totalCount > 0
                            text: "(" + root.totalCount + ")"
                            opacity: 0.65
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        PlasmaComponents.Switch {
                            id: dndSwitch
                            text: "Do Not Disturb"
                            onToggled: root.toggleDnd()

                            Binding {
                                target: dndSwitch
                                property: "checked"
                                value: root.dndActive
                            }
                        }

                        PlasmaComponents.ToolButton {
                            icon.name: "edit-clear-history"
                            display: PlasmaComponents.AbstractButton.IconOnly
                            flat: true
                            enabled: root.totalCount > 0
                            PlasmaComponents.ToolTip.text: "Clear all notifications"
                            PlasmaComponents.ToolTip.visible: hovered
                            onClicked: root.clearAll()
                        }

                        PlasmaComponents.ToolButton {
                            icon.name: "configure"
                            display: PlasmaComponents.AbstractButton.IconOnly
                            flat: true
                            PlasmaComponents.ToolTip.text: "Notification Settings"
                            PlasmaComponents.ToolTip.visible: hovered
                            onClicked: root.openKcm("kcm_notifications")
                        }
                    }
                }

                // Subtle header divider aligned with the 65/35 body split
                Rectangle {
                    implicitWidth: 1
                    Layout.fillHeight: true
                    Layout.topMargin: 3
                    Layout.bottomMargin: 3
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.14)
                }

                // --- Right Header (35%): Selected date + Clock settings + Pin ---
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: Kirigami.Units.smallSpacing * 2
                    spacing: Kirigami.Units.smallSpacing

                    PlasmaExtras.Heading {
                        level: 4
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        text: {
                            const d = (monthView.currentDate && !isNaN(monthView.currentDate.getTime()))
                                ? monthView.currentDate
                                : root.now;
                            return Qt.formatDate(d, "ddd, MMM d");
                        }
                    }

                    PlasmaComponents.ToolButton {
                        icon.name: "clock"
                        display: PlasmaComponents.AbstractButton.IconOnly
                        flat: true
                        PlasmaComponents.ToolTip.text: "Date & Time Settings"
                        PlasmaComponents.ToolTip.visible: hovered
                        onClicked: root.openKcm("kcm_clock")
                    }

                    PlasmaComponents.ToolButton {
                        icon.name: "window-pin"
                        display: PlasmaComponents.AbstractButton.IconOnly
                        flat: true
                        checkable: true
                        checked: root.pinned
                        PlasmaComponents.ToolTip.text: "Keep Open"
                        PlasmaComponents.ToolTip.visible: hovered
                        onToggled: root.pinned = checked
                    }
                }
            }
        }

        contentItem: RowLayout {
            id: bodyRow
            spacing: 0

            // =================================================================
            // Left Pane (65%): Native Fedora-KDE Breeze Notifications List
            // =================================================================
            PlasmaComponents.ScrollView {
                Layout.preferredWidth: Math.round(bodyRow.width * fullRoot.splitRatio)
                Layout.fillHeight: true
                clip: true

                ListView {
                    id: notifList
                    model: notifModel
                    spacing: Kirigami.Units.smallSpacing
                    topMargin: Kirigami.Units.smallSpacing * 2
                    bottomMargin: Kirigami.Units.smallSpacing * 2
                    leftMargin: Kirigami.Units.smallSpacing * 2
                    rightMargin: Kirigami.Units.smallSpacing * 2

                    PlasmaExtras.PlaceholderMessage {
                        anchors.centerIn: parent
                        width: parent.width - Kirigami.Units.largeSpacing * 2
                        visible: notifList.count === 0
                        iconName: root.dndActive ? "notifications-disabled" : "notifications"
                        text: root.dndActive ? "Do Not Disturb is active" : "No unread notifications"
                        explanation: root.dndActive
                            ? "Popups are silenced until you turn Do Not Disturb off."
                            : "New notifications will appear here."
                    }

                    delegate: Rectangle {
                        id: notifCard
                        width: notifList.width - notifList.leftMargin - notifList.rightMargin
                        implicitHeight: cardContent.implicitHeight + Kirigami.Units.smallSpacing * 3
                        radius: Kirigami.Units.cornerRadius
                        color: cardMouse.containsMouse
                            ? Qt.alpha(Kirigami.Theme.textColor, 0.08)
                            : Qt.alpha(Kirigami.Theme.textColor, 0.04)
                        border.width: 1
                        border.color: cardMouse.containsMouse
                            ? Qt.alpha(Kirigami.Theme.highlightColor, 0.45)
                            : Qt.alpha(Kirigami.Theme.textColor, 0.14)

                        MouseArea {
                            id: cardMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: (model.hasDefaultAction ?? false) ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: {
                                if (model.hasDefaultAction) {
                                    notifModel.invokeDefaultAction(
                                        notifModel.index(index, 0),
                                        NotificationManager.Notifications.Close
                                    );
                                    if (!root.pinned) {
                                        root.expanded = false;
                                    }
                                }
                            }
                        }

                        RowLayout {
                            id: cardContent
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Kirigami.Units.smallSpacing * 2
                            anchors.rightMargin: Kirigami.Units.smallSpacing
                            spacing: Kirigami.Units.smallSpacing * 2

                            Kirigami.Icon {
                                source: (model.applicationIconName || model.iconName || "dialog-information")
                                implicitWidth: Kirigami.Units.iconSizes.medium
                                implicitHeight: Kirigami.Units.iconSizes.medium
                                Layout.alignment: Qt.AlignTop
                                Layout.topMargin: 2
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Kirigami.Units.smallSpacing

                                    PlasmaComponents.Label {
                                        text: model.applicationName || "System"
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                        opacity: 0.7
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    PlasmaComponents.Label {
                                        text: model.created ? Qt.formatTime(model.created, root.timePattern) : ""
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                        opacity: 0.6
                                    }
                                }

                                PlasmaComponents.Label {
                                    visible: text.length > 0
                                    text: model.summary || ""
                                    font.weight: Font.Medium
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                PlasmaComponents.Label {
                                    visible: text.length > 0
                                    text: (model.body || "").replace(/<[^>]*>/g, "")
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    opacity: 0.8
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }

                            PlasmaComponents.ToolButton {
                                icon.name: "window-close-symbolic"
                                display: PlasmaComponents.AbstractButton.IconOnly
                                flat: true
                                Layout.alignment: Qt.AlignTop
                                PlasmaComponents.ToolTip.text: "Dismiss"
                                PlasmaComponents.ToolTip.visible: hovered
                                onClicked: notifModel.close(notifModel.index(index, 0))
                            }
                        }
                    }
                }
            }

            // Crisp KDE Breeze vertical divider
            Kirigami.Separator {
                Layout.fillHeight: true
            }

            // =================================================================
            // Right Pane (35%): Native Fedora-KDE Breeze MonthView Calendar
            // =================================================================
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                PlasmaCalendar.MonthView {
                    id: monthView
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.smallSpacing
                    today: root.currentDay
                    firstDayOfWeek: {
                        const configured = Plasmoid.configuration.firstDayOfWeek;
                        if (configured === undefined || configured < 0) {
                            return Qt.locale().firstDayOfWeek;
                        }
                        return configured;
                    }
                    showWeekNumbers: Plasmoid.configuration.showWeekNumbers === true
                    showDigitalClockHeader: false
                    eventPluginsManager: eventPluginsManager
                    borderOpacity: 0.25
                }
            }
        }
    }
}
