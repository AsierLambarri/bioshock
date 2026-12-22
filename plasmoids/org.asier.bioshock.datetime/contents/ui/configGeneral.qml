import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: configPage

    property alias cfg_splitPercent: splitSpin.value
    property alias cfg_popupWidthUnits: widthSpin.value
    property alias cfg_popupHeightUnits: heightSpin.value

    property string cfg_iconStyle
    property alias cfg_iconSize: iconSizeSpin.value
    property alias cfg_dateFormat: dateFormatField.text
    property alias cfg_use24hFormat: use24hCheck.checked
    property alias cfg_stackedClock: stackedCheck.checked
    property alias cfg_clockFontSize: fontSizeSpin.value

    property int cfg_firstDayOfWeek
    property alias cfg_showWeekNumbers: weekNumbersCheck.checked

    Kirigami.FormLayout {
        QQC2.SpinBox {
            id: splitSpin
            Kirigami.FormData.label: "Notifications pane share (%):"
            from: 45
            to: 75
            stepSize: 1
        }

        QQC2.SpinBox {
            id: widthSpin
            Kirigami.FormData.label: "Popup width (grid units):"
            from: 36
            to: 58
        }

        QQC2.SpinBox {
            id: heightSpin
            Kirigami.FormData.label: "Popup height (grid units):"
            from: 18
            to: 32
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Panel Button"
        }

        QQC2.ComboBox {
            Kirigami.FormData.label: "Notification icon style:"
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
            Kirigami.FormData.label: "Notification icon size (px):"
            from: 10
            to: 24
        }

        QQC2.TextField {
            id: dateFormatField
            Kirigami.FormData.label: "Date format (Qt tokens):"
            placeholderText: "MMM d"
        }

        QQC2.SpinBox {
            id: fontSizeSpin
            Kirigami.FormData.label: "Clock font size (pt):"
            from: 8
            to: 14
        }

        QQC2.CheckBox {
            id: use24hCheck
            text: "Use 24-hour clock"
        }

        QQC2.CheckBox {
            id: stackedCheck
            text: "Stack time above date (2 lines)"
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Calendar"
        }

        QQC2.ComboBox {
            Kirigami.FormData.label: "First day of week:"
            model: [
                { text: "Monday", value: 1 },
                { text: "Sunday", value: 7 },
                { text: "Locale default", value: -1 }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, indexOfValue(configPage.cfg_firstDayOfWeek))
            onActivated: configPage.cfg_firstDayOfWeek = currentValue
        }

        QQC2.CheckBox {
            id: weekNumbersCheck
            text: "Show week numbers in calendar"
        }
    }
}
