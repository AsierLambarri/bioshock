import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as Plasma5Support

KCM.SimpleKCM {
    id: configPage

    property alias cfg_icon: iconField.text
    property alias cfg_menuWidthUnits: menuWidthSpin.value
    property alias cfg_submenuWidthUnits: submenuWidthSpin.value
    property alias cfg_showAllApps: showAllAppsCheck.checked
    property alias cfg_showPlaces: showPlacesCheck.checked
    property alias cfg_showSwitchUser: showSwitchUserCheck.checked
    property alias cfg_activeLearning: activeLearningCheck.checked
    property alias cfg_frequentCount: frequentCountSpin.value

    Plasma5Support.DataSource {
        id: resetRunner
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName) {
            disconnectSource(sourceName);
            resetNotice.visible = true;
        }
    }

    Kirigami.FormLayout {
        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Appearance"
        }

        QQC2.TextField {
            id: iconField
            Kirigami.FormData.label: "Panel button icon:"
            placeholderText: "start-here"
        }

        QQC2.SpinBox {
            id: menuWidthSpin
            Kirigami.FormData.label: "Main menu width (grid units):"
            from: 12
            to: 18
        }

        QQC2.SpinBox {
            id: submenuWidthSpin
            Kirigami.FormData.label: "Flyout submenu width (grid units):"
            from: 12
            to: 20
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Sections"
        }

        QQC2.CheckBox {
            id: showPlacesCheck
            text: "Show Places cascading submenu"
        }

        QQC2.CheckBox {
            id: showAllAppsCheck
            text: "Include 'All Applications' category"
        }

        QQC2.CheckBox {
            id: showSwitchUserCheck
            text: "Show Switch User button in footer"
        }

        Item {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: "Active Learning (Frecency)"
        }

        QQC2.CheckBox {
            id: activeLearningCheck
            text: "Suggest frequently used apps in Favorites & boost search results"
        }

        QQC2.SpinBox {
            id: frequentCountSpin
            enabled: activeLearningCheck.checked
            Kirigami.FormData.label: "Frequent suggestions in Favorites:"
            from: 0
            to: 8
        }

        RowLayout {
            Kirigami.FormData.label: "Learned usage data:"
            spacing: Kirigami.Units.smallSpacing

            QQC2.Button {
                text: "Reset Learned History"
                icon.name: "edit-clear-history"
                onClicked: {
                    const cmd = "python3 \"$HOME/.local/share/plasma/plasmoids/org.asier.bioshock.menu/contents/scripts/frecency.py\" reset";
                    resetRunner.disconnectSource(cmd);
                    resetRunner.connectSource(cmd);
                }
            }

            QQC2.Label {
                id: resetNotice
                visible: false
                text: "Cleared"
                opacity: 0.7
            }
        }
    }
}
