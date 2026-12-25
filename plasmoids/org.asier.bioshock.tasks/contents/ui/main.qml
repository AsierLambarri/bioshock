import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.private.volume as PlasmaVolume
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    // Inline taskbar widget — never collapses to a popup icon
    preferredRepresentation: fullRepresentation

    // Bypass Plasma panel's top/bottom containment padding so tabs and pinned
    // icons fill the full bar height edge-to-edge, matching vanilla taskmanager.
    Plasmoid.constraintHints: Plasmoid.CanFillArea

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

    function normalizeLauncherKey(url) {
        return String(url || "")
            .trim()
            .toLowerCase()
            .replace(/^applications:/, "")
            .replace(/\?.*$/, "");
    }

    // Returns the exact configured pinned position (0 = Firefox, 1 = Konsole,
    // 2 = Dolphin, 3 = Okular, ...) so SortAlpha on running windows never
    // scrambles the fixed/pinned icons on the left.
    function launcherOrderIndex(launcherUrl, appId, appName) {
        const list = root.parsedLaunchers;
        const normUrl = normalizeLauncherKey(launcherUrl);
        const normId = normalizeLauncherKey(appId);
        const normName = String(appName || "").trim().toLowerCase();

        for (let i = 0; i < list.length; ++i) {
            const entry = normalizeLauncherKey(list[i]);
            if (entry.length === 0) continue;
            const entryNoDesktop = entry.replace(/\.desktop$/, "");
            const entryTail = entryNoDesktop.split(".").pop();

            if (normUrl.length > 0 && (
                normUrl === entry
                || normUrl.endsWith("/" + entry)
                || entry.endsWith("/" + normUrl)
            )) {
                return i;
            }
            if (normId.length > 0 && (
                normId === entry
                || normId === entryNoDesktop
                || normId === entryTail
            )) {
                return i;
            }
            if (normName.length > 0 && entryTail.length > 0 && normName === entryTail) {
                return i;
            }
        }
        return 10000;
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
    readonly property int configuredTaskWidth: Math.max(110, Math.min(280, Plasmoid.configuration.taskWidth || 216))
    readonly property int ungroupedMaxWindows: Math.max(1, Math.min(4, Plasmoid.configuration.ungroupedMaxWindows || 2))
    readonly property int maxExpandedSlots: Math.max(2, Math.min(6, Plasmoid.configuration.maxExpandedSlots || 4))
    readonly property bool keepLastExpanded: Plasmoid.configuration.keepLastExpanded !== false
    readonly property bool stripAppName: Plasmoid.configuration.stripAppName !== false
    readonly property string collapsedIndicator: Plasmoid.configuration.collapsedIndicator || "layers"
    readonly property bool showSegments: collapsedIndicator === "segments" || collapsedIndicator === "both"
    readonly property bool showCountBadge: collapsedIndicator === "badge" || collapsedIndicator === "both"
    readonly property bool showQuickView: Plasmoid.configuration.showQuickView !== false
    readonly property string middleClickAction: Plasmoid.configuration.middleClickAction || "newInstance"
    readonly property bool ctrlClickCloses: Plasmoid.configuration.ctrlClickCloses !== false
    property int barHeight: 44
    readonly property int launcherWidth: Math.max(36, barHeight)
    readonly property int slotSpacing: 2

    // Tracks which app group stays unfolded in the Accordion when focus leaves
    // temporarily (e.g. clicking panel widgets)
    property string lastActiveGroupKey: ""

    // Set of groupKeys (<= ungroupedMaxWindows) selectively accordioned from
    // right-to-left ONLY when the bar would otherwise be crowded.
    property var crowdAccordionedMap: ({})
    property int crowdRevision: 0

    function isGroupCrowdAccordioned(groupKey) {
        const _rev = crowdRevision;
        return Boolean(crowdAccordionedMap && crowdAccordionedMap[groupKey]);
    }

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
            closeTaskOrGroup(groupRow, childRow, closable);
        }
    }

    function closeTaskOrGroup(groupRow, childRow, closable) {
        if (!closable || groupRow < 0) {
            return;
        }
        const idx = childRow >= 0
            ? tasksModelObj.makeModelIndex(groupRow, childRow)
            : tasksModelObj.makeModelIndex(groupRow);
        tasksModelObj.requestClose(idx);
    }

    // Mirror current ordered pinned launchers into ~/.local/state/bioshock/pinned-slots.json
    // so Meta+1..9 global shortcuts immediately track live Pin/Unpin/Configure changes.
    readonly property string slotLauncherScript: "$HOME/.local/share/plasma/plasmoids/org.asier.bioshock.tasks/contents/scripts/launch-pinned-slot.py"

    function shellQuote(val) {
        return "'" + String(val || "").replace(/'/g, "'\\''") + "'";
    }

    function syncPinnedSlotsState() {
        const list = root.parsedLaunchers || [];
        let cmd = "python3 -B \"" + slotLauncherScript + "\" --sync";
        for (let i = 0; i < list.length; ++i) {
            cmd += " " + shellQuote(list[i]);
        }
        pinnedSlotsSyncRunner.disconnectSource(cmd);
        pinnedSlotsSyncRunner.connectSource(cmd);
    }

    Plasma5Support.DataSource {
        id: pinnedSlotsSyncRunner
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName) { disconnectSource(sourceName); }
    }

    onParsedLaunchersChanged: Qt.callLater(root.syncPinnedSlotsState)
    Component.onCompleted: Qt.callLater(root.syncPinnedSlotsState)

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
        keepAboveMenuItem.checked = Boolean(info.isKeepAbove);
        if (taskContextMenu.status === PlasmaExtras.Menu.Open) {
            taskContextMenu.close();
        }
        taskContextMenu.visualParent = targetItem;
        if (Plasmoid.location === PlasmaCore.Types.TopEdge) {
            taskContextMenu.placement = PlasmaExtras.Menu.BottomPosedLeftAlignedPopup;
        } else if (Plasmoid.location === PlasmaCore.Types.LeftEdge) {
            taskContextMenu.placement = PlasmaExtras.Menu.RightPosedTopAlignedPopup;
        } else if (Plasmoid.location === PlasmaCore.Types.RightEdge) {
            taskContextMenu.placement = PlasmaExtras.Menu.LeftPosedTopAlignedPopup;
        } else {
            taskContextMenu.placement = PlasmaExtras.Menu.TopPosedLeftAlignedPopup;
        }
        taskContextMenu.openRelative();
    }

    // Native QMenu (Wayland xdg_popup) so the context menu pops cleanly above
    // the bottom bar instead of being clipped inside the 44px panel surface.
    PlasmaExtras.Menu {
        id: taskContextMenu

        PlasmaExtras.MenuItem {
            visible: root.menuTarget.isLauncher
            text: "Launch"
            icon: "system-run"
            onClicked: {
                if (root.menuTarget.groupRow >= 0) {
                    tasksModelObj.requestActivate(tasksModelObj.makeModelIndex(root.menuTarget.groupRow));
                }
            }
        }

        PlasmaExtras.MenuItem {
            visible: !root.menuTarget.isLauncher && !root.menuTarget.isGroup
            text: root.menuTarget.isMinimized ? "Restore" : "Minimize"
            icon: "window-minimize"
            onClicked: {
                const idx = root.menuTarget.childRow >= 0
                    ? tasksModelObj.makeModelIndex(root.menuTarget.groupRow, root.menuTarget.childRow)
                    : tasksModelObj.makeModelIndex(root.menuTarget.groupRow);
                tasksModelObj.requestToggleMinimized(idx);
            }
        }

        PlasmaExtras.MenuItem {
            visible: !root.menuTarget.isLauncher && !root.menuTarget.isGroup
            text: "Maximize / Unmaximize"
            icon: "window-maximize"
            onClicked: {
                const idx = root.menuTarget.childRow >= 0
                    ? tasksModelObj.makeModelIndex(root.menuTarget.groupRow, root.menuTarget.childRow)
                    : tasksModelObj.makeModelIndex(root.menuTarget.groupRow);
                tasksModelObj.requestToggleMaximized(idx);
            }
        }

        PlasmaExtras.MenuItem {
            id: keepAboveMenuItem
            visible: !root.menuTarget.isLauncher && !root.menuTarget.isGroup
            text: "Keep Above Others"
            icon: "window-keep-above"
            checkable: true
            checked: root.menuTarget.isKeepAbove
            onClicked: {
                const idx = root.menuTarget.childRow >= 0
                    ? tasksModelObj.makeModelIndex(root.menuTarget.groupRow, root.menuTarget.childRow)
                    : tasksModelObj.makeModelIndex(root.menuTarget.groupRow);
                tasksModelObj.requestToggleKeepAbove(idx);
            }
        }

        PlasmaExtras.MenuItem {
            separator: true
            visible: !root.menuTarget.isLauncher && !root.menuTarget.isGroup
        }

        PlasmaExtras.MenuItem {
            visible: !root.menuTarget.isLauncher
            text: "New Window"
            icon: "window-new"
            onClicked: {
                root.openNewInstance(root.menuTarget.groupRow, root.menuTarget.isGroup, false);
            }
        }

        PlasmaExtras.MenuItem {
            visible: root.menuTarget.launcherUrl.length > 0
            text: root.menuTarget.hasLauncher ? "Unpin from Task Manager" : "Pin to Task Manager"
            icon: root.menuTarget.hasLauncher ? "window-unpin" : "window-pin"
            onClicked: root.togglePin(root.menuTarget.launcherUrl, root.menuTarget.hasLauncher)
        }

        PlasmaExtras.MenuItem {
            separator: true
            visible: !root.menuTarget.isLauncher && root.menuTarget.isClosable
        }

        PlasmaExtras.MenuItem {
            visible: !root.menuTarget.isLauncher && root.menuTarget.isClosable
            text: root.menuTarget.isGroup
                ? ("Close All (" + root.menuTarget.childCount + " Windows)")
                : "Close"
            icon: "window-close"
            onClicked: {
                const idx = root.menuTarget.childRow >= 0
                    ? tasksModelObj.makeModelIndex(root.menuTarget.groupRow, root.menuTarget.childRow)
                    : tasksModelObj.makeModelIndex(root.menuTarget.groupRow);
                tasksModelObj.requestClose(idx);
            }
        }

        PlasmaExtras.MenuItem {
            separator: true
        }

        PlasmaExtras.MenuItem {
            text: "Configure Bioshock Tasks…"
            icon: "configure"
            onClicked: {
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
        property var activeTooltipTarget: null
        property bool useTipB: false
        property bool switchingTip: false
        property bool tipVisibleA: false
        property bool tipVisibleB: false

        function syncQuickViewActive() {
            if (!switchingTip && !tipVisibleA && !tipVisibleB) {
                quickView.active = false;
                activeTooltipTarget = null;
            }
        }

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
                const curTip = useTipB ? hoverToolTipB : hoverToolTipA;
                const moved = (targetItem !== activeTooltipTarget)
                    || Math.abs(curTip.x - pt.x) > 1
                    || Math.abs(curTip.width - targetItem.width) > 1;
                if (moved) {
                    useTipB = !useTipB;
                    activeTooltipTarget = targetItem;
                }

                const nextTip = useTipB ? hoverToolTipB : hoverToolTipA;
                const prevTip = useTipB ? hoverToolTipA : hoverToolTipB;
                nextTip.x = pt.x;
                nextTip.y = pt.y;
                nextTip.width = targetItem.width;
                nextTip.height = targetItem.height;

                switchingTip = true;
                quickView.active = true;
                nextTip.showToolTip();
                if (prevTip !== nextTip) {
                    prevTip.width = 0;
                    prevTip.height = 0;
                }
                switchingTip = false;
            } catch (e) {
                switchingTip = false;
            }
        }

        function showTooltipFor(targetItem, info) {
            if (!root.showQuickView || !targetItem) {
                return;
            }
            hideTooltipTimer.stop();
            pendingTooltipTarget = targetItem;
            pendingTooltipInfo = info;
            if (quickView.active || tipVisibleA || tipVisibleB) {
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
            activeTooltipTarget = null;
            try {
                quickView.active = false;
                hoverToolTipA.hideImmediately();
                hoverToolTipB.hideImmediately();
                hoverToolTipA.width = 0;
                hoverToolTipA.height = 0;
                hoverToolTipB.width = 0;
                hoverToolTipB.height = 0;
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
                if (!quickView.popupHovered && !hoverToolTipA.containsMouse && !hoverToolTipB.containsMouse) {
                    barContainer.activeTooltipTarget = null;
                    quickView.active = false;
                    hoverToolTipA.hideToolTip();
                    hoverToolTipB.hideToolTip();
                    hoverToolTipA.width = 0;
                    hoverToolTipA.height = 0;
                    hoverToolTipB.width = 0;
                    hoverToolTipB.height = 0;
                }
            }
        }

        function layoutTasks() {
            const launchers = [];
            const windows = [];
            const totalItems = taskRepeater.count;

            for (let i = 0; i < totalItems; ++i) {
                const item = taskRepeater.itemAt(i);
                if (!item) continue;
                if (item.isLauncher) {
                    launchers.push({
                        item: item,
                        rank: root.launcherOrderIndex(item.launcherUrl, item.appId, item.appName),
                        row: i
                    });
                } else {
                    windows.push({ item: item, row: i });
                }
            }

            // Preserve exact pinned launcher order (Firefox, Konsole, Dolphin, Okular, ...)
            // while opened windows remain sorted alphabetically by TasksModel.SortAlpha.
            launchers.sort((a, b) => (a.rank !== b.rank) ? (a.rank - b.rank) : (a.row - b.row));

            let cursorX = 0;
            for (let l = 0; l < launchers.length; ++l) {
                const it = launchers[l].item;
                it.x = cursorX;
                cursorX += it.width + root.slotSpacing;
            }
            for (let w = 0; w < windows.length; ++w) {
                const it = windows[w].item;
                it.x = cursorX;
                cursorX += it.width + root.slotSpacing;
            }
        }

        function recalcSlotWidth() {
            const avail = Math.max(0, barContainer.width - 6);
            const totalItems = taskRepeater.count;
            let launchersSeen = 0;
            const windows = [];

            for (let i = 0; i < totalItems; ++i) {
                const item = taskRepeater.itemAt(i);
                if (!item) continue;
                if (item.isLauncher) {
                    launchersSeen += 1;
                } else {
                    windows.push(item);
                }
            }

            if (root.visibleLauncherCount !== launchersSeen) {
                root.visibleLauncherCount = launchersSeen;
            }

            // Wait until panel geometry is initialized so width===0 never falsely crowds apps
            if (avail <= 0) {
                root.effectiveSlotWidth = root.configuredTaskWidth;
                layoutTasks();
                return;
            }

            const slotW = root.configuredTaskWidth;
            const gap = root.slotSpacing;
            const isGroupDeployed = (it) => (
                it.isActive
                || (root.keepLastExpanded && root.lastActiveGroupKey === it.groupKey)
            );

            // 1. Compute natural width when apps with <= ungroupedMaxWindows stay
            //    un-accordioned (separate tabs) and apps with > ungroupedMaxWindows
            //    use Accordion (folded unless active/deployed).
            let naturalW = launchersSeen * root.launcherWidth;
            if (totalItems > 1) {
                naturalW += (totalItems - 1) * gap;
            }
            for (let w = 0; w < windows.length; ++w) {
                const it = windows[w];
                if (!it.isGroup) {
                    naturalW += slotW;
                } else if (it.childCount > root.ungroupedMaxWindows) {
                    if (isGroupDeployed(it)) {
                        const vis = Math.min(it.childCount, root.maxExpandedSlots);
                        naturalW += (vis * slotW) + 2 + (it.childCount > root.maxExpandedSlots ? 28 : 0);
                    } else {
                        naturalW += slotW + (Math.min(3, it.childCount) - 1) * 5;
                    }
                } else {
                    naturalW += (it.childCount * slotW) + Math.max(0, it.childCount - 1) * gap;
                }
            }

            // 2. If crowded (naturalW > avail), selectively accordion multi-window apps
            //    (<= ungroupedMaxWindows) from RIGHT TO LEFT — ONLY as many as needed!
            const nextCrowd = {};
            if (naturalW > avail) {
                // Pass 1: fold rightmost inactive multi-window apps first
                for (let r = windows.length - 1; r >= 0 && naturalW > avail; --r) {
                    const it = windows[r];
                    if (!it.isGroup || it.childCount > root.ungroupedMaxWindows) {
                        continue;
                    }
                    if (isGroupDeployed(it)) {
                        continue;
                    }
                    nextCrowd[it.groupKey] = true;
                    const beforeW = (it.childCount * slotW) + Math.max(0, it.childCount - 1) * gap;
                    const afterW = slotW + (Math.min(3, it.childCount) - 1) * 5;
                    naturalW -= (beforeW - afterW);
                }
                // Pass 2: if still crowded even after folding all inactive apps, mark the
                // active 2-window app as accordioned too (it stays deployed while focused
                // and folds immediately when switching away).
                if (naturalW > avail) {
                    for (let r2 = windows.length - 1; r2 >= 0; --r2) {
                        const it2 = windows[r2];
                        if (it2.isGroup && it2.childCount <= root.ungroupedMaxWindows && !nextCrowd[it2.groupKey]) {
                            nextCrowd[it2.groupKey] = true;
                        }
                    }
                }
            }

            // Only bump crowdRevision when the set of crowd-accordioned keys changed
            const prevKeys = Object.keys(root.crowdAccordionedMap || {}).sort().join("|");
            const nextKeys = Object.keys(nextCrowd).sort().join("|");
            if (prevKeys !== nextKeys) {
                root.crowdAccordionedMap = nextCrowd;
                root.crowdRevision += 1;
            }

            // 3. Compute exact effectiveSlotWidth directly from the resolved layout state
            let textSlots = 0;
            let fixedW = launchersSeen * root.launcherWidth;
            if (totalItems > 1) {
                fixedW += (totalItems - 1) * gap;
            }
            for (let k = 0; k < windows.length; ++k) {
                const it = windows[k];
                if (!it.isGroup) {
                    textSlots += 1;
                } else {
                    const accordioned = (it.childCount > root.ungroupedMaxWindows) || Boolean(nextCrowd[it.groupKey]);
                    const deployed = accordioned && isGroupDeployed(it);
                    if (!accordioned) {
                        textSlots += it.childCount;
                        fixedW += Math.max(0, it.childCount - 1) * gap;
                    } else if (deployed) {
                        const vis = Math.min(it.childCount, root.maxExpandedSlots);
                        textSlots += vis;
                        fixedW += 2 + (it.childCount > root.maxExpandedSlots ? 28 : 0);
                    } else {
                        textSlots += 1;
                        fixedW += (Math.min(3, it.childCount) - 1) * 5;
                    }
                }
            }

            if (textSlots <= 0) {
                root.effectiveSlotWidth = root.configuredTaskWidth;
                layoutTasks();
                return;
            }

            const remaining = Math.max(0, avail - fixedW);
            const perSlot = Math.floor(remaining / textSlots);
            root.effectiveSlotWidth = Math.max(76, Math.min(root.configuredTaskWidth, perSlot));
            layoutTasks();
        }

        onWidthChanged: recalcSlotWidth()
        onHeightChanged: {
            const h = Math.round(height);
            if (h > 0 && root.barHeight !== h) {
                root.barHeight = h;
                Qt.callLater(recalcSlotWidth);
            }
        }
        Component.onCompleted: {
            const h = Math.round(height);
            if (h > 0) {
                root.barHeight = h;
            }
            Qt.callLater(recalcSlotWidth);
        }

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
            function onUngroupedMaxWindowsChanged() {
                Qt.callLater(barContainer.recalcSlotWidth);
            }
            function onParsedLaunchersChanged() {
                Qt.callLater(barContainer.layoutTasks);
            }
        }

        // Shared quickview content mounted into alternating ToolTipAreas (A/B)
        // so libplasma's ToolTipDialog sees a new visualParent and smoothly glides
        // directly above each newly-hovered window tab. Kept inside a hidden Item
        // (while quickView.visible stays true) so it never paints on the bar before
        // ToolTipDialog reparents it into the popup window.
        Item {
            visible: false

            TaskQuickView {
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

        PlasmaCore.ToolTipArea {
            id: hoverToolTipA
            active: root.showQuickView
            interactive: true
            hideOnClick: true
            location: Plasmoid.location
            timeout: -1
            mainItem: quickView

            onToolTipVisibleChanged: (visible) => {
                barContainer.tipVisibleA = visible;
                barContainer.syncQuickViewActive();
            }
        }

        PlasmaCore.ToolTipArea {
            id: hoverToolTipB
            active: root.showQuickView
            interactive: true
            hideOnClick: true
            location: Plasmoid.location
            timeout: -1
            mainItem: quickView

            onToolTipVisibleChanged: (visible) => {
                barContainer.tipVisibleB = visible;
                barContainer.syncQuickViewActive();
            }
        }

        Item {
            id: tasksRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: 3
            clip: true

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
                    y: 0

                    onTextPillSlotsChanged: Qt.callLater(barContainer.recalcSlotWidth)
                    onExtraFixedWidthChanged: Qt.callLater(barContainer.recalcSlotWidth)
                    onIsLauncherChanged: Qt.callLater(barContainer.recalcSlotWidth)
                    onChildCountChanged: Qt.callLater(barContainer.recalcSlotWidth)
                    onIsActiveChanged: Qt.callLater(barContainer.recalcSlotWidth)
                    onLauncherUrlChanged: Qt.callLater(barContainer.layoutTasks)
                    onRowIndexChanged: Qt.callLater(barContainer.layoutTasks)
                    onWidthChanged: barContainer.layoutTasks()
                }

                onCountChanged: Qt.callLater(barContainer.recalcSlotWidth)
                onItemAdded: {
                    barContainer.layoutTasks();
                    Qt.callLater(barContainer.recalcSlotWidth);
                }
                onItemRemoved: {
                    barContainer.layoutTasks();
                    Qt.callLater(barContainer.recalcSlotWidth);
                }
            }
        }
    }
}
