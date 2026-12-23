import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: configPage

    property alias cfg_showOnlyCurrentDesktop: currentDesktopCheck.checked
    property alias cfg_taskWidth: taskWidthSpin.value
    property alias cfg_ungroupedMaxWindows: ungroupedMaxSpin.value
    property alias cfg_maxExpandedSlots: maxExpandedSpin.value
    property alias cfg_keepLastExpanded: keepLastCheck.checked
    property alias cfg_stripAppName: stripNameCheck.checked
    property string cfg_collapsedIndicator
    property alias cfg_showQuickView: quickViewCheck.checked
    property string cfg_middleClickAction
    property alias cfg_ctrlClickCloses: ctrlClickCloseCheck.checked

    Kirigami.FormLayout {
        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Accordion Layout"
        }

        QQC2.SpinBox {
            id: taskWidthSpin
            Kirigami.FormData.label: "Tab width (px, default 216):"
            from: 110
            to: 280
            stepSize: 4
        }

        QQC2.SpinBox {
            id: ungroupedMaxSpin
            Kirigami.FormData.label: "Keep separate tabs per app up to (when bar fits):"
            from: 1
            to: 4
        }

        QQC2.SpinBox {
            id: maxExpandedSpin
            Kirigami.FormData.label: "Max unfolded windows for active app:"
            from: 2
            to: 6
        }

        QQC2.ComboBox {
            Kirigami.FormData.label: "Folded multi-window style:"
            model: [
                { text: "Clean stacked layers only (1-2-3 max)", value: "layers" },
                { text: "Stacked layers + bottom micro-segments", value: "segments" },
                { text: "Stacked layers + count badge", value: "badge" },
                { text: "Stacked layers + segments and badge", value: "both" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, indexOfValue(configPage.cfg_collapsedIndicator))
            onActivated: configPage.cfg_collapsedIndicator = currentValue
        }

        QQC2.CheckBox {
            id: keepLastCheck
            text: "Keep last focused app unfolded when clicking panel widgets"
        }

        QQC2.CheckBox {
            id: stripNameCheck
            text: "Clean redundant app suffix from titles (e.g. \" - Mozilla Firefox\")"
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Behavior"
        }

        QQC2.CheckBox {
            id: currentDesktopCheck
            text: "Show only windows from the current virtual desktop"
        }

        QQC2.CheckBox {
            id: quickViewCheck
            text: "Show live window preview on hover"
        }

        QQC2.CheckBox {
            id: ctrlClickCloseCheck
            text: "Ctrl+Click closes window tab (or entire folded Accordion)"
        }

        QQC2.ComboBox {
            Kirigami.FormData.label: "Middle-click action:"
            model: [
                { text: "Open new window", value: "newInstance" },
                { text: "Close window", value: "close" },
                { text: "Do nothing", value: "none" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, indexOfValue(configPage.cfg_middleClickAction))
            onActivated: configPage.cfg_middleClickAction = currentValue
        }
    }
}
