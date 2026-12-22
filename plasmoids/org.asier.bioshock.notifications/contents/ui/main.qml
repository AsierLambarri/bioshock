import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kcmutils as KCM
import org.kde.notificationmanager as NotificationManager

PlasmoidItem {
    id: root

    switchWidth: Kirigami.Units.gridUnit * 12
    switchHeight: Kirigami.Units.gridUnit * 12
    preferredRepresentation: compactRepresentation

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

    onExpandedChanged: {
        if (expanded) {
            notifModel.lastRead = new Date();
        }
    }

    toolTipMainText: dndActive ? "Notifications (Do Not Disturb)" : "Notifications"
    toolTipSubText: {
        const parts = [];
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
    // Compact Representation (Crisp small icon/dot beside the top-center clock)
    // =========================================================================
    compactRepresentation: Item {
        id: compactRoot

        readonly property string style: Plasmoid.configuration.iconStyle || "bell"
        readonly property int configuredSize: Math.max(10, Math.min(24, Plasmoid.configuration.iconSize || 16))
        readonly property int effectiveIconSize: Math.min(configuredSize, Math.max(10, height - 2))

        Layout.minimumWidth: contentRow.implicitWidth + Kirigami.Units.smallSpacing * 2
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
            id: contentRow
            anchors.centerIn: parent
            spacing: 4

            // Style A: Subtle status dot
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

            // Style B & C: Minimal monochrome Breeze bell (+ tiny unread dot)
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
    // Full Representation (Native KDE Breeze Notifications Popup)
    // =========================================================================
    fullRepresentation: PlasmaExtras.Representation {
        id: fullRoot
        collapseMarginsHint: true

        readonly property int popupW: Math.max(18, Plasmoid.configuration.popupWidthUnits || 22)
        readonly property int popupH: Math.max(16, Plasmoid.configuration.popupHeightUnits || 24)

        Layout.minimumWidth: Kirigami.Units.gridUnit * popupW
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.minimumHeight: Kirigami.Units.gridUnit * popupH
        Layout.preferredHeight: Layout.minimumHeight

        header: PlasmaExtras.PlasmoidHeading {
            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing

                PlasmaExtras.Heading {
                    level: 3
                    text: "Notifications"
                    Layout.fillWidth: true
                }

                PlasmaComponents.Switch {
                    id: dndSwitch
                    visible: Plasmoid.configuration.showDndSwitch !== false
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
                    onClicked: {
                        root.expanded = false;
                        KCM.KCMLauncher.openSystemSettings("kcm_notifications");
                    }
                }
            }
        }

        contentItem: PlasmaComponents.ScrollView {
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
                    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.14)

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
                                root.expanded = false;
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
                                    text: model.created ? Qt.formatTime(model.created, "HH:mm") : ""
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
    }
}
