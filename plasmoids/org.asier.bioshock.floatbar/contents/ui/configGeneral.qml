import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: configPage

    property alias cfg_enabled: enabledCheck.checked
    property alias cfg_topGap: topGapSpin.value
    property alias cfg_bottomGap: bottomGapSpin.value
    property alias cfg_sideGap: sideGapSpin.value
    property alias cfg_bgOpacityPercent: opacitySpin.value
    property alias cfg_useTranslucentSvg: translucentCheck.checked

    Kirigami.FormLayout {
        QQC2.CheckBox {
            id: enabledCheck
            text: "Keep panel permanently floating with wallpaper margins"
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Wallpaper Gaps (px)"
        }

        QQC2.SpinBox {
            id: bottomGapSpin
            enabled: enabledCheck.checked
            Kirigami.FormData.label: "Bottom gap:"
            from: 0
            to: 24
        }

        QQC2.SpinBox {
            id: topGapSpin
            enabled: enabledCheck.checked
            Kirigami.FormData.label: "Top gap (below maximized windows):"
            from: 0
            to: 20
        }

        QQC2.SpinBox {
            id: sideGapSpin
            enabled: enabledCheck.checked
            Kirigami.FormData.label: "Left / right gap:"
            from: 0
            to: 48
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Surface"
        }

        QQC2.SpinBox {
            id: opacitySpin
            enabled: enabledCheck.checked
            Kirigami.FormData.label: "Background opacity (%):"
            from: 50
            to: 100
            stepSize: 1
        }

        QQC2.CheckBox {
            id: translucentCheck
            enabled: enabledCheck.checked
            text: "Use translucent Breeze panel SVG instead of solid Breeze SVG"
        }
    }
}
