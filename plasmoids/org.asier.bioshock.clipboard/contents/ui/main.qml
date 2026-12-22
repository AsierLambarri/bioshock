import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kquickcontrolsaddons as KQuickControlsAddons
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.private.clipboard as ClipboardPrivate
import org.kde.prison as Prison

PlasmoidItem {
    id: root

    switchWidth: Kirigami.Units.gridUnit * 10
    switchHeight: Kirigami.Units.gridUnit * 10
    preferredRepresentation: compactRepresentation

    ClipboardPrivate.HistoryModel {
        id: historyModel
        filterCaseSensitivity: Qt.CaseInsensitive

        onStarredCountChanged: {
            if (starredCount === 0 && starredOnly) {
                starredOnly = false;
            }
        }
    }

    ClipboardPrivate.KlipperInterface {
        id: klipperInterface
    }

    function cleanSnippet(rawText) {
        if (!rawText) {
            return "";
        }
        return String(rawText).replace(/\s+/g, " ").trim();
    }

    toolTipMainText: "Clipboard"
    toolTipSubText: {
        const current = cleanSnippet(historyModel.currentText);
        if (current.length === 0) {
            return historyModel.sourceCount > 0
                ? (historyModel.sourceCount + " items in history")
                : "Clipboard is empty";
        }
        return current.length > 70 ? (current.slice(0, 70) + "…") : current;
    }

    // =========================================================================
    // Compact Representation (Crisp monochrome Breeze clipboard button)
    // =========================================================================
    compactRepresentation: Item {
        id: compactRoot

        readonly property int configuredSize: Math.max(12, Math.min(24, Plasmoid.configuration.barIconSize || 19))
        readonly property int effectiveIconSize: Math.min(configuredSize, Math.max(12, height - 4))

        Layout.minimumWidth: effectiveIconSize + Kirigami.Units.smallSpacing * 3
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.fillHeight: true

        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 2
            anchors.bottomMargin: 2
            radius: Kirigami.Units.cornerRadius
            color: {
                if (root.expanded) {
                    return Qt.alpha(Kirigami.Theme.highlightColor, 0.18);
                }
                if (compactMouse.containsMouse) {
                    return Qt.alpha(Kirigami.Theme.textColor, 0.09);
                }
                return "transparent";
            }
            border.width: root.expanded ? 1 : 0
            border.color: Kirigami.Theme.highlightColor

            Behavior on color {
                ColorAnimation { duration: Kirigami.Units.shortDuration }
            }
        }

        Kirigami.Icon {
            anchors.centerIn: parent
            source: "klipper-symbolic"
            isMask: true
            color: Kirigami.Theme.textColor
            opacity: historyModel.sourceCount > 0 ? 0.92 : 0.60
            implicitWidth: compactRoot.effectiveIconSize
            implicitHeight: compactRoot.effectiveIconSize
        }

        MouseArea {
            id: compactMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expanded = !root.expanded
        }
    }

    // =========================================================================
    // Full Representation (Compact Fedora-KDE Breeze Clipboard Popup)
    // =========================================================================
    fullRepresentation: PlasmaExtras.Representation {
        id: fullRoot
        collapseMarginsHint: true

        readonly property real popupW: Math.max(12, Plasmoid.configuration.popupWidthUnits || 17)
        readonly property real popupH: Math.max(10, Plasmoid.configuration.popupHeightUnits || 23.8)
        readonly property int maxItemLines: Math.max(1, Math.min(3, Plasmoid.configuration.maxLines || 1))
        readonly property bool showSearchBox: Plasmoid.configuration.showSearch !== false
        readonly property bool showActions: Plasmoid.configuration.showActionButtons !== false
        readonly property string activeMode: stack.currentItem ? (stack.currentItem.pageMode || "list") : "list"

        Layout.minimumWidth: Math.round(Kirigami.Units.gridUnit * popupW)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.minimumHeight: Math.round(Kirigami.Units.gridUnit * popupH)
        Layout.preferredHeight: Layout.minimumHeight

        Connections {
            target: root
            function onExpandedChanged() {
                if (!root.expanded) {
                    if (stack.depth > 1) {
                        stack.pop(null, QQC2.StackView.Immediate);
                    }
                    searchField.text = "";
                    historyModel.setFilterFixedString("");
                }
            }
        }

        header: PlasmaExtras.PlasmoidHeading {
            contentItem: ColumnLayout {
                spacing: Kirigami.Units.smallSpacing

                // List mode header
                RowLayout {
                    visible: fullRoot.activeMode === "list"
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    PlasmaExtras.Heading {
                        level: 4
                        text: historyModel.starredOnly ? "Starred" : "Clipboard"
                    }

                    PlasmaComponents.Label {
                        visible: historyModel.sourceCount > 0
                        text: historyModel.starredOnly
                            ? ("(" + historyModel.starredCount + ")")
                            : ("(" + historyModel.sourceCount + ")")
                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                        opacity: 0.6
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    PlasmaComponents.ToolButton {
                        visible: historyModel.starredCount > 0 || historyModel.starredOnly
                        icon.name: historyModel.starredOnly ? "starred-symbolic" : "non-starred-symbolic"
                        display: PlasmaComponents.AbstractButton.IconOnly
                        flat: true
                        checkable: true
                        checked: historyModel.starredOnly
                        PlasmaComponents.ToolTip.text: historyModel.starredOnly
                            ? "Show all history"
                            : ("Show starred only (" + historyModel.starredCount + ")")
                        PlasmaComponents.ToolTip.visible: hovered
                        onClicked: historyModel.starredOnly = !historyModel.starredOnly
                    }

                    PlasmaComponents.ToolButton {
                        icon.name: "edit-clear-history"
                        display: PlasmaComponents.AbstractButton.IconOnly
                        flat: true
                        enabled: historyModel.sourceCount > 0
                        PlasmaComponents.ToolTip.text: "Clear history"
                        PlasmaComponents.ToolTip.visible: hovered
                        onClicked: historyModel.clearHistory()
                    }

                    PlasmaComponents.ToolButton {
                        icon.name: "configure"
                        display: PlasmaComponents.AbstractButton.IconOnly
                        flat: true
                        PlasmaComponents.ToolTip.text: "Configure Clipboard"
                        PlasmaComponents.ToolTip.visible: hovered
                        onClicked: {
                            root.expanded = false;
                            klipperInterface.configure();
                        }
                    }
                }

                // Subpage header (Edit / QR Code)
                RowLayout {
                    visible: fullRoot.activeMode !== "list"
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    PlasmaComponents.ToolButton {
                        icon.name: "go-previous-view"
                        display: PlasmaComponents.AbstractButton.IconOnly
                        flat: true
                        PlasmaComponents.ToolTip.text: "Return to Clipboard"
                        PlasmaComponents.ToolTip.visible: hovered
                        onClicked: stack.pop()
                    }

                    PlasmaExtras.Heading {
                        level: 4
                        text: fullRoot.activeMode === "qr" ? "QR Code" : "Edit Entry"
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    PlasmaComponents.ToolButton {
                        visible: fullRoot.activeMode === "qr"
                        enabled: stack.currentItem && stack.currentItem.qrReady === true
                        icon.name: "edit-copy"
                        text: "Copy"
                        flat: true
                        PlasmaComponents.ToolTip.text: "Copy QR code image to clipboard"
                        PlasmaComponents.ToolTip.visible: hovered
                        onClicked: {
                            if (stack.currentItem && stack.currentItem.copyQr) {
                                stack.currentItem.copyQr();
                            }
                        }
                    }
                }

                PlasmaExtras.SearchField {
                    id: searchField
                    visible: fullRoot.activeMode === "list" && fullRoot.showSearchBox && historyModel.sourceCount > 0
                    Layout.fillWidth: true
                    placeholderText: "Filter…"
                    onTextChanged: historyModel.setFilterFixedString(text)
                }
            }
        }

        contentItem: QQC2.StackView {
            id: stack
            clip: true

            initialItem: PlasmaComponents.ScrollView {
                id: listPage
                readonly property string pageMode: "list"
                clip: true

                ListView {
                    id: clipList
                    model: historyModel
                    spacing: 2
                    topMargin: Kirigami.Units.smallSpacing
                    bottomMargin: Kirigami.Units.smallSpacing
                    leftMargin: Kirigami.Units.smallSpacing
                    rightMargin: Kirigami.Units.smallSpacing

                    PlasmaExtras.PlaceholderMessage {
                        anchors.centerIn: parent
                        width: parent.width - Kirigami.Units.largeSpacing * 2
                        visible: clipList.count === 0
                        iconName: "klipper-symbolic"
                        text: {
                            if (searchField.text.length > 0) {
                                return "No matches";
                            }
                            if (historyModel.starredOnly) {
                                return "No starred items";
                            }
                            return "Clipboard is empty";
                        }
                    }

                    delegate: Rectangle {
                        id: clipRow

                        // HistoryItemType bitmask from KDE Klipper (historyitem.h):
                        // Text = 1 << 1 (2), Image = 1 << 2 (4), Url = 1 << 3 (8)
                        readonly property int itemType: model.type ?? 0
                        readonly property bool isText: itemType === 2
                        readonly property bool isImage: itemType === 4
                        readonly property bool isUrl: itemType === 8
                        readonly property bool isStarred: Boolean(model.starred)
                        readonly property bool isTop: index === 0 && searchField.text.length === 0 && !historyModel.starredOnly
                        readonly property string previewText: root.cleanSnippet(model.display)
                        readonly property bool rowHovered: rowHover.hovered || rowMouse.containsMouse
                            || invokeBtn.hovered || qrBtn.hovered || editBtn.hovered
                            || deleteBtn.hovered || starBtn.hovered

                        width: clipList.width - clipList.leftMargin - clipList.rightMargin
                        implicitHeight: isImage
                            ? Math.max(Kirigami.Units.gridUnit * 2.8, rowLayout.implicitHeight + 8)
                            : Math.max(Kirigami.Units.gridUnit * 1.7, rowLayout.implicitHeight + 8)
                        radius: Kirigami.Units.cornerRadius

                        color: {
                            if (rowHovered) {
                                return Qt.alpha(Kirigami.Theme.highlightColor, 0.16);
                            }
                            if (isTop) {
                                return Qt.alpha(Kirigami.Theme.textColor, 0.05);
                            }
                            return "transparent";
                        }

                        border.width: rowHovered ? 1 : 0
                        border.color: Qt.alpha(Kirigami.Theme.highlightColor, 0.55)

                        HoverHandler {
                            id: rowHover
                        }

                        // Subtle Breeze accent bar on the active (top) clipboard entry
                        Rectangle {
                            visible: clipRow.isTop
                            width: 2
                            radius: 1
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 2
                            anchors.topMargin: 4
                            anchors.bottomMargin: 4
                            color: Kirigami.Theme.highlightColor
                        }

                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (model.uuid) {
                                    historyModel.moveToTop(model.uuid);
                                }
                                root.expanded = false;
                            }
                        }

                        RowLayout {
                            id: rowLayout
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.leftMargin: Kirigami.Units.smallSpacing * 2
                            anchors.rightMargin: Kirigami.Units.smallSpacing
                            spacing: Kirigami.Units.smallSpacing

                            Image {
                                visible: clipRow.isImage
                                source: clipRow.isImage ? (model.decoration ?? "") : ""
                                cache: false
                                smooth: true
                                fillMode: Image.PreserveAspectFit
                                sourceSize.height: Kirigami.Units.gridUnit * 2.4
                                Layout.preferredHeight: Kirigami.Units.gridUnit * 2.2
                                Layout.maximumWidth: Kirigami.Units.gridUnit * 6
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Kirigami.Icon {
                                visible: clipRow.isUrl
                                source: "link"
                                isMask: true
                                color: Kirigami.Theme.textColor
                                opacity: 0.72
                                implicitWidth: Kirigami.Units.iconSizes.small
                                implicitHeight: Kirigami.Units.iconSizes.small
                                Layout.alignment: Qt.AlignVCenter
                            }

                            PlasmaComponents.Label {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: {
                                    if (clipRow.isImage) {
                                        return clipRow.previewText.length > 0 ? clipRow.previewText : "Image";
                                    }
                                    return clipRow.previewText;
                                }
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                font.weight: clipRow.isTop ? Font.Medium : Font.Normal
                                color: Kirigami.Theme.textColor
                                wrapMode: fullRoot.maxItemLines > 1 ? Text.Wrap : Text.NoWrap
                                maximumLineCount: fullRoot.maxItemLines
                                elide: Text.ElideRight
                            }

                            // Passive star badge when starred & not hovered
                            Kirigami.Icon {
                                visible: clipRow.isStarred && !(fullRoot.showActions && clipRow.rowHovered)
                                source: "starred-symbolic"
                                isMask: true
                                color: Kirigami.Theme.highlightColor
                                opacity: 0.85
                                implicitWidth: 14
                                implicitHeight: 14
                                Layout.rightMargin: 3
                                Layout.alignment: Qt.AlignVCenter
                            }

                            // Native KDE Klipper per-entry action buttons on hover
                            RowLayout {
                                id: actionRow
                                visible: fullRoot.showActions && clipRow.rowHovered
                                spacing: 1
                                Layout.alignment: Qt.AlignVCenter

                                PlasmaComponents.ToolButton {
                                    id: invokeBtn
                                    icon.name: "system-run"
                                    icon.width: Kirigami.Units.iconSizes.small
                                    icon.height: Kirigami.Units.iconSizes.small
                                    display: PlasmaComponents.AbstractButton.IconOnly
                                    flat: true
                                    padding: 2
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    PlasmaComponents.ToolTip.text: "Invoke action"
                                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                                    PlasmaComponents.ToolTip.visible: hovered
                                    onClicked: {
                                        if (model.uuid) {
                                            historyModel.invokeAction(model.uuid);
                                        }
                                    }
                                }

                                PlasmaComponents.ToolButton {
                                    id: qrBtn
                                    visible: clipRow.isText
                                    icon.name: "view-barcode-qr"
                                    icon.width: Kirigami.Units.iconSizes.small
                                    icon.height: Kirigami.Units.iconSizes.small
                                    display: PlasmaComponents.AbstractButton.IconOnly
                                    flat: true
                                    padding: 2
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    PlasmaComponents.ToolTip.text: "Show QR code"
                                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                                    PlasmaComponents.ToolTip.visible: hovered
                                    onClicked: {
                                        stack.push(qrPageComponent, {
                                            text: String(model.display ?? "")
                                        });
                                    }
                                }

                                PlasmaComponents.ToolButton {
                                    id: editBtn
                                    visible: clipRow.isText
                                    icon.name: "document-edit"
                                    icon.width: Kirigami.Units.iconSizes.small
                                    icon.height: Kirigami.Units.iconSizes.small
                                    display: PlasmaComponents.AbstractButton.IconOnly
                                    flat: true
                                    padding: 2
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    PlasmaComponents.ToolTip.text: "Edit contents"
                                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                                    PlasmaComponents.ToolTip.visible: hovered
                                    onClicked: {
                                        stack.push(editPageComponent, {
                                            modelItem: model,
                                            initialText: String(model.display ?? ""),
                                            itemUuid: model.uuid
                                        });
                                    }
                                }

                                PlasmaComponents.ToolButton {
                                    id: deleteBtn
                                    icon.name: "edit-delete"
                                    icon.width: Kirigami.Units.iconSizes.small
                                    icon.height: Kirigami.Units.iconSizes.small
                                    display: PlasmaComponents.AbstractButton.IconOnly
                                    flat: true
                                    padding: 2
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    PlasmaComponents.ToolTip.text: "Remove from history"
                                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                                    PlasmaComponents.ToolTip.visible: hovered
                                    onClicked: {
                                        if (model.uuid) {
                                            historyModel.remove(model.uuid);
                                            clipList.forceLayout();
                                        }
                                    }
                                }

                                PlasmaComponents.ToolButton {
                                    id: starBtn
                                    icon.name: clipRow.isStarred ? "starred-symbolic" : "non-starred-symbolic"
                                    icon.width: Kirigami.Units.iconSizes.small
                                    icon.height: Kirigami.Units.iconSizes.small
                                    display: PlasmaComponents.AbstractButton.IconOnly
                                    flat: true
                                    padding: 2
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    PlasmaComponents.ToolTip.text: clipRow.isStarred ? "Remove star" : "Star"
                                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                                    PlasmaComponents.ToolTip.visible: hovered
                                    onClicked: {
                                        model.starred = !clipRow.isStarred;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // Edit Entry Subpage
        // =====================================================================
        Component {
            id: editPageComponent

            ColumnLayout {
                id: editPage
                readonly property string pageMode: "edit"
                property var modelItem: null
                property string initialText: ""
                property var itemUuid: null
                spacing: 0

                function saveAndExit() {
                    if (editPage.modelItem) {
                        editPage.modelItem.display = textArea.text;
                    }
                    if (editPage.itemUuid) {
                        historyModel.moveToTop(editPage.itemUuid);
                    }
                    stack.pop();
                    clipList.currentIndex = 0;
                    clipList.positionViewAtBeginning();
                }

                Keys.onEscapePressed: stack.pop()

                QQC2.StackView.onActivated: {
                    textArea.forceActiveFocus(Qt.ActiveWindowFocusReason);
                    textArea.cursorPosition = textArea.text.length;
                }

                Shortcut {
                    enabled: textArea.text !== editPage.initialText
                    sequence: StandardKey.Save
                    onActivated: editPage.saveAndExit()
                }

                PlasmaComponents.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: Kirigami.Units.smallSpacing * 2
                    Layout.rightMargin: Kirigami.Units.smallSpacing * 2
                    Layout.topMargin: Kirigami.Units.smallSpacing * 2

                    PlasmaComponents.TextArea {
                        id: textArea
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        text: editPage.initialText
                        font.pointSize: Kirigami.Theme.smallFont.pointSize

                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Escape) {
                                stack.pop();
                                event.accepted = true;
                            } else if (textArea.text !== editPage.initialText
                                       && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                       && !(event.modifiers & Qt.ShiftModifier)) {
                                editPage.saveAndExit();
                                event.accepted = true;
                            } else {
                                event.accepted = false;
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    Layout.margins: Kirigami.Units.smallSpacing * 2
                    spacing: Kirigami.Units.smallSpacing

                    PlasmaComponents.Button {
                        enabled: textArea.text !== editPage.initialText
                        text: "Save"
                        icon.name: "document-save"
                        onClicked: editPage.saveAndExit()
                    }

                    PlasmaComponents.Button {
                        text: "Cancel"
                        icon.name: "dialog-cancel"
                        onClicked: stack.pop()
                    }
                }
            }
        }

        // =====================================================================
        // QR Code Subpage (native Prison QR renderer + Copy image)
        // =====================================================================
        Component {
            id: qrPageComponent

            Item {
                id: qrPage
                readonly property string pageMode: "qr"
                property string text: ""
                readonly property bool valid: barcodeItem.implicitWidth > 0 && barcodeItem.implicitHeight > 0
                readonly property bool fit: barcodeItem.implicitWidth <= barcodeItem.width && barcodeItem.implicitHeight <= barcodeItem.height
                readonly property bool qrReady: valid && fit

                function copyQr() {
                    if (!qrReady) {
                        return;
                    }
                    barcodeItem.grabToImage(function(result) {
                        qrClipboard.content = result.image;
                        qrFeedback.show("QR code image copied to clipboard", 3000);
                    });
                }

                Keys.onEscapePressed: stack.pop()

                QQC2.StackView.onActivated: qrPage.forceActiveFocus(Qt.OtherFocusReason)

                KQuickControlsAddons.Clipboard {
                    id: qrClipboard
                }

                Rectangle {
                    readonly property int shortestSize: Math.floor(Math.min(qrPage.width, qrPage.height))

                    anchors.centerIn: parent
                    width: Math.max(0, shortestSize - 2 * Kirigami.Units.largeSpacing)
                    height: width
                    color: barcodeItem.backgroundColor
                    radius: Kirigami.Units.cornerRadius
                    opacity: qrPage.qrReady ? 1 : 0

                    Prison.Barcode {
                        id: barcodeItem
                        anchors.fill: parent
                        anchors.margins: Kirigami.Units.cornerRadius
                        barcodeType: Prison.Barcode.QRCode
                        content: qrPage.text

                        Drag.dragType: Drag.Automatic
                        Drag.supportedActions: Qt.CopyAction

                        HoverHandler {
                            enabled: qrPage.qrReady
                            cursorShape: Qt.OpenHandCursor
                        }

                        DragHandler {
                            id: qrDragHandler
                            enabled: qrPage.qrReady
                            onActiveChanged: {
                                if (active) {
                                    barcodeItem.grabToImage(function(result) {
                                        barcodeItem.Drag.imageSource = result.url;
                                        barcodeItem.Drag.mimeData = {
                                            "image/png": result.image
                                        };
                                        barcodeItem.Drag.active = qrDragHandler.active;
                                    });
                                } else {
                                    barcodeItem.Drag.active = false;
                                }
                            }
                        }
                    }

                    Item {
                        id: qrFeedbackAnchor
                        anchors.centerIn: barcodeItem
                        width: 4
                        height: 4

                        PlasmaComponents.ToolTip {
                            id: qrFeedback
                            parent: qrFeedbackAnchor
                        }
                    }
                }

                PlasmaExtras.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.gridUnit * 2
                    visible: !qrPage.qrReady
                    iconName: qrPage.valid ? "dialog-transform" : "data-error"
                    text: qrPage.valid
                        ? "Text is too long to fit a QR code at this popup size."
                        : "Could not generate QR code."
                }
            }
        }
    }
}
