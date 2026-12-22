import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: configPage

    property alias cfg_barIconSize: iconSizeSpin.value
    property double cfg_popupWidthUnits
    property double cfg_popupHeightUnits
    property alias cfg_maxLines: maxLinesSpin.value
    property alias cfg_showSearch: searchCheck.checked
    property alias cfg_showActionButtons: actionsCheck.checked

    Kirigami.FormLayout {
        QQC2.SpinBox {
            id: widthSpin
            Kirigami.FormData.label: "Popup width (grid units):"
            from: 120
            to: 320
            stepSize: 5
            textFromValue: function(val, locale) { return (val / 10).toFixed(1); }
            valueFromText: function(txt, locale) { return Math.round(parseFloat(txt) * 10); }
            onValueModified: configPage.cfg_popupWidthUnits = value / 10.0

            Binding {
                target: widthSpin
                property: "value"
                value: Math.round(configPage.cfg_popupWidthUnits * 10)
            }
        }

        QQC2.SpinBox {
            id: heightSpin
            Kirigami.FormData.label: "Popup height (grid units):"
            from: 100
            to: 320
            stepSize: 2
            textFromValue: function(val, locale) { return (val / 10).toFixed(1); }
            valueFromText: function(txt, locale) { return Math.round(parseFloat(txt) * 10); }
            onValueModified: configPage.cfg_popupHeightUnits = value / 10.0

            Binding {
                target: heightSpin
                property: "value"
                value: Math.round(configPage.cfg_popupHeightUnits * 10)
            }
        }

        QQC2.SpinBox {
            id: maxLinesSpin
            Kirigami.FormData.label: "Max text lines per item:"
            from: 1
            to: 3
        }

        QQC2.CheckBox {
            id: searchCheck
            text: "Show compact search bar"
        }

        QQC2.CheckBox {
            id: actionsCheck
            text: "Show item action buttons on hover"
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Panel Button"
        }

        QQC2.SpinBox {
            id: iconSizeSpin
            Kirigami.FormData.label: "Icon size (px):"
            from: 12
            to: 24
        }
    }
}
