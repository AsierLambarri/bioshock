import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

// Compact Modern Xfce / KDE Breeze list row with native KDE Switch (or cycle button).
Rectangle {
    id: rowItem

    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property bool active: false
    property bool available: true
    property bool hasArrow: false
    property string arrowTooltip: ""
    property bool isCycleAction: false
    property string cycleLabel: ""
    property color activeColor: Kirigami.Theme.highlightColor

    signal toggled()
    signal arrowClicked()

    Layout.fillWidth: true
    implicitHeight: Math.round(Kirigami.Units.gridUnit * 2.05)
    radius: Kirigami.Units.cornerRadius
    color: rowHover.containsMouse
        ? Qt.alpha(Kirigami.Theme.textColor, 0.06)
        : "transparent"

    MouseArea {
        id: rowHover
        anchors.fill: parent
        hoverEnabled: true
        enabled: rowItem.available
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: rowItem.toggled()
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
        anchors.rightMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing * 2
        opacity: rowItem.available ? 1.0 : 0.45

        Kirigami.Icon {
            source: rowItem.iconName
            isMask: true
            color: rowItem.active
                ? rowItem.activeColor
                : Kirigami.Theme.textColor
            implicitWidth: Kirigami.Units.iconSizes.small
            implicitHeight: Kirigami.Units.iconSizes.small
            Layout.alignment: Qt.AlignVCenter
        }

        PlasmaComponents.Label {
            text: rowItem.title
            color: Kirigami.Theme.textColor
            elide: Text.ElideRight
            Layout.alignment: Qt.AlignVCenter
        }

        PlasmaComponents.Label {
            visible: !rowItem.isCycleAction && rowItem.subtitle.length > 0
            text: rowItem.subtitle
            color: Kirigami.Theme.textColor
            opacity: 0.62
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
        }

        Item {
            visible: rowItem.isCycleAction || rowItem.subtitle.length === 0
            Layout.fillWidth: true
        }

        PlasmaComponents.ToolButton {
            visible: rowItem.hasArrow
            icon.name: "configure"
            display: PlasmaComponents.AbstractButton.IconOnly
            flat: true
            PlasmaComponents.ToolTip.text: rowItem.arrowTooltip
            PlasmaComponents.ToolTip.visible: hovered && rowItem.arrowTooltip.length > 0
            onClicked: rowItem.arrowClicked()
        }

        PlasmaComponents.Button {
            visible: rowItem.isCycleAction
            text: rowItem.cycleLabel
            flat: false
            onClicked: rowItem.toggled()
        }

        PlasmaComponents.Switch {
            id: rowSwitch
            visible: !rowItem.isCycleAction
            enabled: rowItem.available
            onToggled: rowItem.toggled()

            Binding {
                target: rowSwitch
                property: "checked"
                value: rowItem.active
            }
        }
    }
}
