import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

// Authentic KDE Breeze toggle button tile:
// crisp 4px Breeze corners, 1px Breeze hairline border, subtle accent wash + accent border when ON.
Rectangle {
    id: tile

    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property string tooltipText: ""
    property bool compact: false
    property bool iconOnly: false
    property bool narrow: false
    property bool active: false
    property bool available: true
    property bool hasArrow: false
    property string arrowTooltip: ""
    property color activeColor: Kirigami.Theme.highlightColor

    signal toggled()
    signal arrowClicked()

    readonly property color iconColor: active
        ? activeColor
        : Kirigami.Theme.textColor

    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.preferredWidth: 1
    implicitHeight: Math.round(Kirigami.Units.gridUnit * 2.45)
    radius: Kirigami.Units.cornerRadius

    color: {
        if (!available) {
            return Qt.alpha(Kirigami.Theme.textColor, 0.02);
        }
        if (active) {
            if (mainArea.pressed) {
                return Qt.alpha(activeColor, 0.28);
            }
            if (mainArea.containsMouse) {
                return Qt.alpha(activeColor, 0.22);
            }
            return Qt.alpha(activeColor, 0.16);
        }
        if (mainArea.pressed) {
            return Qt.alpha(Kirigami.Theme.textColor, 0.12);
        }
        if (mainArea.containsMouse) {
            return Qt.alpha(Kirigami.Theme.textColor, 0.07);
        }
        return Qt.alpha(Kirigami.Theme.textColor, 0.03);
    }

    border.width: 1
    border.color: {
        if (!available) {
            return Qt.alpha(Kirigami.Theme.textColor, 0.08);
        }
        if (active) {
            return activeColor;
        }
        if (mainArea.containsMouse || arrowArea.containsMouse) {
            return Qt.alpha(Kirigami.Theme.highlightColor, 0.55);
        }
        return Qt.alpha(Kirigami.Theme.textColor, 0.16);
    }

    Behavior on color {
        ColorAnimation { duration: Kirigami.Units.shortDuration }
    }
    Behavior on border.color {
        ColorAnimation { duration: Kirigami.Units.shortDuration }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // Standard 2-column horizontal Breeze tile (icon + title + subtitle)
            RowLayout {
                visible: !tile.compact && !tile.iconOnly
                anchors.fill: parent
                anchors.leftMargin: tile.narrow
                    ? Math.round(Kirigami.Units.smallSpacing * 1.25)
                    : Kirigami.Units.smallSpacing * 2
                anchors.rightMargin: tile.hasArrow
                    ? (tile.narrow ? Math.round(Kirigami.Units.smallSpacing * 0.75) : Kirigami.Units.smallSpacing)
                    : Kirigami.Units.smallSpacing * 2
                spacing: tile.narrow
                    ? Math.round(Kirigami.Units.smallSpacing * 1.25)
                    : Kirigami.Units.smallSpacing * 2
                opacity: tile.available ? 1.0 : 0.45

                Kirigami.Icon {
                    source: tile.iconName
                    isMask: true
                    color: tile.iconColor
                    implicitWidth: Kirigami.Units.iconSizes.small
                    implicitHeight: Kirigami.Units.iconSizes.small
                    Layout.alignment: Qt.AlignVCenter
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: tile.title
                        color: Kirigami.Theme.textColor
                        font.weight: tile.active ? Font.DemiBold : Font.Normal
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }

                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: tile.subtitle
                        color: Kirigami.Theme.textColor
                        opacity: 0.68
                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                }
            }

            // Icon-only compact switch tile (e.g. hardware Ethernet switch)
            Kirigami.Icon {
                visible: tile.iconOnly
                anchors.centerIn: parent
                source: tile.iconName
                isMask: true
                color: tile.iconColor
                opacity: tile.available ? 1.0 : 0.45
                implicitWidth: 20
                implicitHeight: 20
            }

            // Compact 3-column top-row Breeze tile (centered icon + crisp label)
            ColumnLayout {
                visible: tile.compact && !tile.iconOnly
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Kirigami.Units.smallSpacing
                anchors.rightMargin: Kirigami.Units.smallSpacing
                spacing: 2
                opacity: tile.available ? 1.0 : 0.45

                Kirigami.Icon {
                    source: tile.iconName
                    isMask: true
                    color: tile.iconColor
                    implicitWidth: 18
                    implicitHeight: 18
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
                }

                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: tile.title
                    color: Kirigami.Theme.textColor
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    font.weight: tile.active ? Font.DemiBold : Font.Normal
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }

            MouseArea {
                id: mainArea
                anchors.fill: parent
                hoverEnabled: true
                enabled: tile.available
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: tile.toggled()
            }

            PlasmaComponents.ToolTip.text: tile.tooltipText
            PlasmaComponents.ToolTip.visible: mainArea.containsMouse && tile.tooltipText.length > 0
            PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
        }

        Rectangle {
            visible: tile.hasArrow
            Layout.fillHeight: true
            Layout.topMargin: 5
            Layout.bottomMargin: 5
            implicitWidth: 1
            color: tile.active
                ? Qt.alpha(tile.activeColor, 0.35)
                : Qt.alpha(Kirigami.Theme.textColor, 0.12)
        }

        Item {
            visible: tile.hasArrow
            Layout.fillHeight: true
            implicitWidth: Math.round(Kirigami.Units.gridUnit * (tile.narrow ? 1.15 : 1.4))

            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: Math.max(2, tile.radius - 1)
                color: arrowArea.pressed
                    ? Qt.alpha(Kirigami.Theme.textColor, 0.14)
                    : (arrowArea.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.08) : "transparent")
            }

            Kirigami.Icon {
                anchors.centerIn: parent
                source: "go-next-symbolic"
                isMask: true
                color: Kirigami.Theme.textColor
                opacity: 0.75
                implicitWidth: Kirigami.Units.iconSizes.small
                implicitHeight: Kirigami.Units.iconSizes.small
            }

            MouseArea {
                id: arrowArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tile.arrowClicked()
            }

            PlasmaComponents.ToolTip.text: tile.arrowTooltip
            PlasmaComponents.ToolTip.visible: arrowArea.containsMouse && tile.arrowTooltip.length > 0
            PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
        }
    }
}
