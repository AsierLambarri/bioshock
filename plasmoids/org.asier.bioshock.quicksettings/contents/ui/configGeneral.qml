import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: configPage

    property string cfg_layoutStyle
    property alias cfg_barIconSize: iconSizeSpin.value
    property alias cfg_iconSpacing: iconSpacingSpin.value
    property alias cfg_showBatteryPercentage: batteryPctCheck.checked
    property alias cfg_showBatteryPowerDraw: batteryPowerCheck.checked
    property alias cfg_popupWidthUnits: popupWidthSpin.value

    property alias cfg_showWifi: wifiCheck.checked
    property alias cfg_showEthernetSwitch: ethCheck.checked
    property alias cfg_showGpVpn: gpVpnCheck.checked
    property alias cfg_showBluetooth: btCheck.checked
    property alias cfg_showPowerProfile: powerCheck.checked
    property alias cfg_showAirplaneMode: airplaneCheck.checked
    property alias cfg_showDarkMode: darkModeCheck.checked
    property alias cfg_showDoNotDisturb: dndCheck.checked
    property alias cfg_showClamshellMode: clamshellCheck.checked
    property alias cfg_showStayAwake: stayAwakeCheck.checked
    property alias cfg_showKeyboardBacklight: kbdCheck.checked

    Kirigami.FormLayout {
        QQC2.ComboBox {
            Kirigami.FormData.label: "Popup toggle layout:"
            model: [
                { text: "KDE Breeze Grid (3+2 columns)", value: "grid" },
                { text: "Compact List (Modern Xfce / KDE Switches)", value: "list" }
            ]
            textRole: "text"
            valueRole: "value"
            currentIndex: Math.max(0, indexOfValue(configPage.cfg_layoutStyle))
            onActivated: configPage.cfg_layoutStyle = currentValue
        }

        QQC2.SpinBox {
            id: popupWidthSpin
            Kirigami.FormData.label: "Popup width (grid units):"
            from: 16
            to: 28
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Top Bar Appearance"
        }

        QQC2.SpinBox {
            id: iconSizeSpin
            Kirigami.FormData.label: "Icon size (px):"
            from: 12
            to: 24
        }

        QQC2.SpinBox {
            id: iconSpacingSpin
            Kirigami.FormData.label: "Icon spacing (px):"
            from: 2
            to: 14
        }

        QQC2.CheckBox {
            id: batteryPctCheck
            text: "Show battery percentage next to battery icon"
        }

        QQC2.CheckBox {
            id: batteryPowerCheck
            text: "Show live power draw (W) beside battery & time remaining"
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Visible Controls"
        }

        QQC2.CheckBox {
            id: wifiCheck
            text: "Wi-Fi"
        }

        QQC2.CheckBox {
            id: gpVpnCheck
            text: "GlobalProtect VPN (turns bar Wi-Fi icon blue when active)"
        }

        QQC2.CheckBox {
            id: ethCheck
            text: "Ethernet hardware switch (when powershock-ethernet is installed)"
        }

        QQC2.CheckBox {
            id: btCheck
            text: "Bluetooth"
        }

        QQC2.CheckBox {
            id: powerCheck
            text: "Power Mode (Power Saver / Balanced / Performance)"
        }

        QQC2.CheckBox {
            id: airplaneCheck
            text: "Airplane Mode"
        }

        QQC2.CheckBox {
            id: darkModeCheck
            text: "Dark Mode"
        }

        QQC2.CheckBox {
            id: dndCheck
            text: "Do Not Disturb"
        }

        QQC2.CheckBox {
            id: clamshellCheck
            text: "Clamshell Mode (lid closes display only; keeps tasks running)"
        }

        QQC2.CheckBox {
            id: stayAwakeCheck
            text: "Stay Awake (block sleep, dimming, monitor off, and auto-lock)"
        }

        QQC2.CheckBox {
            id: kbdCheck
            text: "Keyboard Backlight slider (when supported by hardware)"
        }
    }
}
