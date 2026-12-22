import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: configPage

    property string cfg_iconStyle
    property alias cfg_iconSize: iconSizeSpin.value
    property alias cfg_popupWidthUnits: widthSpin.value
    property alias cfg_popupHeightUnits: heightSpin.value
    property alias cfg_showDndSwitch: dndSwitchCheck.checked

    Kirigami.FormLayout {
        QQC2.ComboBox {
            id: styleCombo
            Kirigami.FormData.label: "Top bar icon style:"
            model: [
                { text: "Minimal monochrome bell", value: "bell" },
                { text: "Subtle status dot", value: "dot" },
                { text: "Minimal bell + unread count", value: "bellCount" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, indexOfValue(configPage.cfg_iconStyle))
            onActivated: configPage.cfg_iconStyle = currentValue
        }

        QQC2.SpinBox {
            id: iconSizeSpin
            Kirigami.FormData.label: "Icon size (px):"
            from: 10
            to: 24
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Popup"
        }

        QQC2.SpinBox {
            id: widthSpin
            Kirigami.FormData.label: "Popup width (grid units):"
            from: 18
            to: 30
        }

        QQC2.SpinBox {
            id: heightSpin
            Kirigami.FormData.label: "Popup height (grid units):"
            from: 16
            to: 36
        }

        QQC2.CheckBox {
            id: dndSwitchCheck
            text: "Show Do Not Disturb switch in popup header"
        }
    }
}
