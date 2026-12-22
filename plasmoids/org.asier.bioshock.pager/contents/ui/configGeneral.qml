import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: configPage

    property alias cfg_maxVisibleDesktops: maxVisibleSpin.value
    property alias cfg_showWindows: showWindowsCheck.checked
    property alias cfg_showDesktopNumbers: showNumbersCheck.checked
    property alias cfg_showAddButton: showAddCheck.checked
    property alias cfg_activeDarkenPercent: darkenSpin.value
    property alias cfg_boxSpacing: spacingSpin.value
    property alias cfg_boxHeightPercent: heightPctSpin.value
    property alias cfg_scrollSwitchesDesktop: scrollSwitchCheck.checked
    property alias cfg_wrapScroll: wrapScrollCheck.checked

    Kirigami.FormLayout {
        QQC2.SpinBox {
            id: maxVisibleSpin
            Kirigami.FormData.label: "Max visible desktops:"
            from: 2
            to: 8
        }

        QQC2.SpinBox {
            id: darkenSpin
            Kirigami.FormData.label: "Active darken strength (%):"
            from: 15
            to: 80
            stepSize: 5
        }

        QQC2.SpinBox {
            id: spacingSpin
            Kirigami.FormData.label: "Desktop spacing (px):"
            from: 0
            to: 8
        }

        QQC2.SpinBox {
            id: heightPctSpin
            Kirigami.FormData.label: "Box height (% of panel):"
            from: 55
            to: 100
            stepSize: 2
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Display"
        }

        QQC2.CheckBox {
            id: showWindowsCheck
            text: "Show miniature window previews inside desktops"
        }

        QQC2.CheckBox {
            id: showNumbersCheck
            text: "Show desktop numbers"
        }

        QQC2.CheckBox {
            id: showAddCheck
            text: "Show '+' button to add a new virtual desktop"
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Navigation"
        }

        QQC2.CheckBox {
            id: scrollSwitchCheck
            text: "Switch virtual desktops with mouse wheel"
        }

        QQC2.CheckBox {
            id: wrapScrollCheck
            enabled: scrollSwitchCheck.checked
            text: "Wrap around when scrolling past first or last desktop"
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "KWin Desktops"
        }

        QQC2.Button {
            text: "Configure Virtual Desktops..."
            icon.name: "configure"
            onClicked: KCM.KCMLauncher.openSystemSettings("kcm_kwin_virtualdesktops")
        }
    }
}
