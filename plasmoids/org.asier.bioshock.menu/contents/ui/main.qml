import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.private.kicker as Kicker
import org.kde.plasma.private.sessions as Sessions
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.taskmanager as TaskManager

// Bioshock Application Menu (Concept 1 — Classic Slim Kicker + Footer Bar)
//   - Panel button uses Plasma's native DefaultCompactRepresentation (exact stock
//     Fedora icon + automatic top thick Plasma-blue active indicator when clicked).
//   - Slim single-column Fedora-KDE Breeze popup with live frecency-boosted KRunner
//     search, cascading Application categories, Favorites + auto-learned Frequent
//     suggestions, cascading Places flyout, and 5-icon Session & Power footer bar.
PlasmoidItem {
    id: root

    // Stock Fedora panel button via DefaultCompactRepresentation — zero custom
    // bar chrome so org.kde.panel draws the native top thick active line on click.
    Plasmoid.icon: Plasmoid.configuration.icon || "start-here"
    switchWidth: Kirigami.Units.gridUnit * 10
    switchHeight: Kirigami.Units.gridUnit * 10
    preferredRepresentation: compactRepresentation
    activationTogglesExpanded: true
    hideOnWindowDeactivate: !subMenu.visible

    toolTipMainText: "Applications"
    toolTipSubText: "Launch applications, browse Places, or manage your session"

    readonly property bool activeLearningEnabled: Plasmoid.configuration.activeLearning !== false
    readonly property int maxFrequentSuggestions: Math.max(0, Math.min(8, Plasmoid.configuration.frequentCount !== undefined ? Plasmoid.configuration.frequentCount : 5))

    // --- Native KDE Application Tree & Favorites ---
    Kicker.RootModel {
        id: rootModel
        autoPopulate: true
        appletInterface: root
        flat: false
        sorted: true
        showSeparators: false
        showTopLevelItems: false
        showAllApps: Plasmoid.configuration.showAllApps === true
        showAllAppsCategorized: false
        showRecentApps: false
        showRecentDocs: false
        showRecentFolders: false
        showPowerSession: false
        showFavoritesPlaceholder: false
        showRootSeparator: false

        Component.onCompleted: {
            if (favoritesModel) {
                favoritesModel.initForClient("org.kde.plasma.kicker.favorites.instance-" + Plasmoid.id);
                if (!Plasmoid.configuration.favoritesPortedToKAstats) {
                    if (favoritesModel.count < 1 && Plasmoid.configuration.favoriteApps) {
                        favoritesModel.portOldFavorites(Plasmoid.configuration.favoriteApps);
                    }
                    Plasmoid.configuration.favoritesPortedToKAstats = true;
                }
            }
        }
    }

    // --- Flat Installed App Catalog (for instant icon/name lookup & native launch) ---
    Kicker.AppsModel {
        id: flatAppsModel
        appletInterface: root
        autoPopulate: true
        flat: true
        sorted: true
        showSeparators: false
    }

    Instantiator {
        id: flatAppsSnap
        model: flatAppsModel
        delegate: QtObject {
            required property int index
            required property var model
            readonly property string display: String(model.display ?? "")
            readonly property string description: String(model.description ?? "")
            readonly property var decoration: model.decoration ?? "application-x-executable"
            readonly property string favId: String(model.favoriteId ?? "")
            readonly property string appKey: root.normalizeAppKey(favId, display)
        }
    }

    // --- Native KDE KActivitiesStats Popular Apps (hybrid frecency seed!) ---
    Kicker.RecentUsageModel {
        id: popularModel
        shownItems: Kicker.RecentUsageModel.OnlyApps
        ordering: Kicker.RecentUsageModel.Popular
    }

    Instantiator {
        id: popularSnap
        model: popularModel
        delegate: QtObject {
            required property int index
            required property var model
            readonly property string display: String(model.display ?? "")
            readonly property string description: String(model.description ?? "")
            readonly property var decoration: model.decoration ?? "application-x-executable"
            readonly property string favId: String(model.favoriteId ?? "")
            readonly property string appKey: root.normalizeAppKey(favId, display)
        }
    }

    // --- Native KDE Places & Mounted Storage (Dolphin / KFilePlacesModel) ---
    Kicker.ComputerModel {
        id: computerModel
        appletInterface: root
        systemApplications: []
    }

    // --- Live KRunner Search ---
    Kicker.RunnerModel {
        id: runnerModel
        appletInterface: root
        favoritesModel: rootModel.favoritesModel
        mergeResults: true
        runners: [
            "krunner_services",
            "krunner_systemsettings",
            "krunner_placesrunner",
            "calculator",
            "krunner_shell"
        ]
    }

    // --- Native Session & Power Controls ---
    Sessions.SessionManagement {
        id: sessionMgmt
    }

    // =========================================================================
    // Active Learning Engine (Hybrid: KDE Popular seed + local decaying frecency
    // & query-prefix affinity + passive window-open observation; 0 background daemon)
    // =========================================================================
    readonly property string frecencyScript: "$HOME/.local/share/plasma/plasmoids/org.asier.bioshock.menu/contents/scripts/frecency.py"
    property var frecencyApps: ({})
    property var frecencyPrefixes: ({})
    property int frecencyRevision: 0
    property bool passiveObserverArmed: false
    property var passiveSeenWindowIds: ({})
    property var passiveLastRecordedMs: ({})

    function shellQuote(val) {
        return "'" + String(val || "").replace(/'/g, "'\\''") + "'";
    }

    function normalizeAppKey(rawId, fallbackTitle) {
        let s = String(rawId || "").trim().toLowerCase();
        if (s.length === 0) {
            s = String(fallbackTitle || "").trim().toLowerCase();
        }
        s = s.replace(/^applications:/, "").replace(/^file:\/\//, "").replace(/\?.*$/, "");
        if (s.indexOf("/") !== -1) {
            const parts = s.split("/");
            s = parts[parts.length - 1];
        }
        return s;
    }

    function canonicalizeAppKey(rawId, fallbackTitle, onlyIfInstalled) {
        const norm = normalizeAppKey(rawId, fallbackTitle);
        if (norm.length === 0) {
            return "";
        }
        const normNoDesktop = norm.replace(/\.desktop$/, "");
        const normLowerTitle = String(fallbackTitle || "").trim().toLowerCase();

        for (let i = 0; i < flatAppsSnap.count; ++i) {
            const obj = flatAppsSnap.objectAt(i);
            if (!obj) continue;
            const k = obj.appKey;
            const kNoDesktop = k.replace(/\.desktop$/, "");
            if (k === norm || kNoDesktop === normNoDesktop) {
                return k;
            }
            if (normLowerTitle.length > 0 && obj.display.toLowerCase() === normLowerTitle) {
                return k;
            }
        }
        return onlyIfInstalled ? "" : norm;
    }

    function loadFrecencyStore() {
        if (!activeLearningEnabled) {
            return;
        }
        const cmd = "python3 \"" + frecencyScript + "\" load";
        frecencyRunner.disconnectSource(cmd);
        frecencyRunner.connectSource(cmd);
    }

    function recordAppLaunch(rawAppKey, queryText, weight) {
        if (!activeLearningEnabled) {
            return;
        }
        const key = canonicalizeAppKey(rawAppKey, "", false);
        if (key.length === 0) {
            return;
        }
        passiveLastRecordedMs[key] = Date.now();
        const q = String(queryText || "").trim().toLowerCase();
        const w = (typeof weight === "number" && !isNaN(weight)) ? weight : 1.0;

        // Optimistically update in-memory maps immediately for instant responsiveness
        const nextApps = Object.assign({}, frecencyApps);
        nextApps[key] = (Number(nextApps[key]) || 0) + w;
        frecencyApps = nextApps;
        frecencyRevision += 1;

        const cmd = "python3 \"" + frecencyScript + "\" record "
            + shellQuote(key) + " "
            + shellQuote(q) + " "
            + shellQuote(String(w));
        frecencyRunner.disconnectSource(cmd);
        frecencyRunner.connectSource(cmd);
    }

    Plasma5Support.DataSource {
        id: frecencyRunner
        engine: "executable"
        connectedSources: []

        onNewData: function(sourceName, data) {
            disconnectSource(sourceName);
            const stdout = (data["stdout"] || "").trim();
            if (!stdout) {
                return;
            }
            try {
                const parsed = JSON.parse(stdout);
                if (parsed && parsed.ok) {
                    root.frecencyApps = parsed.apps || {};
                    root.frecencyPrefixes = parsed.prefixes || {};
                    root.frecencyRevision += 1;
                }
            } catch (e) {
            }
        }
    }

    // Passive window-open observer: gently trains global frecency even for apps
    // launched from Konsole or keyboard shortcuts (0 polling, 0 extra daemon).
    TaskManager.TasksModel {
        id: passiveTasksModel
        filterByVirtualDesktop: false
        filterByActivity: true
        filterHidden: true
        filterMinimized: false
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortDisabled
    }

    Instantiator {
        id: passiveWindowWatcher
        model: root.activeLearningEnabled ? passiveTasksModel : null
        delegate: QtObject {
            required property var model
            readonly property bool isWin: Boolean(model.IsWindow)
            readonly property string winKey: {
                const wins = model.WinIdList;
                if (wins && wins.length > 0) return String(wins[0]);
                return "";
            }
            readonly property string rawAppKey: String(model.LauncherUrlWithoutIcon ?? model.AppId ?? model.AppName ?? "")
            readonly property string appTitle: String(model.AppName ?? "")

            Component.onCompleted: {
                if (!isWin || winKey.length === 0) {
                    return;
                }
                if (!root.passiveObserverArmed) {
                    root.passiveSeenWindowIds[winKey] = true;
                    return;
                }
                if (root.passiveSeenWindowIds[winKey]) {
                    return;
                }
                root.passiveSeenWindowIds[winKey] = true;
                const canon = root.canonicalizeAppKey(rawAppKey, appTitle, true);
                if (canon.length === 0) {
                    return;
                }
                const nowMs = Date.now();
                const lastMs = Number(root.passiveLastRecordedMs[canon] || 0);
                // Debounce 30s per app so opening multiple tabs doesn't over-weight
                if (nowMs - lastMs >= 30000) {
                    root.passiveLastRecordedMs[canon] = nowMs;
                    root.recordAppLaunch(canon, "", 0.5);
                }
            }
        }
    }

    Timer {
        id: armPassiveObserverTimer
        interval: 3000
        running: true
        repeat: false
        onTriggered: root.passiveObserverArmed = true
    }

    function buildFrequentSuggestions() {
        if (!activeLearningEnabled || maxFrequentSuggestions <= 0) {
            return [];
        }
        const favs = rootModel.favoritesModel;
        const isAlreadyPinned = (favId) => {
            if (!favs || !favId || favId.length === 0) {
                return false;
            }
            try {
                return Boolean(favs.isFavorite(favId));
            } catch (e) {
                return false;
            }
        };

        // Index installed apps by normalized key for instant lookup
        const flatByKey = {};
        for (let i = 0; i < flatAppsSnap.count; ++i) {
            const app = flatAppsSnap.objectAt(i);
            if (!app || !app.appKey) continue;
            flatByKey[app.appKey] = {
                display: app.display,
                description: app.description,
                decoration: app.decoration,
                favId: app.favId,
                appKey: app.appKey,
                sourceType: "flat",
                sourceRow: app.index
            };
        }

        const candidates = {};

        // 1. Seed gently from KDE's native KActivitiesStats Popular model (works on day 1!)
        for (let p = 0; p < popularSnap.count; ++p) {
            const pop = popularSnap.objectAt(p);
            if (!pop || !pop.appKey || pop.display.length === 0) continue;
            const resolved = flatByKey[pop.appKey];
            const entry = resolved ? Object.assign({}, resolved) : {
                display: pop.display,
                description: pop.description,
                decoration: pop.decoration,
                favId: pop.favId,
                appKey: pop.appKey,
                sourceType: "popular",
                sourceRow: pop.index
            };
            const kdeSeedScore = 0.85 * Math.pow(0.82, p);
            candidates[entry.appKey] = { entry: entry, score: kdeSeedScore };
        }

        // 2. Blend with our decaying local frecency store
        const localMap = frecencyApps || {};
        const localKeys = Object.keys(localMap);
        for (let l = 0; l < localKeys.length; ++l) {
            const k = localKeys[l];
            const sc = Number(localMap[k]) || 0;
            if (sc <= 0) continue;
            const resolved = flatByKey[k];
            if (!resolved) continue;
            if (candidates[k]) {
                candidates[k].score += sc;
            } else {
                candidates[k] = { entry: Object.assign({}, resolved), score: sc };
            }
        }

        // 3. Exclude already-pinned Favorites & sort descending by score
        const list = [];
        const candKeys = Object.keys(candidates);
        for (let c = 0; c < candKeys.length; ++c) {
            const item = candidates[candKeys[c]];
            if (isAlreadyPinned(item.entry.favId)) {
                continue;
            }
            list.push(item);
        }
        list.sort((a, b) => b.score - a.score);

        const out = [];
        const lim = Math.min(maxFrequentSuggestions, list.length);
        for (let r = 0; r < lim; ++r) {
            out.push(list[r].entry);
        }
        return out;
    }

    function launchFrequentEntry(entry) {
        if (!entry) {
            return;
        }
        recordAppLaunch(entry.appKey || entry.favId || entry.display, "", 1.0);
        if (entry.sourceType === "flat" && entry.sourceRow >= 0) {
            flatAppsModel.trigger(entry.sourceRow, "", null);
        } else if (entry.sourceType === "popular" && entry.sourceRow >= 0) {
            popularModel.trigger(entry.sourceRow, "", null);
        }
        closeAll();
    }

    function searchBoostForMatch(queryStr, rawFavId, matchTitle) {
        if (!activeLearningEnabled) {
            return 0;
        }
        const key = canonicalizeAppKey(rawFavId, matchTitle);
        if (key.length === 0) {
            return 0;
        }
        let boost = 0;

        // Global frecency boost (logarithmic so it enhances without overpowering exact matches)
        const appSc = Number(frecencyApps[key]) || 0;
        if (appSc > 0) {
            boost += Math.log(1.0 + appSc) * 6.0;
        }

        // Query-prefix affinity boost (strong: typing "co" -> VS Code jumps straight to #1!)
        const q = String(queryStr || "").trim().toLowerCase().replace(/\s+/g, " ");
        if (q.length > 0 && frecencyPrefixes) {
            const maxLen = Math.min(q.length, 8);
            for (let len = maxLen; len >= 1; --len) {
                const pfx = q.slice(0, len);
                const bucket = frecencyPrefixes[pfx];
                if (bucket && bucket[key]) {
                    const pfxSc = Number(bucket[key]) || 0;
                    if (pfxSc > 0) {
                        const lengthRatio = len / maxLen;
                        boost += Math.log(1.0 + pfxSc) * 20.0 * lengthRatio;
                        break;
                    }
                }
            }
        }
        return boost;
    }

    Component.onCompleted: loadFrecencyStore()

    // --- Cascading Fedora-KDE Breeze Flyout Submenu ---
    readonly property int categoryHoverDelayMs: 80
    readonly property int placesHoverDelayMs: Math.round(categoryHoverDelayMs * 1.5)

    property int activeCategoryRow: -1     // >= 0 for rootModel row, -2 for Places, -1 for none
    property var pendingSubAnchor: null
    property var pendingSubModel: null
    property string pendingSubTitle: ""
    property bool pendingSubPlaces: false
    property bool pendingSubFavorites: false
    property int pendingSubKey: -1

    SubMenuDialog {
        id: subMenu
        rootModelRef: rootModel
        widthUnits: Plasmoid.configuration.submenuWidthUnits || 14

        onAppLaunched: (appKey) => {
            root.recordAppLaunch(appKey, "", 1.0);
        }
        onFrequentItemClicked: (entry) => {
            root.launchFrequentEntry(entry);
        }
        onItemLaunched: {
            root.closeAll();
        }
        onHoveredStateChanged: (isHovered) => {
            if (isHovered) {
                closeSubTimer.stop();
            } else {
                closeSubTimer.restart();
            }
        }
        onWindowActiveStateChanged: (isActive) => {
            if (!isActive) {
                deactivateCheckTimer.restart();
            }
        }
    }

    Timer {
        id: openSubTimer
        interval: root.categoryHoverDelayMs
        onTriggered: {
            if (!root.expanded || !root.pendingSubAnchor || !root.pendingSubModel) {
                return;
            }
            root.activeCategoryRow = root.pendingSubKey;
            subMenu.frequentItems = root.pendingSubFavorites ? root.buildFrequentSuggestions() : [];
            subMenu.openWith(
                root.pendingSubAnchor,
                root.pendingSubModel,
                root.pendingSubTitle,
                root.pendingSubPlaces,
                root.pendingSubFavorites
            );
        }
    }

    Timer {
        id: closeSubTimer
        interval: 260
        onTriggered: {
            if (!subMenu.hovered && !root.mainListHovered) {
                root.closeSubMenuOnly();
            }
        }
    }

    // Because hideOnWindowDeactivate is relaxed while the cascading SubMenu window
    // is open, cleanly dismiss BOTH popups if neither window remains active.
    Timer {
        id: deactivateCheckTimer
        interval: 120
        onTriggered: {
            if (!root.expanded) {
                return;
            }
            const mainActive = root.mainPopupWindow ? root.mainPopupWindow.active : false;
            if (!mainActive && !subMenu.active && !subMenu.hovered) {
                root.closeAll();
            }
        }
    }

    property bool mainListHovered: false
    property var mainPopupWindow: null

    function scheduleOpenSubMenu(anchorItem, targetModel, titleText, isPlaces, isFavorites, rowKey) {
        closeSubTimer.stop();
        pendingSubAnchor = anchorItem;
        pendingSubModel = targetModel;
        pendingSubTitle = titleText;
        pendingSubPlaces = isPlaces;
        pendingSubFavorites = isFavorites;
        pendingSubKey = rowKey;
        if (isPlaces) {
            // Places requires 1.5x hover time (even if a category flyout was open)
            // so moving down toward the footer buttons never flashes Places accidentally.
            openSubTimer.interval = placesHoverDelayMs;
            openSubTimer.restart();
        } else if (subMenu.visible) {
            openSubTimer.stop();
            activeCategoryRow = rowKey;
            subMenu.frequentItems = isFavorites ? buildFrequentSuggestions() : [];
            subMenu.openWith(anchorItem, targetModel, titleText, isPlaces, isFavorites);
        } else {
            openSubTimer.interval = categoryHoverDelayMs;
            openSubTimer.restart();
        }
    }

    function openSubMenuNow(anchorItem, targetModel, titleText, isPlaces, isFavorites, rowKey) {
        openSubTimer.stop();
        closeSubTimer.stop();
        activeCategoryRow = rowKey;
        subMenu.frequentItems = isFavorites ? buildFrequentSuggestions() : [];
        subMenu.openWith(anchorItem, targetModel, titleText, isPlaces, isFavorites);
    }

    function closeSubMenuOnly() {
        openSubTimer.stop();
        closeSubTimer.stop();
        pendingSubAnchor = null;
        pendingSubModel = null;
        activeCategoryRow = -1;
        subMenu.resetAndClose();
    }

    function closeAll() {
        closeSubMenuOnly();
        root.expanded = false;
    }

    onExpandedChanged: {
        if (expanded) {
            loadFrecencyStore();
        } else {
            closeSubMenuOnly();
        }
    }

    // =========================================================================
    // Slim Fedora-KDE Breeze Popup Menu (Concept 1 — Kicker + Footer Bar)
    // =========================================================================
    fullRepresentation: PlasmaExtras.Representation {
        id: fullRoot
        collapseMarginsHint: true

        readonly property int menuUnits: Math.max(12, Math.min(18, Plasmoid.configuration.menuWidthUnits || 14))
        readonly property bool searching: searchField.text.trim().length > 0
        readonly property var mergedSearchModel: (searching && runnerModel.count > 0)
            ? runnerModel.modelForRow(0)
            : null
        property var rankedSearchMatches: []

        readonly property int rowHeight: Math.round(Kirigami.Units.gridUnit * 1.85)
        readonly property int maxBodyHeight: Math.round(Kirigami.Units.gridUnit * 24)
        readonly property int naturalCatHeight: Math.max(rowHeight * 4, categoryList.contentHeight)
        readonly property int placesHeight: (Plasmoid.configuration.showPlaces !== false)
            ? (rowHeight + Kirigami.Units.smallSpacing * 2 + 1)
            : 0

        Layout.minimumWidth: Math.round(Kirigami.Units.gridUnit * menuUnits)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.minimumHeight: (header ? header.implicitHeight : 0)
            + (footer ? footer.implicitHeight : 0)
            + Math.min(maxBodyHeight, (searching ? Math.max(rowHeight * 6, searchList.contentHeight) : naturalCatHeight) + placesHeight)
            + Kirigami.Units.smallSpacing * 2
        Layout.preferredHeight: Layout.minimumHeight

        // Snapshot live KRunner matches via Instantiator & re-rank with frecency + prefix affinity
        Instantiator {
            id: searchMatchSnap
            model: fullRoot.mergedSearchModel
            delegate: QtObject {
                required property int index
                required property var model
                readonly property string display: String(model.display ?? "")
                readonly property string description: String(model.description ?? "")
                readonly property var decoration: model.decoration ?? "system-run"
                readonly property string favId: String(model.favoriteId ?? "")
            }
            onObjectAdded: rankSearchTimer.restart()
            onObjectRemoved: rankSearchTimer.restart()
        }

        Timer {
            id: rankSearchTimer
            interval: 20
            repeat: false
            onTriggered: fullRoot.rebuildRankedSearchMatches()
        }

        function rebuildRankedSearchMatches() {
            const q = searchField.text.trim().toLowerCase();
            if (!fullRoot.searching || !fullRoot.mergedSearchModel || searchMatchSnap.count <= 0) {
                rankedSearchMatches = [];
                return;
            }
            const items = [];
            for (let i = 0; i < searchMatchSnap.count; ++i) {
                const obj = searchMatchSnap.objectAt(i);
                if (!obj || obj.display.length === 0) continue;
                const baseScore = Math.max(0, 100 - i * 4);
                const startsBonus = obj.display.toLowerCase().startsWith(q) ? 12.0 : 0.0;
                const matchedAppKey = obj.favId.length > 0
                    ? root.canonicalizeAppKey(obj.favId, obj.display, false)
                    : root.canonicalizeAppKey("", obj.display, true);
                const learnBoost = matchedAppKey.length > 0
                    ? root.searchBoostForMatch(q, matchedAppKey, obj.display)
                    : 0;
                items.push({
                    origRow: obj.index,
                    display: obj.display,
                    description: obj.description,
                    decoration: obj.decoration,
                    favId: obj.favId,
                    appKey: matchedAppKey,
                    score: baseScore + startsBonus + learnBoost
                });
            }
            items.sort((a, b) => (b.score !== a.score) ? (b.score - a.score) : (a.origRow - b.origRow));
            rankedSearchMatches = items;
            if (searchList.currentIndex < 0 || searchList.currentIndex >= items.length) {
                searchList.currentIndex = 0;
            }
        }

        onMergedSearchModelChanged: rankSearchTimer.restart()

        Connections {
            target: runnerModel
            function onQueryFinished() {
                rankSearchTimer.restart();
            }
            function onAnyRunnerFinished() {
                rankSearchTimer.restart();
            }
        }

        // Track host popup window activation so clicking outside closes both main & submenu
        readonly property var hostWindow: Window.window
        onHostWindowChanged: root.mainPopupWindow = hostWindow

        Connections {
            target: fullRoot.hostWindow
            function onActiveChanged() {
                if (fullRoot.hostWindow && !fullRoot.hostWindow.active && subMenu.visible) {
                    deactivateCheckTimer.restart();
                }
            }
        }

        Connections {
            target: root
            function onExpandedChanged() {
                if (root.expanded) {
                    searchField.text = "";
                    fullRoot.rankedSearchMatches = [];
                    searchList.currentIndex = 0;
                    Qt.callLater(() => searchField.forceActiveFocus());
                } else {
                    searchField.text = "";
                    fullRoot.rankedSearchMatches = [];
                }
            }
            function onFrecencyRevisionChanged() {
                if (fullRoot.searching) {
                    rankSearchTimer.restart();
                }
                if (subMenu.visible && subMenu.isFavoritesMode) {
                    subMenu.frequentItems = root.buildFrequentSuggestions();
                }
            }
        }

        // --- Header: Compact Breeze Search Field ---
        header: PlasmaExtras.PlasmoidHeading {
            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing

                PlasmaExtras.SearchField {
                    id: searchField
                    Layout.fillWidth: true
                    placeholderText: "Search applications…"
                    focus: true

                    onTextChanged: {
                        const q = text.trim();
                        runnerModel.query = q;
                        if (q.length > 0) {
                            root.closeSubMenuOnly();
                            searchList.currentIndex = 0;
                            rankSearchTimer.restart();
                        } else {
                            fullRoot.rankedSearchMatches = [];
                        }
                    }

                    Keys.onEscapePressed: {
                        if (text.length > 0) {
                            text = "";
                        } else {
                            root.closeAll();
                        }
                    }

                    Keys.onDownPressed: {
                        if (fullRoot.searching && searchList.count > 0) {
                            searchList.currentIndex = Math.min(searchList.count - 1, searchList.currentIndex + 1);
                        }
                    }

                    Keys.onUpPressed: {
                        if (fullRoot.searching && searchList.count > 0) {
                            searchList.currentIndex = Math.max(0, searchList.currentIndex - 1);
                        }
                    }

                    Keys.onReturnPressed: {
                        if (fullRoot.searching && fullRoot.mergedSearchModel && fullRoot.rankedSearchMatches.length > 0) {
                            const idx = Math.max(0, Math.min(fullRoot.rankedSearchMatches.length - 1, searchList.currentIndex));
                            const chosen = fullRoot.rankedSearchMatches[idx];
                            if (chosen) {
                                if (chosen.appKey && chosen.appKey.length > 0) {
                                    root.recordAppLaunch(chosen.appKey, searchField.text.trim(), 1.0);
                                }
                                fullRoot.mergedSearchModel.trigger(chosen.origRow, "", null);
                                root.closeAll();
                            }
                        }
                    }

                    Keys.onEnterPressed: Keys.onReturnPressed(event)
                }
            }
        }

        // --- Main Body: Slim Category Rail + Places (or Live Search Results) ---
        contentItem: Item {
            id: bodyContainer

            HoverHandler {
                id: bodyHover
                onHoveredChanged: {
                    root.mainListHovered = hovered;
                    if (hovered) {
                        closeSubTimer.stop();
                    } else if (subMenu.visible) {
                        closeSubTimer.restart();
                    }
                }
            }

            // A. Normal Mode: Slim Application Categories + Places
            ColumnLayout {
                visible: !fullRoot.searching
                anchors.fill: parent
                anchors.margins: Kirigami.Units.smallSpacing
                spacing: Kirigami.Units.smallSpacing

                PlasmaComponents.ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    PlasmaComponents.ScrollBar.horizontal.policy: PlasmaComponents.ScrollBar.AlwaysOff

                    ListView {
                        id: categoryList
                        clip: true
                        model: rootModel
                        currentIndex: root.activeCategoryRow >= 0 ? root.activeCategoryRow : -1
                        boundsBehavior: Flickable.StopAtBounds
                        spacing: 1

                        highlightFollowsCurrentItem: true
                        highlightMoveDuration: 0
                        highlightResizeDuration: 0
                        highlight: PlasmaExtras.Highlight {
                            hovered: true
                            visible: categoryList.currentIndex >= 0
                        }

                        delegate: Item {
                            id: catRow

                            required property int index
                            required property var model

                            readonly property bool isSep: Boolean(model.isSeparator)
                            readonly property bool hasSub: Boolean(model.hasChildren)
                            readonly property string labelText: String(model.display ?? "")
                            readonly property bool isCurrentSub: root.activeCategoryRow === catRow.index

                            width: ListView.view ? ListView.view.width : fullRoot.Layout.minimumWidth
                            height: isSep ? (Kirigami.Units.smallSpacing * 2) : fullRoot.rowHeight

                            Kirigami.Separator {
                                visible: catRow.isSep
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: Kirigami.Units.smallSpacing
                                anchors.rightMargin: Kirigami.Units.smallSpacing
                            }

                            RowLayout {
                                visible: !catRow.isSep
                                anchors.fill: parent
                                anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
                                anchors.rightMargin: Kirigami.Units.smallSpacing * 1.5
                                spacing: Kirigami.Units.smallSpacing * 1.5

                                Kirigami.Icon {
                                    source: catRow.model.decoration ?? "applications-other"
                                    implicitWidth: 20
                                    implicitHeight: 20
                                    Layout.preferredWidth: 20
                                    Layout.preferredHeight: 20
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                PlasmaComponents.Label {
                                    Layout.fillWidth: true
                                    text: catRow.labelText
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    color: Kirigami.Theme.textColor
                                    Layout.alignment: Qt.AlignVCenter
                                }

                                Kirigami.Icon {
                                    visible: catRow.hasSub
                                    source: "go-next-symbolic"
                                    isMask: true
                                    color: Kirigami.Theme.textColor
                                    opacity: catRow.isCurrentSub || catMouse.containsMouse ? 0.95 : 0.62
                                    implicitWidth: 14
                                    implicitHeight: 14
                                    Layout.preferredWidth: 14
                                    Layout.preferredHeight: 14
                                    Layout.alignment: Qt.AlignVCenter
                                }
                            }

                            MouseArea {
                                id: catMouse
                                visible: !catRow.isSep
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onEntered: {
                                    if (catRow.hasSub) {
                                        const sub = rootModel.modelForRow(catRow.index);
                                        if (sub) {
                                            const isFavCat = (sub === rootModel.favoritesModel);
                                            root.scheduleOpenSubMenu(catRow, sub, catRow.labelText, false, isFavCat, catRow.index);
                                        }
                                    } else {
                                        root.closeSubMenuOnly();
                                    }
                                }

                                onClicked: {
                                    if (catRow.hasSub) {
                                        const sub = rootModel.modelForRow(catRow.index);
                                        if (sub) {
                                            const isFavCat = (sub === rootModel.favoritesModel);
                                            root.openSubMenuNow(catRow, sub, catRow.labelText, false, isFavCat, catRow.index);
                                        }
                                    } else {
                                        root.recordAppLaunch(catRow.labelText, "", 1.0);
                                        rootModel.trigger(catRow.index, "", null);
                                        root.closeAll();
                                    }
                                }
                            }
                        }
                    }
                }

                // Hairline separator + Places cascading row (Concept 1)
                Kirigami.Separator {
                    visible: Plasmoid.configuration.showPlaces !== false
                    Layout.fillWidth: true
                }

                Item {
                    id: placesRow
                    visible: Plasmoid.configuration.showPlaces !== false
                    Layout.fillWidth: true
                    implicitHeight: fullRoot.rowHeight

                    readonly property bool isHighlighted: root.activeCategoryRow === -2 || placesMouse.containsMouse

                    PlasmaExtras.Highlight {
                        anchors.fill: parent
                        hovered: true
                        visible: placesRow.isHighlighted
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
                        anchors.rightMargin: Kirigami.Units.smallSpacing * 1.5
                        spacing: Kirigami.Units.smallSpacing * 1.5

                        Kirigami.Icon {
                            source: "folder-favorites-symbolic"
                            isMask: true
                            color: Kirigami.Theme.textColor
                            implicitWidth: 20
                            implicitHeight: 20
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            Layout.alignment: Qt.AlignVCenter
                        }

                        PlasmaComponents.Label {
                            Layout.fillWidth: true
                            text: "Places"
                            color: Kirigami.Theme.textColor
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            Layout.alignment: Qt.AlignVCenter
                        }

                        Kirigami.Icon {
                            source: "go-next-symbolic"
                            isMask: true
                            color: Kirigami.Theme.textColor
                            opacity: placesRow.isHighlighted ? 0.95 : 0.62
                            implicitWidth: 14
                            implicitHeight: 14
                            Layout.preferredWidth: 14
                            Layout.preferredHeight: 14
                            Layout.alignment: Qt.AlignVCenter
                        }
                    }

                    MouseArea {
                        id: placesMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor

                        onEntered: root.scheduleOpenSubMenu(placesRow, computerModel, "Places", true, false, -2)
                        onClicked: root.openSubMenuNow(placesRow, computerModel, "Places", true, false, -2)
                    }
                }
            }

            // B. Search Mode: Frecency-Boosted Instant KRunner Results
            PlasmaComponents.ScrollView {
                visible: fullRoot.searching
                anchors.fill: parent
                anchors.margins: Kirigami.Units.smallSpacing
                PlasmaComponents.ScrollBar.horizontal.policy: PlasmaComponents.ScrollBar.AlwaysOff

                ListView {
                    id: searchList
                    clip: true
                    model: fullRoot.rankedSearchMatches
                    currentIndex: 0
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 1

                    highlightFollowsCurrentItem: true
                    highlightMoveDuration: 0
                    highlightResizeDuration: 0
                    highlight: PlasmaExtras.Highlight {
                        hovered: true
                        visible: searchList.currentIndex >= 0
                    }

                    delegate: Item {
                        id: matchRow

                        required property int index
                        required property var modelData

                        readonly property string matchTitle: String(modelData.display || "")
                        readonly property string matchSub: String(modelData.description || "")

                        width: ListView.view ? ListView.view.width : fullRoot.Layout.minimumWidth
                        height: matchSub.length > 0 && matchSub !== matchTitle
                            ? Math.round(Kirigami.Units.gridUnit * 2.4)
                            : fullRoot.rowHeight

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Kirigami.Units.smallSpacing * 1.5
                            anchors.rightMargin: Kirigami.Units.smallSpacing * 1.5
                            spacing: Kirigami.Units.smallSpacing * 1.5

                            Kirigami.Icon {
                                source: matchRow.modelData.decoration || "system-run"
                                implicitWidth: 22
                                implicitHeight: 22
                                Layout.preferredWidth: 22
                                Layout.preferredHeight: 22
                                Layout.alignment: Qt.AlignVCenter
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0

                                PlasmaComponents.Label {
                                    Layout.fillWidth: true
                                    text: matchRow.matchTitle
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    color: Kirigami.Theme.textColor
                                }

                                PlasmaComponents.Label {
                                    visible: matchRow.matchSub.length > 0 && matchRow.matchSub !== matchRow.matchTitle
                                    Layout.fillWidth: true
                                    text: matchRow.matchSub
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    opacity: 0.65
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: searchList.currentIndex = matchRow.index
                            onClicked: {
                                if (matchRow.modelData.appKey && matchRow.modelData.appKey.length > 0) {
                                    root.recordAppLaunch(
                                        matchRow.modelData.appKey,
                                        searchField.text.trim(),
                                        1.0
                                    );
                                }
                                if (fullRoot.mergedSearchModel) {
                                    fullRoot.mergedSearchModel.trigger(matchRow.modelData.origRow, "", null);
                                }
                                root.closeAll();
                            }
                        }
                    }

                    PlasmaExtras.PlaceholderMessage {
                        anchors.centerIn: parent
                        width: parent.width - Kirigami.Units.largeSpacing * 2
                        visible: fullRoot.searching && searchList.count === 0 && !runnerModel.querying
                        iconName: "edit-find"
                        text: "No matches"
                    }
                }
            }
        }

        // --- Footer: Authentic Fedora-KDE Breeze Session & Power Icon Bar ---
        footer: PlasmaExtras.PlasmoidHeading {
            position: PlasmaExtras.PlasmoidHeading.Footer

            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing

                // Session Actions (Left): Lock, Log Out (+ optional Switch User)
                PlasmaComponents.ToolButton {
                    visible: sessionMgmt.canLock
                    icon.name: "system-lock-screen-symbolic"
                    display: PlasmaComponents.AbstractButton.IconOnly
                    flat: true
                    PlasmaComponents.ToolTip.text: "Lock Screen"
                    PlasmaComponents.ToolTip.visible: hovered
                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                    onHoveredChanged: if (hovered) root.closeSubMenuOnly()
                    onClicked: {
                        root.closeAll();
                        sessionMgmt.lock();
                    }
                }

                PlasmaComponents.ToolButton {
                    visible: sessionMgmt.canLogout
                    icon.name: "system-log-out-symbolic"
                    display: PlasmaComponents.AbstractButton.IconOnly
                    flat: true
                    PlasmaComponents.ToolTip.text: "Log Out"
                    PlasmaComponents.ToolTip.visible: hovered
                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                    onHoveredChanged: if (hovered) root.closeSubMenuOnly()
                    onClicked: {
                        root.closeAll();
                        sessionMgmt.requestLogout();
                    }
                }

                PlasmaComponents.ToolButton {
                    visible: Plasmoid.configuration.showSwitchUser === true && sessionMgmt.canSwitchUser
                    icon.name: "system-switch-user-symbolic"
                    display: PlasmaComponents.AbstractButton.IconOnly
                    flat: true
                    PlasmaComponents.ToolTip.text: "Switch User"
                    PlasmaComponents.ToolTip.visible: hovered
                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                    onHoveredChanged: if (hovered) root.closeSubMenuOnly()
                    onClicked: {
                        root.closeAll();
                        sessionMgmt.switchUser();
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                // Crisp vertical divider separating Session from Power
                Rectangle {
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: Kirigami.Units.gridUnit * 1.1
                    Layout.alignment: Qt.AlignVCenter
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.16)
                }

                Item {
                    Layout.preferredWidth: 2
                }

                // Power Actions (Right): Sleep, Restart, Shut Down
                PlasmaComponents.ToolButton {
                    visible: sessionMgmt.canSuspend
                    icon.name: "system-suspend-symbolic"
                    display: PlasmaComponents.AbstractButton.IconOnly
                    flat: true
                    PlasmaComponents.ToolTip.text: "Sleep"
                    PlasmaComponents.ToolTip.visible: hovered
                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                    onHoveredChanged: if (hovered) root.closeSubMenuOnly()
                    onClicked: {
                        root.closeAll();
                        sessionMgmt.suspend();
                    }
                }

                PlasmaComponents.ToolButton {
                    visible: sessionMgmt.canReboot
                    icon.name: "system-reboot-symbolic"
                    display: PlasmaComponents.AbstractButton.IconOnly
                    flat: true
                    PlasmaComponents.ToolTip.text: "Restart"
                    PlasmaComponents.ToolTip.visible: hovered
                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                    onHoveredChanged: if (hovered) root.closeSubMenuOnly()
                    onClicked: {
                        root.closeAll();
                        sessionMgmt.requestReboot();
                    }
                }

                PlasmaComponents.ToolButton {
                    visible: sessionMgmt.canShutdown
                    icon.name: "system-shutdown-symbolic"
                    icon.color: hovered ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                    display: PlasmaComponents.AbstractButton.IconOnly
                    flat: true
                    PlasmaComponents.ToolTip.text: "Shut Down"
                    PlasmaComponents.ToolTip.visible: hovered
                    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay
                    onHoveredChanged: if (hovered) root.closeSubMenuOnly()
                    onClicked: {
                        root.closeAll();
                        sessionMgmt.requestShutdown();
                    }
                }
            }
        }
    }
}
