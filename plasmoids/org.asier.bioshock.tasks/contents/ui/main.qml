import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.private.volume as PlasmaVolume
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    // Inline taskbar widget — never collapses to a popup icon
    preferredRepresentation: fullRepresentation

    // --- KWin Virtual Desktop & Activity Models ---
    TaskManager.VirtualDesktopInfo {
        id: vdInfoObj
    }

    TaskManager.ActivityInfo {
        id: activityInfoObj
    }

    // Properly handle Qt 6 QStringList sequence objects (Array.isArray() is false on them!),
    // JS arrays, and comma-separated config strings.
    readonly property var parsedLaunchers: {
        const raw = Plasmoid.configuration.launchers;
        if (!raw) {
            return [];
        }
        if (typeof raw === "string") {
            return raw.split(",").map(s => s.trim()).filter(s => s.length > 0);
        }
        if (typeof raw.length === "number") {
            const out = [];
            for (let i = 0; i < raw.length; ++i) {
                const item = String(raw[i] || "").trim();
                if (item.length > 0) {
                    out.push(item);
                }
            }
            return out;
        }
        return [];
    }

    // Exact stock Icons-and-Text Task Manager semantics:
    //   - separateLaunchers: true + launchInPlace: false + hideActivatedLaunchers: true
    //     keeps closed fixed icons on the left; opening a pinned app hides its left
    //     icon and moves the opened tab to the right (sorted alphabetically).
    //   - filterHidden: false + filterMinimized: false keeps minimized windows visible.
    TaskManager.TasksModel {
        id: tasksModelObj
        virtualDesktop: vdInfoObj.currentDesktop
        activity: activityInfoObj.currentActivity
        filterByVirtualDesktop: Plasmoid.configuration.showOnlyCurrentDesktop === true
        filterByActivity: true
        filterHidden: false
        filterMinimized: false
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        sortMode: TaskManager.TasksModel.SortAlpha
        separateLaunchers: true
        launchInPlace: false
        hideActivatedLaunchers: true
        launcherList: root.parsedLaunchers
    }

    // --- Live Per-App & Per-Window Audio Stream Tracker (PulseAudioQt / PipeWire) ---
    property int audioRevision: 0
    // Remembers streamKey -> winUuid once a stream's media.name matches a specific window
    // (so switching browser tabs keeps the speaker glued to the playing window).
    property var streamOwnerByKey: ({})

    PlasmaVolume.SinkInputModel {
        id: sinkInputModel
    }

    Instantiator {
        id: audioStreamInstantiator
        model: sinkInputModel
        delegate: QtObject {
            required property int index
            required property var model

            readonly property var pulseObj: model.PulseObject ?? null
            readonly property bool isVirtual: Boolean(pulseObj && pulseObj.virtualStream)
            // Read model roles directly so QML updates reactively on mute/unmute/cork changes
            readonly property bool corked: Boolean(model.Corked !== undefined ? model.Corked : (pulseObj ? pulseObj.corked : true))
            readonly property bool muted: Boolean(model.Muted !== undefined ? model.Muted : (pulseObj ? pulseObj.muted : false))

            readonly property string streamKey: {
                if (pulseObj && pulseObj.index !== undefined) {
                    return "si:" + String(pulseObj.index);
                }
                return "row:" + String(index);
            }

            readonly property int streamPid: {
                if (!pulseObj) return -1;
                const props = pulseObj.properties;
                if (props && props["application.process.id"]) {
                    const p = parseInt(props["application.process.id"], 10);
                    if (!isNaN(p) && p > 0) return p;
                }
                if (pulseObj.client && pulseObj.client.properties && pulseObj.client.properties["application.process.id"]) {
                    const cp = parseInt(pulseObj.client.properties["application.process.id"], 10);
                    if (!isNaN(cp) && cp > 0) return cp;
                }
                return -1;
            }

            readonly property string mediaName: {
                if (!pulseObj) return "";
                const props = pulseObj.properties;
                const raw = (props && props["media.name"])
                    ? String(props["media.name"])
                    : (pulseObj.name ? String(pulseObj.name) : "");
                const trimmed = raw.trim();
                const lower = trimmed.toLowerCase();
                // Ignore generic engine labels that carry no window-title signal
                if (lower === "" || lower === "audiostream" || lower === "audioipc"
                        || lower === "playback stream" || lower === "output" || lower === "audio") {
                    return "";
                }
                return trimmed;
            }

            readonly property string streamAppHint: {
                const parts = [];
                if (pulseObj) {
                    if (pulseObj.properties) {
                        if (pulseObj.properties["application.name"]) parts.push(String(pulseObj.properties["application.name"]));
                        if (pulseObj.properties["application.icon_name"]) parts.push(String(pulseObj.properties["application.icon_name"]));
                        if (pulseObj.properties["application.process.binary"]) parts.push(String(pulseObj.properties["application.process.binary"]));
                    }
                    if (pulseObj.client && pulseObj.client.name) parts.push(String(pulseObj.client.name));
                    if (pulseObj.name) parts.push(String(pulseObj.name));
                }
                return parts.join(" ").toLowerCase();
            }

            function currentMuted() {
                if (pulseObj && pulseObj.muted !== undefined) {
                    return Boolean(pulseObj.muted);
                }
                return Boolean(muted);
            }

            function setStreamMuted(val) {
                if (pulseObj) {
                    pulseObj.muted = val;
                }
                try {
                    model.Muted = val;
                } catch (e) {
                }
            }

            onCorkedChanged: root.audioRevision += 1
            onMutedChanged: root.audioRevision += 1
            onStreamPidChanged: root.audioRevision += 1
            onMediaNameChanged: root.audioRevision += 1
            onStreamAppHintChanged: root.audioRevision += 1
        }
        onObjectAdded: root.audioRevision += 1
        onObjectRemoved: root.audioRevision += 1
    }

    function normalizedAppTokens(appName, appId) {
        const tokens = [];
        const addToken = (raw) => {
            const cleaned = String(raw || "")
                .toLowerCase()
                .replace(/\.desktop$/, "")
                .trim();
            if (cleaned.length >= 3 && tokens.indexOf(cleaned) === -1) {
                tokens.push(cleaned);
            }
            const dotParts = cleaned.split(".");
            const tail = dotParts[dotParts.length - 1];
            if (tail && tail.length >= 3 && tokens.indexOf(tail) === -1) {
                tokens.push(tail);
            }
            const wordParts = cleaned.split(/\s+/);
            const lastWord = wordParts[wordParts.length - 1];
            if (lastWord && lastWord.length >= 3 && tokens.indexOf(lastWord) === -1) {
                tokens.push(lastWord);
            }
        };
        addToken(appName);
        addToken(appId);
        return tokens;
    }

    // Returns all active (or muted!) audio streams belonging to an application/group.
    // Crucially: muted streams stay included EVEN IF corked so clicking the speaker
    // button again can ALWAYS unmute/restart audio!
    function matchingAppStreams(appPid, appName, appId) {
        const matches = [];
        const pidNum = Number(appPid) || -1;
        const tokens = normalizedAppTokens(appName, appId);

        for (let i = 0; i < audioStreamInstantiator.count; ++i) {
            const obj = audioStreamInstantiator.objectAt(i);
            if (!obj || !obj.pulseObj || obj.isVirtual) {
                continue;
            }
            const isMuted = obj.currentMuted();
            if (obj.corked && !isMuted) {
                continue;
            }
            let matched = false;
            if (pidNum > 0 && obj.streamPid === pidNum) {
                matched = true;
            } else if (tokens.length > 0 && obj.streamAppHint.length > 0) {
                for (let t = 0; t < tokens.length; ++t) {
                    if (obj.streamAppHint.indexOf(tokens[t]) !== -1) {
                        matched = true;
                        break;
                    }
                }
            }
            if (matched) {
                matches.push(obj);
            }
        }
        return matches;
    }

    function titleMatchesMedia(rawWinTitle, mediaName) {
        const win = String(rawWinTitle || "").toLowerCase().trim();
        const media = String(mediaName || "").toLowerCase().trim();
        if (win.length < 2 || media.length < 2) {
            return false;
        }
        if (win.indexOf(media) !== -1 || media.indexOf(win) !== -1) {
            return true;
        }
        // Strip trailing " - YouTube", " — Mozilla Firefox", etc. and compare core title
        const mediaCore = media.replace(/\s*[-—–|]\s*(youtube|spotify|vimeo|twitch|soundcloud|mozilla firefox|chromium|google chrome)\s*$/i, "").trim();
        if (mediaCore.length >= 4 && win.indexOf(mediaCore) !== -1) {
            return true;
        }
        return false;
    }

    // Matches streams belonging to ONE SPECIFIC child window inside a multi-window group
    // (never tied to which window is currently focused!).
    // `siblings`: array of { winUuid, pid, rawTitle } across the group's child windows.
    function matchingWindowStreams(winUuid, winPid, rawWinTitle, appName, appId, siblings) {
        const appStreams = matchingAppStreams(winPid, appName, appId);
        if (appStreams.length === 0) {
            return [];
        }
        if (!siblings || siblings.length <= 1) {
            return appStreams;
        }

        // Check if siblings have distinct PIDs (e.g. separate VLC/mpv processes)
        let distinctPids = false;
        const firstPid = siblings[0] ? siblings[0].pid : -1;
        for (let p = 1; p < siblings.length; ++p) {
            if (siblings[p] && siblings[p].pid !== firstPid) {
                distinctPids = true;
                break;
            }
        }

        const owned = [];
        for (let i = 0; i < appStreams.length; ++i) {
            const st = appStreams[i];

            // 1. Distinct-PID match (independent processes)
            if (distinctPids && st.streamPid > 0) {
                if (st.streamPid === winPid) {
                    owned.push(st);
                }
                continue;
            }

            // 2. Match stream media.name against sibling window titles (e.g. YouTube vs Wikipedia!)
            if (st.mediaName.length > 0) {
                let matchedSiblingUuid = "";
                for (let s = 0; s < siblings.length; ++s) {
                    const sib = siblings[s];
                    if (sib && titleMatchesMedia(sib.rawTitle, st.mediaName)) {
                        matchedSiblingUuid = sib.winUuid;
                        break;
                    }
                }
                if (matchedSiblingUuid.length > 0) {
                    root.streamOwnerByKey[st.streamKey] = matchedSiblingUuid;
                    if (matchedSiblingUuid === winUuid) {
                        owned.push(st);
                    }
                    continue;
                }
            }

            // 3. Sticky remembered owner (e.g. switched tabs inside the YouTube Firefox window)
            const rememberedUuid = root.streamOwnerByKey[st.streamKey] || "";
            if (rememberedUuid.length > 0) {
                let stillExists = false;
                for (let k = 0; k < siblings.length; ++k) {
                    if (siblings[k] && siblings[k].winUuid === rememberedUuid) {
                        stillExists = true;
                        break;
                    }
                }
                if (stillExists) {
                    if (rememberedUuid === winUuid) {
                        owned.push(st);
                    }
                    continue;
                }
            }

            // 4. Fallback when a multi-window single-PID app exposes no media.name at all:
            //    keep it stable on the first sibling (never jumping on window focus changes!)
            if (siblings[0] && siblings[0].winUuid === winUuid) {
                owned.push(st);
            }
        }
        return owned;
    }

    function summarizeStreams(streams) {
        if (!streams || streams.length === 0) {
            return { hasAudio: false, muted: false };
        }
        let allMuted = true;
        for (let i = 0; i < streams.length; ++i) {
            if (!streams[i].currentMuted()) {
                allMuted = false;
                break;
            }
        }
        return { hasAudio: true, muted: allMuted };
    }

    function toggleStreamsMute(streams) {
        if (!streams || streams.length === 0) {
            return;
        }
        let allMuted = true;
        for (let i = 0; i < streams.length; ++i) {
            if (!streams[i].currentMuted()) {
                allMuted = false;
                break;
            }
        }
        const nextMute = !allMuted;
        for (let j = 0; j < streams.length; ++j) {
            streams[j].setStreamMuted(nextMute);
        }
        root.audioRevision += 1;
    }

    function getAppAudioState(appPid, appName, appId) {
        return summarizeStreams(matchingAppStreams(appPid, appName, appId));
    }

    function toggleAppAudioMute(appPid, appName, appId) {
        toggleStreamsMute(matchingAppStreams(appPid, appName, appId));
    }

    function getWindowAudioState(winUuid, winPid, rawWinTitle, appName, appId, siblings) {
        return summarizeStreams(matchingWindowStreams(winUuid, winPid, rawWinTitle, appName, appId, siblings));
    }

    function toggleWindowAudioMute(winUuid, winPid, rawWinTitle, appName, appId, siblings) {
        toggleStreamsMute(matchingWindowStreams(winUuid, winPid, rawWinTitle, appName, appId, siblings));
    }

    // Exported for child delegates
    readonly property alias tasksModel: tasksModelObj
    readonly property int configuredTaskWidth: Math.max(110, Math.min(280, Plasmoid.configuration.taskWidth || 196))
    readonly property int maxExpandedSlots: Math.max(2, Math.min(6, Plasmoid.configuration.maxExpandedSlots || 4))
    readonly property bool keepLastExpanded: Plasmoid.configuration.keepLastExpanded !== false
    readonly property bool stripAppName: Plasmoid.configuration.stripAppName !== false
    readonly property string collapsedIndicator: Plasmoid.configuration.collapsedIndicator || "layers"
    readonly property bool showSegments: collapsedIndicator === "segments" || collapsedIndicator === "both"
    readonly property bool showCountBadge: collapsedIndicator === "badge" || collapsedIndicator === "both"
    readonly property bool showQuickView: Plasmoid.configuration.showQuickView !== false
    readonly property string middleClickAction: Plasmoid.configuration.middleClickAction || "newInstance"
    readonly property int launcherWidth: 40
    readonly property int slotSpacing: 2

    // Tracks which app group stays unfolded in the Accordion when focus leaves
    // temporarily (e.g. clicking panel widgets)
    property string lastActiveGroupKey: ""

    // Updated live by barContainer.recalcSlotWidth()
    property int effectiveSlotWidth: configuredTaskWidth
    property int visibleLauncherCount: 0

    // --- Clean redundant app name suffix/prefix for Narrow buttons ---
    function cleanTitle(rawTitle, appName) {
        const raw = String(rawTitle || "").trim();
        const app = String(appName || "").trim();
        if (raw.length === 0) {
            return app;
        }
        if (!stripAppName || app.length === 0) {
            return raw;
        }

        const seps = [" — ", " – ", " - ", " | "];
        for (let i = 0; i < seps.length; ++i) {
            const sep = seps[i];
            const suffix = sep + app;
            if (raw.length > suffix.length && raw.toLowerCase().endsWith(suffix.toLowerCase())) {
                const stripped = raw.slice(0, raw.length - suffix.length).trim();
                if (stripped.length > 0) {
                    return stripped;
                }
            }
            const prefix = app + sep;
            if (raw.length > prefix.length && raw.toLowerCase().startsWith(prefix.toLowerCase())) {
                const stripped = raw.slice(prefix.length).trim();
                if (stripped.length > 0) {
                    return stripped;
                }
            }
        }

        const commonSuffixes = [
            " — Mozilla Firefox", " - Mozilla Firefox",
            " — Google Chrome", " - Google Chrome",
            " — Chromium", " - Chromium",
            " — Visual Studio Code", " - Visual Studio Code",
            " — Konsole", " — Dolphin", " — Okular",
            " - Spotify", " — Spotify"
        ];
        for (let j = 0; j < commonSuffixes.length; ++j) {
            const sfx = commonSuffixes[j];
            if (raw.length > sfx.length && raw.toLowerCase().endsWith(sfx.toLowerCase())) {
                const stripped = raw.slice(0, raw.length - sfx.length).trim();
                if (stripped.length > 0) {
                    return stripped;
                }
            }
        }

        return raw;
    }

    function desktopTagForList(vdList) {
        if (!vdList || vdList.length === 0 || !vdInfoObj.desktopIds || vdInfoObj.desktopIds.length <= 1) {
            return "";
        }
        if (vdList.indexOf(vdInfoObj.currentDesktop) !== -1) {
            return "";
        }
        const idx = vdInfoObj.desktopIds.indexOf(vdList[0]);
        return idx >= 0 ? ("D" + (idx + 1)) : "";
    }

    function openNewInstance(groupRow, isGroup, isLauncher) {
        if (groupRow < 0) {
            return;
        }
        if (isLauncher) {
            tasksModelObj.requestActivate(tasksModelObj.makeModelIndex(groupRow));
            return;
        }
        const idx = isGroup
            ? tasksModelObj.makeModelIndex(groupRow, 0)
            : tasksModelObj.makeModelIndex(groupRow);
        tasksModelObj.requestNewInstance(idx);
    }

    function handleMiddleClick(groupRow, childRow, isGroup, isLauncher, closable) {
        if (isLauncher) {
            openNewInstance(groupRow, false, true);
            return;
        }
        if (middleClickAction === "newInstance") {
            if (childRow >= 0) {
                tasksModelObj.requestNewInstance(tasksModelObj.makeModelIndex(groupRow, childRow));
            } else {
                openNewInstance(groupRow, isGroup, false);
            }
        } else if (middleClickAction === "close" && closable) {
            const idx = childRow >= 0
                ? tasksModelObj.makeModelIndex(groupRow, childRow)
                : tasksModelObj.makeModelIndex(groupRow);
            tasksModelObj.requestClose(idx);
        }
    }

    function togglePin(launcherUrl, currentlyPinned) {
        if (!launcherUrl || launcherUrl.length === 0) {
            return;
        }
        if (currentlyPinned) {
            tasksModelObj.requestRemoveLauncher(launcherUrl);
        } else {
            tasksModelObj.requestAddLauncher(launcherUrl);
        }
        Plasmoid.configuration.launchers = tasksModelObj.launcherList;
    }

    // --- Shared Native Breeze Context Menu ---
    property var menuTarget: ({
        groupRow: -1,
        childRow: -1,
        isLauncher: false,
        isGroup: false,
        hasLauncher: false,
        launcherUrl: "",
        isMinimized: false,
        isKeepAbove: false,
        canNewInstance: false,
        isClosable: false,
        childCount: 0
    })

    function openContextMenu(targetItem, info) {
        root.menuTarget = info;
        taskContextMenu.popup(targetItem, 0, 0);
    }

    PlasmaComponents.Menu {
        id: taskContextMenu

        PlasmaComponents.MenuItem {
            visible: root.menuTarget.isLauncher
            height: visible ? implicitHeight : 0
            text: "Launch"
            icon.name: "system-run"
            onTriggered: {
                if (root.menuTarget.groupRow >= 0) {
                    tasksModelObj.requestActivate(tasksModelObj.makeModelIndex(root.menuTarget.groupRow));
                }
            }
        }

        PlasmaComponents.MenuItem {
            visible: !root.menuTarget.isLauncher && !root.menuTarget.isGroup
            height: visible ? implicitHeight : 0
            text: root.menuTarget.isMinimized ? "Restore" : "Minimize"
            icon.name: "window-minimize"
            onTriggered: {
                const idx = root.menuTarget.childRow >= 0
                    ? tasksModelObj.makeModelIndex(root.menuTarget.groupRow, root.menuTarget.childRow)
                    : tasksModelObj.makeModelIndex(root.menuTarget.groupRow);
                tasksModelObj.requestToggleMinimized(idx);
            }
        }

        PlasmaComponents.MenuItem {
            visible: !root.menuTarget.isLauncher && !root.menuTarget.isGroup
            height: visible ? implicitHeight : 0
            text: "Maximize / Unmaximize"
            icon.name: "window-maximize"
            onTriggered: {
                const idx = root.menuTarget.childRow >= 0
                    ? tasksModelObj.makeModelIndex(root.menuTarget.groupRow, root.menuTarget.childRow)
                    : tasksModelObj.makeModelIndex(root.menuTarget.groupRow);
                tasksModelObj.requestToggleMaximized(idx);
            }
        }

        PlasmaComponents.MenuItem {
            visible: !root.menuTarget.isLauncher && !root.menuTarget.isGroup
            height: visible ? implicitHeight : 0
            text: "Keep Above Others"
            icon.name: "window-keep-above"
            checkable: true
            checked: root.menuTarget.isKeepAbove
            onTriggered: {
                const idx = root.menuTarget.childRow >= 0
                    ? tasksModelObj.makeModelIndex(root.menuTarget.groupRow, root.menuTarget.childRow)
                    : tasksModelObj.makeModelIndex(root.menuTarget.groupRow);
                tasksModelObj.requestToggleKeepAbove(idx);
            }
        }

        PlasmaComponents.MenuSeparator {
            visible: !root.menuTarget.isLauncher && !root.menuTarget.isGroup
            height: visible ? implicitHeight : 0
        }

        PlasmaComponents.MenuItem {
            visible: !root.menuTarget.isLauncher
            height: visible ? implicitHeight : 0
            text: "New Window"
            icon.name: "window-new"
            onTriggered: {
                root.openNewInstance(root.menuTarget.groupRow, root.menuTarget.isGroup, false);
            }
        }

        PlasmaComponents.MenuItem {
            visible: root.menuTarget.launcherUrl.length > 0
            height: visible ? implicitHeight : 0
            text: root.menuTarget.hasLauncher ? "Unpin from Task Manager" : "Pin to Task Manager"
            icon.name: root.menuTarget.hasLauncher ? "window-unpin" : "window-pin"
            onTriggered: root.togglePin(root.menuTarget.launcherUrl, root.menuTarget.hasLauncher)
        }

        PlasmaComponents.MenuSeparator {
            visible: !root.menuTarget.isLauncher && root.menuTarget.isClosable
            height: visible ? implicitHeight : 0
        }

        PlasmaComponents.MenuItem {
            visible: !root.menuTarget.isLauncher && root.menuTarget.isClosable
            height: visible ? implicitHeight : 0
            text: root.menuTarget.isGroup
                ? ("Close All (" + root.menuTarget.childCount + " Windows)")
                : "Close"
            icon.name: "window-close"
            onTriggered: {
                const idx = root.menuTarget.childRow >= 0
                    ? tasksModelObj.makeModelIndex(root.menuTarget.groupRow, root.menuTarget.childRow)
                    : tasksModelObj.makeModelIndex(root.menuTarget.groupRow);
                tasksModelObj.requestClose(idx);
            }
        }

        PlasmaComponents.MenuSeparator {}

        PlasmaComponents.MenuItem {
            text: "Configure Bioshock Tasks…"
            icon.name: "configure"
            onTriggered: {
                const cfgAction = Plasmoid.internalAction("configure");
                if (cfgAction) {
                    cfgAction.trigger();
                }
            }
        }
    }

    // =========================================================================
    // Inline Bottom Bar Representation (owns tooltip scope directly!)
    // =========================================================================
    fullRepresentation: Item {
        id: barContainer

        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumWidth: Kirigami.Units.gridUnit * 4

        property var pendingTooltipTarget: null
        property var pendingTooltipInfo: null

        function applyTooltipNow(targetItem, info) {
            if (!root.showQuickView || !targetItem || !info) {
                return;
            }
            try {
                quickView.groupRow = info.groupRow;
                quickView.childRow = info.childRow;
                quickView.isGroup = info.isGroup;
                quickView.isLauncher = info.isLauncher;
                quickView.mainTitle = info.mainTitle;
                quickView.appName = info.appName;
                quickView.appIcon = info.appIcon;
                quickView.singleWinUuid = info.singleWinUuid;
                quickView.singleDesktopBadge = info.singleDesktopBadge;
                quickView.singleClosable = info.singleClosable;

                const pt = targetItem.mapToItem(barContainer, 0, 0);
                hoverToolTip.x = pt.x;
                hoverToolTip.y = pt.y;
                hoverToolTip.width = targetItem.width;
                hoverToolTip.height = targetItem.height;
                quickView.active = true;
                hoverToolTip.showToolTip();
            } catch (e) {
            }
        }

        function showTooltipFor(targetItem, info) {
            if (!root.showQuickView || !targetItem) {
                return;
            }
            hideTooltipTimer.stop();
            pendingTooltipTarget = targetItem;
            pendingTooltipInfo = info;
            if (quickView.active) {
                showTooltipTimer.stop();
                applyTooltipNow(targetItem, info);
            } else {
                showTooltipTimer.restart();
            }
        }

        function scheduleTooltipHide() {
            showTooltipTimer.stop();
            hideTooltipTimer.restart();
        }

        function hideTooltipNow() {
            showTooltipTimer.stop();
            hideTooltipTimer.stop();
            pendingTooltipTarget = null;
            pendingTooltipInfo = null;
            try {
                quickView.active = false;
                hoverToolTip.hideImmediately();
            } catch (e) {
            }
        }

        Timer {
            id: showTooltipTimer
            interval: 300
            onTriggered: {
                if (barContainer.pendingTooltipTarget && barContainer.pendingTooltipInfo) {
                    barContainer.applyTooltipNow(
                        barContainer.pendingTooltipTarget,
                        barContainer.pendingTooltipInfo
                    );
                }
            }
        }

        Timer {
            id: hideTooltipTimer
            interval: 220
            onTriggered: {
                if (!hoverToolTip.containsMouse && !quickView.popupHovered) {
                    quickView.active = false;
                    hoverToolTip.hideToolTip();
                }
            }
        }

        function recalcSlotWidth() {
            const avail = Math.max(0, barContainer.width - 6);
            let textSlots = 0;
            let fixedW = 0;
            let launchersSeen = 0;
            const totalItems = taskRepeater.count;

            for (let i = 0; i < totalItems; ++i) {
                const item = taskRepeater.itemAt(i);
                if (!item) continue;
                if (item.isLauncher) {
                    launchersSeen += 1;
                }
                textSlots += item.textPillSlots;
                fixedW += item.extraFixedWidth;
            }
            if (totalItems > 1) {
                fixedW += (totalItems - 1) * root.slotSpacing;
            }

            if (root.visibleLauncherCount !== launchersSeen) {
                root.visibleLauncherCount = launchersSeen;
            }

            if (textSlots <= 0) {
                root.effectiveSlotWidth = root.configuredTaskWidth;
                return;
            }

            const remaining = Math.max(0, avail - fixedW);
            const perSlot = Math.floor(remaining / textSlots);
            root.effectiveSlotWidth = Math.max(76, Math.min(root.configuredTaskWidth, perSlot));
        }

        onWidthChanged: recalcSlotWidth()

        Connections {
            target: root
            function onLastActiveGroupKeyChanged() {
                Qt.callLater(barContainer.recalcSlotWidth);
            }
            function onConfiguredTaskWidthChanged() {
                Qt.callLater(barContainer.recalcSlotWidth);
            }
            function onMaxExpandedSlotsChanged() {
                Qt.callLater(barContainer.recalcSlotWidth);
            }
        }

        PlasmaCore.ToolTipArea {
            id: hoverToolTip
            active: root.showQuickView
            interactive: true
            hideOnClick: true
            location: Plasmoid.location
            timeout: -1

            onToolTipVisibleChanged: (visible) => {
                quickView.active = visible;
            }

            mainItem: TaskQuickView {
                id: quickView
                tasksModel: tasksModelObj
                vdInfo: vdInfoObj
                cleanTitleFn: root.cleanTitle
                onRequestHide: barContainer.hideTooltipNow()
                onPopupHoveredChanged: {
                    if (popupHovered) {
                        hideTooltipTimer.stop();
                    } else {
                        barContainer.scheduleTooltipHide();
                    }
                }
            }
        }

        Row {
            id: tasksRow
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: 3
            spacing: root.slotSpacing

            Repeater {
                id: taskRepeater
                model: tasksModelObj

                delegate: TaskGroupSlot {
                    required property int index
                    required property var model

                    rowIndex: index
                    taskData: model
                    rootController: root
                    barController: barContainer

                    onTextPillSlotsChanged: Qt.callLater(barContainer.recalcSlotWidth)
                    onExtraFixedWidthChanged: Qt.callLater(barContainer.recalcSlotWidth)
                    onIsLauncherChanged: Qt.callLater(barContainer.recalcSlotWidth)
                }

                onCountChanged: Qt.callLater(barContainer.recalcSlotWidth)
            }
        }
    }
}
