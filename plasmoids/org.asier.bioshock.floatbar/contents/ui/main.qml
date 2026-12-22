import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.ksvg as KSvg
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents

// Zero-width panel helper that turns an Always-Visible docked Plasma 6 panel
// into a permanently floating Breeze bar with visible wallpaper gaps on all
// edges, while KWin's native Wayland exclusive zone clips maximized windows
// cleanly right above the top gap.
PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation

    property var panelRoot: null
    property var backdropItem: null
    property int retryCount: 0

    readonly property bool active: Plasmoid.configuration.enabled !== false
    readonly property int topGap: Math.max(0, Plasmoid.configuration.topGap !== undefined ? Plasmoid.configuration.topGap : 4)
    readonly property int bottomGap: Math.max(0, Plasmoid.configuration.bottomGap !== undefined ? Plasmoid.configuration.bottomGap : 8)
    readonly property int sideGap: Math.max(0, Plasmoid.configuration.sideGap !== undefined ? Plasmoid.configuration.sideGap : 8)
    readonly property real bgOpacity: Math.max(0.5, Math.min(1.0, (Plasmoid.configuration.bgOpacityPercent || 97) / 100.0))
    readonly property string svgPath: Plasmoid.configuration.useTranslucentSvg
        ? "widgets/panel-background"
        : "solid/widgets/panel-background"

    readonly property bool inEditMode: Boolean(Plasmoid.containment && Plasmoid.containment.corona && Plasmoid.containment.corona.editMode)

    Component {
        id: backdropComponent

        KSvg.FrameSvgItem {
            property Item targetItem: null
            z: -100
            anchors.fill: targetItem
            enabledBorders: KSvg.FrameSvg.AllBorders
            imagePath: root.svgPath
            opacity: root.bgOpacity
            visible: root.active && targetItem !== null
        }
    }

    function locatePanelRoot() {
        let cur = root.parent;
        while (cur) {
            if (cur.hasOwnProperty("containment") && cur.hasOwnProperty("floatingnessTarget") && cur.containment) {
                return cur;
            }
            cur = cur.parent;
        }
        return null;
    }

    function applyFloatStyle() {
        if (!panelRoot) {
            panelRoot = locatePanelRoot();
        }
        if (!panelRoot || !panelRoot.containment) {
            return false;
        }

        const cont = panelRoot.containment;
        const contParent = cont.parent;
        if (!contParent) {
            return false;
        }

        if (active) {
            cont.plasmoid.backgroundHints = PlasmaCore.Types.NoBackground;
            cont.anchors.leftMargin = sideGap;
            cont.anchors.rightMargin = sideGap;
            cont.anchors.topMargin = topGap;
            cont.anchors.bottomMargin = bottomGap;

            if (!backdropItem) {
                backdropItem = backdropComponent.createObject(contParent, {
                    targetItem: cont
                });
            }
            if (backdropItem) {
                backdropItem.parent = contParent;
                backdropItem.targetItem = cont;
            }
        } else {
            restorePanelStyle();
        }
        return true;
    }

    function restorePanelStyle() {
        if (backdropItem) {
            backdropItem.destroy();
            backdropItem = null;
        }
        if (panelRoot && panelRoot.containment) {
            const cont = panelRoot.containment;
            cont.plasmoid.backgroundHints = PlasmaCore.Types.DefaultBackground;
            cont.anchors.leftMargin = 0;
            cont.anchors.rightMargin = 0;
            cont.anchors.topMargin = 0;
            cont.anchors.bottomMargin = 0;
        }
    }

    Timer {
        id: attachTimer
        interval: 120
        repeat: true
        running: true
        onTriggered: {
            root.retryCount += 1;
            if (root.applyFloatStyle() || root.retryCount >= 20) {
                attachTimer.stop();
            }
        }
    }

    onActiveChanged: applyFloatStyle()
    onTopGapChanged: applyFloatStyle()
    onBottomGapChanged: applyFloatStyle()
    onSideGapChanged: applyFloatStyle()
    onBgOpacityChanged: applyFloatStyle()
    onSvgPathChanged: applyFloatStyle()

    Component.onCompleted: applyFloatStyle()
    Component.onDestruction: restorePanelStyle()

    // Invisible (0px) during normal use; shows a tiny handle in Panel Edit Mode
    // so you can Right-click -> Configure Bioshock Permanent Float...
    fullRepresentation: Item {
        Layout.minimumWidth: root.inEditMode ? 24 : 0
        Layout.preferredWidth: root.inEditMode ? 24 : 0
        Layout.maximumWidth: root.inEditMode ? 24 : 0
        Layout.fillHeight: true
        visible: root.inEditMode

        Kirigami.Icon {
            anchors.centerIn: parent
            source: "window-pin"
            isMask: true
            color: Kirigami.Theme.highlightColor
            implicitWidth: 16
            implicitHeight: 16
        }

        PlasmaComponents.ToolTip.text: "Bioshock Permanent Float (Right-click to configure gaps)"
        PlasmaComponents.ToolTip.visible: root.inEditMode && editHover.containsMouse

        MouseArea {
            id: editHover
            anchors.fill: parent
            hoverEnabled: true
        }
    }
}
