import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kcmutils as KCM
import org.kde.plasma.private.volume as PlasmaVolume
import org.kde.plasma.private.brightnesscontrolplugin as Brightness
import org.kde.plasma.private.battery as Battery
import org.kde.plasma.private.batterymonitor as BatteryMonitor
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.bluezqt as BluezQt
import org.kde.notificationmanager as NotificationManager
import org.kde.plasma.workspace.dbus as DBus
import org.kde.plasma.plasma5support as Plasma5Support

PlasmoidItem {
    id: root

    switchWidth: Kirigami.Units.gridUnit * 12
    switchHeight: Kirigami.Units.gridUnit * 12
    preferredRepresentation: compactRepresentation
    activationTogglesExpanded: true

    // --- Audio (PipeWire / PulseAudioQt) ---
    readonly property var defaultSink: PlasmaVolume.PreferredDevice.sink
    readonly property int normalVolume: 65536
    readonly property int volumePercent: defaultSink
        ? Math.max(0, Math.min(150, Math.round((defaultSink.volume / normalVolume) * 100)))
        : 0
    readonly property bool audioMuted: defaultSink ? defaultSink.muted : true
    readonly property string volumeIconName: {
        if (audioMuted || volumePercent <= 0) {
            return "audio-volume-muted-symbolic";
        }
        if (volumePercent < 34) {
            return "audio-volume-low-symbolic";
        }
        if (volumePercent < 67) {
            return "audio-volume-medium-symbolic";
        }
        return "audio-volume-high-symbolic";
    }

    // --- Battery & Live UPower EnergyRate (0 extra processes, 0 polling wakeups) ---
    Battery.BatteryControlModel {
        id: batteryModel
    }

    property real batteryEnergyRateWatts: 0.0
    property int upowerTimeToEmptySec: 0
    property int upowerTimeToFullSec: 0
    property int sysfsRemainingSec: 0

    function syncUpowerProperties() {
        const props = upowerDeviceDbus.properties;
        if (!props) {
            return;
        }
        const rate = Number(props["EnergyRate"]);
        if (!isNaN(rate) && rate >= 0) {
            root.batteryEnergyRateWatts = rate;
        }
        const tEmpty = Number(props["TimeToEmpty"]);
        if (!isNaN(tEmpty) && tEmpty >= 0) {
            root.upowerTimeToEmptySec = Math.round(tEmpty);
        }
        const tFull = Number(props["TimeToFull"]);
        if (!isNaN(tFull) && tFull >= 0) {
            root.upowerTimeToFullSec = Math.round(tFull);
        }
    }

    DBus.Properties {
        id: upowerDeviceDbus
        busType: DBus.BusType.System
        service: "org.freedesktop.UPower"
        path: "/org/freedesktop/UPower/devices/DisplayDevice"
        iface: "org.freedesktop.UPower.Device"

        onRefreshed: root.syncUpowerProperties()
        onPropertiesChanged: (interfaceName, changedProperties, invalidatedProperties) => {
            if (changedProperties) {
                if (changedProperties.EnergyRate !== undefined) {
                    const rate = Number(changedProperties.EnergyRate);
                    if (!isNaN(rate) && rate >= 0) {
                        root.batteryEnergyRateWatts = rate;
                    }
                }
                if (changedProperties.TimeToEmpty !== undefined) {
                    const tEmpty = Number(changedProperties.TimeToEmpty);
                    if (!isNaN(tEmpty) && tEmpty >= 0) {
                        root.upowerTimeToEmptySec = Math.round(tEmpty);
                    }
                }
                if (changedProperties.TimeToFull !== undefined) {
                    const tFull = Number(changedProperties.TimeToFull);
                    if (!isNaN(tFull) && tFull >= 0) {
                        root.upowerTimeToFullSec = Math.round(tFull);
                    }
                }
            } else {
                root.syncUpowerProperties();
            }
        }
    }

    Connections {
        target: batteryModel
        function onStateChanged() {
            if (root.expanded) {
                root.refreshSysfsPower();
            }
        }
        function onPluggedInChanged() {
            if (root.expanded) {
                root.refreshSysfsPower();
                if (root.ethernetSwitchInstalled) {
                    ethernetAcRefreshTimer.restart();
                }
            }
        }
    }

    function formatPowerWatts(watts) {
        if (!watts || isNaN(watts) || watts < 0.05) {
            return "";
        }
        // Single decimal only for sub-10W (~unit consumption: 1.5W, 9.4W);
        // whole watts from 10W upward (10W, 11W, 123W).
        const roundedTenth = Math.round(watts * 10) / 10;
        if (roundedTenth < 10.0) {
            return roundedTenth.toFixed(1) + "W";
        }
        return Math.round(watts) + "W";
    }

    readonly property bool hasBattery: batteryModel.hasBatteries
    readonly property int batteryPercent: Math.max(0, Math.min(100, batteryModel.percent))
    readonly property bool batteryPluggedIn: batteryModel.pluggedIn
    readonly property bool batteryCharging: batteryModel.state === Battery.BatteryControlModel.Charging
    readonly property bool batteryLow: hasBattery && !batteryPluggedIn && batteryPercent <= 15
    readonly property string batteryPowerText: (Plasmoid.configuration.showBatteryPowerDraw !== false)
        ? formatPowerWatts(batteryEnergyRateWatts)
        : ""

    // Pure-POSIX-sh sysfs battery power + remaining-time reader (zero external
    // binaries forked, 0 persistent RSS). Runs ONLY on-demand: once on hover/open,
    // and every 1.5s solely while the Quick Settings popup is open (0 polling when closed!).
    readonly property string sysfsPowerCmd: "mw=0; rem_mwh=0; rem_mah=0; rate_ma=0; for b in /sys/class/power_supply/BAT*; do [ -d \"$b\" ] || continue; st=\"\"; [ -r \"$b/status\" ] && read -r st < \"$b/status\"; if [ -r \"$b/power_now\" ]; then read -r p < \"$b/power_now\"; p=${p#-}; pmw=$((p / 1000)); mw=$((mw + pmw)); if [ -r \"$b/energy_now\" ] && [ -r \"$b/energy_full\" ]; then read -r en < \"$b/energy_now\"; read -r ef < \"$b/energy_full\"; if [ \"$st\" = \"Charging\" ] && [ \"$ef\" -gt \"$en\" ]; then rem_mwh=$((rem_mwh + (ef - en) / 1000)); elif [ \"$st\" = \"Discharging\" ] && [ \"$en\" -gt 0 ]; then rem_mwh=$((rem_mwh + en / 1000)); fi; fi; elif [ -r \"$b/current_now\" ] && [ -r \"$b/voltage_now\" ]; then read -r c < \"$b/current_now\"; read -r v < \"$b/voltage_now\"; c=${c#-}; v=${v#-}; cma=$((c / 1000)); vmv=$((v / 1000)); mw=$((mw + cma * vmv / 1000)); rate_ma=$((rate_ma + cma)); if [ -r \"$b/charge_now\" ] && [ -r \"$b/charge_full\" ]; then read -r cn < \"$b/charge_now\"; read -r cf < \"$b/charge_full\"; if [ \"$st\" = \"Charging\" ] && [ \"$cf\" -gt \"$cn\" ]; then rem_mah=$((rem_mah + (cf - cn) / 1000)); elif [ \"$st\" = \"Discharging\" ] && [ \"$cn\" -gt 0 ]; then rem_mah=$((rem_mah + cn / 1000)); fi; fi; fi; done; sec=0; if [ \"$rem_mwh\" -gt 0 ] && [ \"$mw\" -gt 0 ]; then sec=$((rem_mwh * 3600 / mw)); elif [ \"$rem_mah\" -gt 0 ] && [ \"$rate_ma\" -gt 0 ]; then sec=$((rem_mah * 3600 / rate_ma)); fi; printf '%d %d\\n' \"$mw\" \"$sec\""

    function refreshSysfsPower() {
        if (!hasBattery) {
            return;
        }
        powerDrawRunner.disconnectSource(sysfsPowerCmd);
        powerDrawRunner.connectSource(sysfsPowerCmd);
    }

    Plasma5Support.DataSource {
        id: powerDrawRunner
        engine: "executable"
        connectedSources: []

        onNewData: function(sourceName, data) {
            disconnectSource(sourceName);
            const parts = (data["stdout"] || "").trim().split(/\s+/);
            const mw = parts.length > 0 ? parseInt(parts[0], 10) : NaN;
            if (!isNaN(mw) && mw >= 0) {
                root.batteryEnergyRateWatts = mw / 1000.0;
            }
            const sec = parts.length > 1 ? parseInt(parts[1], 10) : NaN;
            if (!isNaN(sec) && sec > 0 && sec <= 86400) {
                root.sysfsRemainingSec = sec;
            } else {
                root.sysfsRemainingSec = 0;
            }
        }
    }

    Timer {
        id: powerDrawTimer
        interval: 1500
        repeat: true
        running: root.expanded && root.hasBattery
        onTriggered: root.refreshSysfsPower()
    }

    function paddedBatteryBucket(pct) {
        const bucket = Math.round(Math.max(0, Math.min(100, pct)) / 10) * 10;
        if (bucket >= 100) {
            return "100";
        }
        if (bucket === 0) {
            return "000";
        }
        return "0" + String(bucket);
    }

    readonly property string batteryIconName: {
        const bucket = paddedBatteryBucket(batteryPercent);
        if (batteryPluggedIn || batteryCharging) {
            return "battery-" + bucket + "-charging-symbolic";
        }
        return "battery-" + bucket + "-symbolic";
    }

    function formatRemainingTime(msec) {
        if (!msec || msec <= 0) {
            return "";
        }
        const totalMin = Math.round(msec / 60000);
        if (totalMin <= 0) {
            return "";
        }
        const hours = Math.floor(totalMin / 60);
        const mins = totalMin % 60;
        if (hours > 0) {
            return hours + "h " + mins + "m";
        }
        return mins + "m";
    }

    readonly property real effectiveRemainingMsec: {
        if (!hasBattery) {
            return 0;
        }
        if (batteryCharging) {
            if (upowerTimeToFullSec > 0) {
                return upowerTimeToFullSec * 1000;
            }
            if (batteryModel.smoothedRemainingMsec > 0) {
                return batteryModel.smoothedRemainingMsec;
            }
            if (batteryModel.remainingMsec > 0) {
                return batteryModel.remainingMsec;
            }
            if (sysfsRemainingSec > 0) {
                return sysfsRemainingSec * 1000;
            }
            return 0;
        }
        if (!batteryPluggedIn) {
            if (batteryModel.smoothedRemainingMsec > 0) {
                return batteryModel.smoothedRemainingMsec;
            }
            if (upowerTimeToEmptySec > 0) {
                return upowerTimeToEmptySec * 1000;
            }
            if (batteryModel.remainingMsec > 0) {
                return batteryModel.remainingMsec;
            }
            if (sysfsRemainingSec > 0) {
                return sysfsRemainingSec * 1000;
            }
            return 0;
        }
        return 0;
    }

    readonly property string batteryStatusText: {
        if (!hasBattery) {
            return "AC Power";
        }
        if (batteryModel.state === Battery.BatteryControlModel.FullyCharged || (batteryPluggedIn && batteryPercent >= 100)) {
            return "";
        }
        const timeStr = formatRemainingTime(effectiveRemainingMsec);
        if (batteryCharging) {
            return timeStr.length > 0 ? (timeStr + " full") : "";
        }
        if (batteryPluggedIn) {
            return "";
        }
        return timeStr.length > 0 ? (timeStr + " left") : "";
    }

    readonly property string batteryHeaderText: {
        if (!hasBattery) {
            return "AC Power";
        }
        const parts = [batteryPercent + "%"];
        if (batteryStatusText.length > 0) {
            parts.push(batteryStatusText);
        }
        if (batteryPowerText.length > 0) {
            parts.push(batteryPowerText);
        }
        return parts.join(" · ");
    }

    // --- Brightness & Dark Mode ---
    // Hosted inside a Loader so if plasma-powerdevil ever restarts on D-Bus,
    // ScreenBrightnessControl & KeyboardBrightnessControl can cleanly re-attach
    // instead of leaving the brightness slider missing.
    Loader {
        id: powerControlsLoader
        active: true
        sourceComponent: Item {
            property alias screen: screenCtrl
            property alias keyboard: kbdCtrl

            Brightness.ScreenBrightnessControl {
                id: screenCtrl
                isSilent: true
            }

            Brightness.KeyboardBrightnessControl {
                id: kbdCtrl
                isSilent: true
            }
        }
    }

    readonly property var screenBrightness: powerControlsLoader.item ? powerControlsLoader.item.screen : null
    readonly property var keyboardBrightness: powerControlsLoader.item ? powerControlsLoader.item.keyboard : null

    Timer {
        id: brightnessReconnectTimer
        interval: 400
        repeat: false
        onTriggered: {
            powerControlsLoader.active = false;
            powerControlsLoader.active = true;
        }
    }

    function ensureBrightnessAttached() {
        if (!screenBrightness || !screenBrightness.isBrightnessAvailable) {
            brightnessReconnectTimer.restart();
        }
    }

    // --- Network & Airplane Mode ---
    PlasmaNM.ConnectionIcon {
        id: nmIcon
    }

    PlasmaNM.EnabledConnections {
        id: nmEnabled
    }

    PlasmaNM.Handler {
        id: nmHandler
    }

    PlasmaNM.NetworkStatus {
        id: nmStatus
    }

    readonly property bool airplaneMode: PlasmaNM.Configuration.airplaneModeEnabled
    readonly property bool wifiActive: nmEnabled.wirelessEnabled && !airplaneMode

    readonly property string networkBarIconName: {
        if (airplaneMode) {
            return "network-flightmode-on-symbolic";
        }
        if (nmIcon.connectionIcon && nmIcon.connectionIcon.length > 0) {
            return nmIcon.connectionIcon;
        }
        return wifiActive
            ? "network-wireless-connected-100-symbolic"
            : "network-wireless-disconnected-symbolic";
    }

    readonly property string wifiSubtitle: {
        if (airplaneMode) {
            return "Airplane mode";
        }
        if (!nmEnabled.wirelessEnabled) {
            return "Off";
        }
        const raw = (nmStatus.activeConnections || "").replace(/<[^>]*>/g, "").trim();
        if (raw.length > 0) {
            const firstLine = raw.split(/\r?\n/)[0].trim();
            const cleaned = firstLine.replace(/^Connected to\s+/i, "").trim();
            if (cleaned.length > 0) {
                return cleaned;
            }
        }
        return "On";
    }

    // --- Bluetooth ---
    readonly property bool bluetoothPresent: BluezQt.Manager.adapters.length > 0 || BluezQt.Manager.usableAdapter !== null
    readonly property bool bluetoothActive: BluezQt.Manager.bluetoothOperational && !BluezQt.Manager.bluetoothBlocked
    readonly property string bluetoothSubtitle: {
        if (!bluetoothPresent) {
            return "Unavailable";
        }
        if (!bluetoothActive) {
            return "Off";
        }
        const connected = BluezQt.Manager.connectedDevices;
        if (connected && connected.length === 1 && connected[0]) {
            return connected[0].name || "Connected";
        }
        if (connected && connected.length > 1) {
            return connected.length + " connected";
        }
        return "On";
    }

    function toggleBluetooth() {
        if (bluetoothActive) {
            BluezQt.Manager.bluetoothBlocked = true;
            if (BluezQt.Manager.usableAdapter) {
                BluezQt.Manager.usableAdapter.powered = false;
            }
        } else {
            BluezQt.Manager.bluetoothBlocked = false;
            if (BluezQt.Manager.usableAdapter) {
                BluezQt.Manager.usableAdapter.powered = true;
            }
        }
    }

    // --- Power Profiles (UPower / power-profiles-daemon + PowerDevil) ---
    property string activePowerProfile: "balanced"
    property var powerProfileList: ["power-saver", "balanced", "performance"]

    function syncPowerProfilesFromMap() {
        const props = powerProfilesDbus.properties;
        if (!props) {
            return;
        }
        const active = props["ActiveProfile"];
        if (typeof active === "string" && active.length > 0) {
            root.activePowerProfile = active;
        }
        const rawProfiles = props["Profiles"];
        if (Array.isArray(rawProfiles) && rawProfiles.length > 0) {
            const parsed = [];
            for (let i = 0; i < rawProfiles.length; ++i) {
                const entry = rawProfiles[i];
                if (entry && typeof entry.Profile === "string") {
                    parsed.push(entry.Profile);
                }
            }
            if (parsed.length > 0) {
                root.powerProfileList = parsed;
            }
        }
    }

    DBus.Properties {
        id: powerProfilesDbus
        busType: DBus.BusType.System
        service: "org.freedesktop.UPower.PowerProfiles"
        path: "/org/freedesktop/UPower/PowerProfiles"
        iface: "org.freedesktop.UPower.PowerProfiles"

        onRefreshed: root.syncPowerProfilesFromMap()
        onPropertiesChanged: (interfaceName, changedProperties, invalidatedProperties) => {
            if (changedProperties && typeof changedProperties.ActiveProfile === "string") {
                root.activePowerProfile = changedProperties.ActiveProfile;
            } else {
                root.syncPowerProfilesFromMap();
            }
        }
    }

    readonly property string powerProfileLabel: {
        switch (activePowerProfile) {
        case "power-saver":
            return "Power Saver";
        case "performance":
            return "Performance";
        default:
            return "Balanced";
        }
    }

    readonly property string powerProfileIcon: {
        switch (activePowerProfile) {
        case "power-saver":
            return "battery-profile-powersave-symbolic";
        case "performance":
            return "battery-profile-performance-symbolic";
        default:
            return "battery-profile-balanced-symbolic";
        }
    }

    // Semantic Breeze accent colors for Power Mode:
    //   Power Saver -> green | Balanced -> neutral (as is) | Performance -> orange
    readonly property color powerProfileColor: {
        switch (activePowerProfile) {
        case "power-saver":
            return Kirigami.Theme.positiveTextColor;
        case "performance":
            return Kirigami.Theme.neutralTextColor;
        default:
            return Kirigami.Theme.highlightColor;
        }
    }

    function cyclePowerProfile() {
        const order = powerProfileList.length > 0
            ? powerProfileList
            : ["power-saver", "balanced", "performance"];
        const idx = order.indexOf(activePowerProfile);
        const nextProfile = order[(idx + 1) % order.length];

        root.activePowerProfile = nextProfile;

        const pdMsg = {
            service: "org.kde.Solid.PowerManagement",
            path: "/org/kde/Solid/PowerManagement/Actions/PowerProfile",
            iface: "org.kde.Solid.PowerManagement.Actions.PowerProfile",
            member: "setProfile",
            arguments: [new DBus.string(nextProfile)]
        } as DBus.dbusMessage;

        function callSystemFallback() {
            const sysMsg = {
                service: "org.freedesktop.UPower.PowerProfiles",
                path: "/org/freedesktop/UPower/PowerProfiles",
                iface: "org.freedesktop.DBus.Properties",
                member: "Set",
                arguments: [
                    new DBus.string("org.freedesktop.UPower.PowerProfiles"),
                    new DBus.string("ActiveProfile"),
                    new DBus.variant(new DBus.string(nextProfile))
                ]
            } as DBus.dbusMessage;
            const sysReply = DBus.SystemBus.asyncCall(sysMsg);
            if (sysReply) {
                sysReply.finished.connect(() => {
                    powerProfilesDbus.update("ActiveProfile");
                    sysReply.destroy();
                });
            }
        }

        const pdReply = DBus.SessionBus.asyncCall(pdMsg);
        if (pdReply) {
            pdReply.finished.connect(() => {
                const failed = pdReply.isError;
                pdReply.destroy();
                if (failed) {
                    callSystemFallback();
                } else {
                    powerProfilesDbus.update("ActiveProfile");
                }
            });
        } else {
            callSystemFallback();
        }
    }

    // --- Do Not Disturb (syncs live with centre Notifications applet) ---
    NotificationManager.Settings {
        id: notifSettings
        live: true
    }

    readonly property bool dndActive: {
        const until = notifSettings.notificationsInhibitedUntil;
        return Boolean(until) && !isNaN(until.getTime()) && until.getTime() > Date.now();
    }

    function toggleDnd() {
        if (dndActive) {
            notifSettings.notificationsInhibitedUntil = new Date(NaN);
        } else {
            notifSettings.notificationsInhibitedUntil = new Date(2099, 0, 1, 0, 0, 0);
        }
        notifSettings.save();
    }

    // --- GlobalProtect VPN (gp-vpn-cli / gp-vpn-helper from AsierLambarri/gp-vpn) ---
    readonly property string gpVpnBinDir: "$HOME/.local/share/gp-vpn-kde/bin"
    readonly property string gpVpnCli: gpVpnBinDir + "/gp-vpn-cli"
    readonly property string gpVpnHelper: gpVpnBinDir + "/gp-vpn-helper"

    property bool gpVpnInstalled: false
    property string gpVpnStatus: "disconnected" // "disconnected" | "connecting" | "connected"
    property string gpVpnProfileName: ""
    property string gpVpnServer: ""
    property string gpVpnIp: ""
    property var gpVpnProfiles: []
    property string gpVpnActiveProfileId: ""
    property string gpVpnLastRevision: ""
    property bool gpVpnBusy: false

    readonly property bool gpVpnConnected: gpVpnStatus === "connected"
    readonly property bool gpVpnConnecting: gpVpnStatus === "connecting"

    readonly property string gpVpnSubtitle: {
        if (!gpVpnInstalled) {
            return "Not installed";
        }
        if (gpVpnConnected) {
            return gpVpnProfileName || gpVpnIp || "Connected";
        }
        if (gpVpnConnecting || gpVpnBusy) {
            return "Connecting…";
        }
        if (gpVpnProfiles && gpVpnProfiles.length > 0) {
            return gpVpnProfileName || gpVpnProfiles[0].name || "Off";
        }
        return "Set up…";
    }

    function isSafeProfileId(val) {
        return /^[a-zA-Z0-9_-]+$/.test(String(val || ""));
    }

    function runGpVpnCli(subcmd) {
        const cmd = "test -x " + gpVpnCli + " && " + gpVpnCli + " " + subcmd;
        gpVpnRunner.disconnectSource(cmd);
        gpVpnRunner.connectSource(cmd);
    }

    function refreshGpVpnStatus() {
        runGpVpnCli("status");
    }

    function launchGpVpnHelper(tab) {
        root.expanded = false;
        const safeTab = (tab === "logs") ? "logs" : "profiles";
        const cmd = "nohup " + gpVpnHelper + " --tab " + safeTab + " >/dev/null 2>&1 &";
        gpVpnHelperRunner.disconnectSource(cmd);
        gpVpnHelperRunner.connectSource(cmd);
    }

    function toggleGpVpn() {
        if (gpVpnBusy) {
            return;
        }
        if (gpVpnConnected || gpVpnConnecting) {
            gpVpnBusy = true;
            runGpVpnCli("disconnect");
            return;
        }
        const target = gpVpnActiveProfileId || (gpVpnProfiles.length > 0 ? gpVpnProfiles[0].id : "");
        if (!target || !isSafeProfileId(target)) {
            launchGpVpnHelper("profiles");
            return;
        }
        gpVpnBusy = true;
        gpVpnStatus = "connecting";
        runGpVpnCli("connect " + target);
    }

    Plasma5Support.DataSource {
        id: gpVpnRunner
        engine: "executable"
        connectedSources: []

        onNewData: function(sourceName, data) {
            disconnectSource(sourceName);
            const stdout = (data["stdout"] || "").trim();
            const isAction = (sourceName.indexOf(" connect") !== -1 || sourceName.indexOf(" disconnect") !== -1);
            if (isAction) {
                root.gpVpnBusy = false;
            }
            if (!stdout) {
                if (sourceName.indexOf(" status") !== -1) {
                    root.gpVpnInstalled = false;
                    root.gpVpnStatus = "disconnected";
                } else if (isAction) {
                    root.refreshGpVpnStatus();
                }
                return;
            }
            try {
                const parsed = JSON.parse(stdout);
                root.gpVpnInstalled = true;
                if (sourceName.indexOf(" revision") !== -1) {
                    if (parsed.ok && parsed.revision && parsed.revision !== root.gpVpnLastRevision) {
                        root.gpVpnLastRevision = parsed.revision;
                        root.refreshGpVpnStatus();
                    }
                    return;
                }
                if (!parsed.ok) {
                    if (isAction) {
                        root.refreshGpVpnStatus();
                    }
                    return;
                }
                root.gpVpnStatus = parsed.status || "disconnected";
                root.gpVpnProfileName = parsed.profileName || "";
                root.gpVpnServer = parsed.server || "";
                root.gpVpnIp = parsed.vpnIp || "";
                root.gpVpnProfiles = parsed.profiles || [];
                root.gpVpnActiveProfileId = parsed.activeProfileId || "";
                root.gpVpnLastRevision = parsed.revision || root.gpVpnLastRevision;
            } catch (e) {
                if (isAction) {
                    root.refreshGpVpnStatus();
                }
            }
        }
    }

    Plasma5Support.DataSource {
        id: gpVpnHelperRunner
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName) { disconnectSource(sourceName); }
    }

    // Fast polling while popup is open or connecting; gentle background revision check
    // so the bar Wi-Fi icon turns blue/normal even if VPN toggles externally.
    Timer {
        interval: (root.expanded || root.gpVpnConnecting) ? 2000 : 10000
        repeat: true
        running: Plasmoid.configuration.showGpVpn !== false && root.gpVpnInstalled
        onTriggered: root.runGpVpnCli("revision")
    }

    // --- Stay Awake (native KDE PowerDevil + ScreenSaver inhibition) ---
    // Blocks system sleep/suspend, screen dimming, monitor off (DPMS),
    // and automatic screen locking indefinitely while toggled on.
    BatteryMonitor.InhibitionControl {
        id: inhibitionControl
        isSilent: true
    }

    readonly property bool stayAwakeActive: inhibitionControl.isManuallyInhibited

    function toggleStayAwake() {
        if (inhibitionControl.isManuallyInhibited) {
            inhibitionControl.uninhibit();
        } else {
            inhibitionControl.inhibit("Keeping screen and PC awake via Bioshock Quick Settings");
        }
    }

    // --- Clamshell Mode (Lid closes display only; system stays awake for tasks) ---
    readonly property string clamshellScript: "$HOME/.local/share/plasma/plasmoids/org.asier.bioshock.quicksettings/contents/scripts/clamshell-mode.sh"
    property bool clamshellActive: false
    property bool clamshellBusy: false

    function runClamshell(subcmd) {
        const cmd = "bash \"" + clamshellScript + "\" " + subcmd;
        clamshellRunner.disconnectSource(cmd);
        clamshellRunner.connectSource(cmd);
    }

    function refreshClamshellStatus() {
        runClamshell("status");
    }

    function toggleClamshellMode() {
        if (clamshellBusy) {
            return;
        }
        const nextActive = !clamshellActive;
        clamshellBusy = true;
        clamshellActive = nextActive;
        runClamshell(nextActive ? "on" : "off");
    }

    Plasma5Support.DataSource {
        id: clamshellRunner
        engine: "executable"
        connectedSources: []

        onNewData: function(sourceName, data) {
            disconnectSource(sourceName);
            const isAction = (sourceName.indexOf(" on") !== -1 || sourceName.indexOf(" off") !== -1 || sourceName.indexOf(" toggle") !== -1);
            if (isAction) {
                root.clamshellBusy = false;
                root.ensureBrightnessAttached();
            }
            const stdout = (data["stdout"] || "").trim();
            if (!stdout) {
                if (isAction) {
                    root.refreshClamshellStatus();
                }
                return;
            }
            try {
                const parsed = JSON.parse(stdout);
                if (parsed && parsed.ok && typeof parsed.active === "boolean") {
                    root.clamshellActive = parsed.active;
                }
            } catch (e) {
            }
        }
    }

    // --- Optional Hardware Ethernet Switch (powershock-ethernet companion) ---
    // Auto-detected only when /usr/local/sbin/powershock-ethernet is installed.
    readonly property string ethernetStatusCmd: "if [ -x /usr/local/sbin/powershock-ethernet ]; then printf 'INSTALLED\\n'; /usr/local/sbin/powershock-ethernet status; else printf 'MISSING\\n'; fi"
    property bool ethernetSwitchInstalled: false
    property bool ethernetActive: false
    property bool ethernetBusy: false
    property string ethernetStatusLine: ""

    function refreshEthernetStatus() {
        ethernetRunner.disconnectSource(ethernetStatusCmd);
        ethernetRunner.connectSource(ethernetStatusCmd);
    }

    function toggleEthernetSwitch() {
        if (ethernetBusy || !ethernetSwitchInstalled) {
            return;
        }
        const want = ethernetActive ? "off" : "on";
        ethernetBusy = true;
        ethernetActive = (want === "on");
        const cmd = "systemctl start powershock-ethernet-" + want + ".service >/dev/null 2>&1; " + ethernetStatusCmd;
        ethernetRunner.disconnectSource(cmd);
        ethernetRunner.connectSource(cmd);
    }

    Timer {
        id: ethernetAcRefreshTimer
        interval: 2000
        repeat: false
        onTriggered: root.refreshEthernetStatus()
    }

    Plasma5Support.DataSource {
        id: ethernetRunner
        engine: "executable"
        connectedSources: []

        onNewData: function(sourceName, data) {
            disconnectSource(sourceName);
            const isAction = sourceName.indexOf("systemctl start powershock-ethernet-") !== -1;
            if (isAction) {
                root.ethernetBusy = false;
            }
            const stdout = (data["stdout"] || "").trim();
            if (!stdout) {
                if (isAction) {
                    root.refreshEthernetStatus();
                }
                return;
            }
            const lines = stdout.split(/\r?\n/);
            if (lines[0].trim() === "MISSING") {
                root.ethernetSwitchInstalled = false;
                root.ethernetActive = false;
                root.ethernetStatusLine = "";
                return;
            }
            if (lines[0].trim() === "INSTALLED") {
                root.ethernetSwitchInstalled = true;
                const detail = lines.slice(1).join(" ").trim();
                root.ethernetStatusLine = detail;
                root.ethernetActive = /^Ethernet:\s*on\b/i.test(detail);
            }
        }
    }

    onExpandedChanged: {
        if (expanded) {
            if (Plasmoid.configuration.showGpVpn !== false) {
                refreshGpVpnStatus();
            }
            if (Plasmoid.configuration.showEthernetSwitch !== false) {
                refreshEthernetStatus();
            }
            if (Plasmoid.configuration.showClamshellMode !== false) {
                refreshClamshellStatus();
            }
            refreshSysfsPower();
            ensureBrightnessAttached();
        }
    }

    function applyDefaultGlobalShortcut() {
        const desired = String(Plasmoid.configuration.defaultGlobalShortcut || "").trim();
        if (desired.length > 0 && !Plasmoid.configuration.globalShortcutInitialized) {
            Plasmoid.globalShortcut = desired;
            Plasmoid.configuration.globalShortcutInitialized = true;
        }
    }

    Connections {
        target: Plasmoid.configuration
        function onDefaultGlobalShortcutChanged() {
            const desired = String(Plasmoid.configuration.defaultGlobalShortcut || "").trim();
            if (desired.length > 0 && !Plasmoid.configuration.globalShortcutInitialized) {
                Plasmoid.globalShortcut = desired;
                Plasmoid.configuration.globalShortcutInitialized = true;
            }
        }
        function onGlobalShortcutInitializedChanged() {
            if (!Plasmoid.configuration.globalShortcutInitialized) {
                root.applyDefaultGlobalShortcut();
            }
        }
    }

    Component.onCompleted: {
        Qt.callLater(root.applyDefaultGlobalShortcut);
        if (Plasmoid.configuration.showGpVpn !== false) {
            refreshGpVpnStatus();
        }
        if (Plasmoid.configuration.showEthernetSwitch !== false) {
            refreshEthernetStatus();
        }
        if (Plasmoid.configuration.showClamshellMode !== false) {
            refreshClamshellStatus();
        }
    }

    function openKcm(kcmName) {
        root.expanded = false;
        KCM.KCMLauncher.openSystemSettings(kcmName);
    }

    toolTipMainText: "Quick Settings"
    toolTipSubText: {
        const parts = [];
        parts.push(airplaneMode ? "Airplane Mode" : ("Wi-Fi: " + wifiSubtitle));
        if (gpVpnConnected) {
            parts.push("VPN: " + (gpVpnProfileName || gpVpnServer || "Connected"));
        } else if (gpVpnConnecting) {
            parts.push("VPN: Connecting…");
        }
        parts.push(audioMuted ? "Volume: Muted" : ("Volume: " + volumePercent + "%"));
        if (hasBattery) {
            parts.push("Battery: " + batteryHeaderText);
        }
        if (clamshellActive) {
            parts.push("Clamshell: On");
        }
        if (stayAwakeActive) {
            parts.push("Stay Awake: On");
        }
        return parts.join("  ·  ");
    }

    // =========================================================================
    // Compact Representation (Crisp KDE Breeze top-right status group)
    // =========================================================================
    compactRepresentation: Item {
        id: compactRoot

        readonly property int pillSpacing: Math.max(2, Plasmoid.configuration.iconSpacing || 8)
        readonly property int configuredIconSize: Math.max(12, Math.min(24, Plasmoid.configuration.barIconSize || 19))
        readonly property int barIconSize: Math.min(configuredIconSize, Math.max(12, height - 2))

        Layout.minimumWidth: iconRow.implicitWidth + Kirigami.Units.smallSpacing * 3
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

        RowLayout {
            id: iconRow
            anchors.centerIn: parent
            spacing: compactRoot.pillSpacing

            // 1. Wi-Fi / Network (turns Fedora-KDE blue when GlobalProtect VPN is active)
            Kirigami.Icon {
                source: root.networkBarIconName
                isMask: true
                color: root.gpVpnConnected
                    ? Kirigami.Theme.highlightColor
                    : Kirigami.Theme.textColor
                opacity: root.gpVpnConnecting ? 0.65 : 1.0
                implicitWidth: compactRoot.barIconSize
                implicitHeight: compactRoot.barIconSize
                Layout.alignment: Qt.AlignVCenter
            }

            // 2. Speakers / Volume
            Kirigami.Icon {
                source: root.volumeIconName
                isMask: true
                color: Kirigami.Theme.textColor
                opacity: root.audioMuted ? 0.6 : 1.0
                implicitWidth: compactRoot.barIconSize
                implicitHeight: compactRoot.barIconSize
                Layout.alignment: Qt.AlignVCenter
            }

            // 3. Battery (+ optional percentage)
            RowLayout {
                visible: root.hasBattery
                spacing: 3
                Layout.alignment: Qt.AlignVCenter

                Kirigami.Icon {
                    source: root.batteryIconName
                    // Keep isMask off normally so Breeze's ColorScheme-PositiveText
                    // renders the exact green charger plug when charging/plugged in.
                    isMask: root.batteryLow
                    color: root.batteryLow
                        ? Kirigami.Theme.negativeTextColor
                        : "transparent"
                    implicitWidth: compactRoot.barIconSize
                    implicitHeight: compactRoot.barIconSize
                    Layout.alignment: Qt.AlignVCenter
                }

                PlasmaComponents.Label {
                    visible: Plasmoid.configuration.showBatteryPercentage
                    text: root.batteryPercent + "%"
                    color: root.batteryLow
                        ? Kirigami.Theme.negativeTextColor
                        : Kirigami.Theme.textColor
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    Layout.alignment: Qt.AlignVCenter
                }
            }
        }

        MouseArea {
            id: compactMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onEntered: root.refreshSysfsPower()
            onClicked: (mouse) => {
                if (mouse.button === Qt.MiddleButton) {
                    PlasmaVolume.GlobalService.globalMuteSinks();
                } else {
                    root.expanded = !root.expanded;
                }
            }
            onWheel: (wheel) => {
                if (wheel.angleDelta.y > 0) {
                    PlasmaVolume.GlobalService.volumeUp();
                } else if (wheel.angleDelta.y < 0) {
                    PlasmaVolume.GlobalService.volumeDown();
                }
            }
        }
    }

    // =========================================================================
    // Full Representation (Native Fedora-KDE Breeze / Modern Xfce Popup)
    // =========================================================================
    fullRepresentation: PlasmaExtras.Representation {
        id: fullRoot
        collapseMarginsHint: true

        readonly property int popupUnits: Math.max(16, Plasmoid.configuration.popupWidthUnits || 19)
        readonly property bool isListLayout: (Plasmoid.configuration.layoutStyle || "grid") === "list"

        implicitWidth: Kirigami.Units.gridUnit * popupUnits
        Layout.minimumWidth: implicitWidth
        Layout.preferredWidth: implicitWidth
        Layout.maximumWidth: implicitWidth
        Layout.minimumHeight: (header ? header.implicitHeight : 0) + bodyContent.implicitHeight + Kirigami.Units.largeSpacing * 2
        Layout.preferredHeight: Layout.minimumHeight

        header: PlasmaExtras.PlasmoidHeading {
            contentItem: RowLayout {
                spacing: Kirigami.Units.smallSpacing

                PlasmaComponents.ToolButton {
                    visible: root.hasBattery
                    flat: true
                    icon.name: root.batteryIconName
                    text: root.batteryHeaderText
                    Layout.maximumWidth: Math.max(0, fullRoot.implicitWidth - settingsBtn.implicitWidth - Kirigami.Units.largeSpacing * 2)
                    PlasmaComponents.ToolTip.text: "Power Management Settings"
                    PlasmaComponents.ToolTip.visible: hovered
                    onClicked: root.openKcm("kcm_powerdevilprofilesconfig")
                }

                PlasmaExtras.Heading {
                    visible: !root.hasBattery
                    level: 3
                    text: "System Controls"
                }

                Item {
                    Layout.fillWidth: true
                }

                PlasmaComponents.ToolButton {
                    id: settingsBtn
                    icon.name: "configure"
                    display: PlasmaComponents.AbstractButton.IconOnly
                    flat: true
                    PlasmaComponents.ToolTip.text: "System Settings"
                    PlasmaComponents.ToolTip.visible: hovered
                    onClicked: root.openKcm("")
                }
            }
        }

        contentItem: Item {
            implicitHeight: bodyContent.implicitHeight + Kirigami.Units.largeSpacing * 2

            ColumnLayout {
                id: bodyContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing * 2

                // -------------------------------------------------------------
                // 1. Sliders: Speakers, Screen Brightness, Keyboard Backlight
                // -------------------------------------------------------------
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    // Speakers / Volume
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        PlasmaComponents.ToolButton {
                            icon.name: root.volumeIconName
                            display: PlasmaComponents.AbstractButton.IconOnly
                            flat: true
                            PlasmaComponents.ToolTip.text: root.audioMuted ? "Unmute" : "Mute"
                            PlasmaComponents.ToolTip.visible: hovered
                            onClicked: {
                                if (root.defaultSink) {
                                    root.defaultSink.muted = !root.defaultSink.muted;
                                }
                            }
                        }

                        PlasmaComponents.Slider {
                            id: volumeSlider
                            Layout.fillWidth: true
                            enabled: root.defaultSink !== null
                            from: 0
                            to: 100
                            stepSize: 2
                            onMoved: {
                                if (root.defaultSink) {
                                    root.defaultSink.volume = Math.round((value / 100) * root.normalVolume);
                                    if (value > 0 && root.defaultSink.muted) {
                                        root.defaultSink.muted = false;
                                    }
                                }
                            }

                            Binding {
                                target: volumeSlider
                                property: "value"
                                value: Math.min(100, root.volumePercent)
                                when: !volumeSlider.pressed
                            }
                        }

                        PlasmaComponents.Label {
                            text: root.audioMuted ? "Mute" : (root.volumePercent + "%")
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            horizontalAlignment: Text.AlignRight
                            Layout.preferredWidth: Math.round(Kirigami.Units.gridUnit * 2.2)
                            opacity: 0.75
                        }

                        PlasmaComponents.ToolButton {
                            icon.name: "go-next-symbolic"
                            display: PlasmaComponents.AbstractButton.IconOnly
                            flat: true
                            PlasmaComponents.ToolTip.text: "Audio Settings"
                            PlasmaComponents.ToolTip.visible: hovered
                            onClicked: root.openKcm("kcm_pulseaudio")
                        }
                    }

                    // Screen Brightness
                    Repeater {
                        model: root.screenBrightness ? root.screenBrightness.displays : null
                        delegate: RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing

                            readonly property string dispName: model.displayName ?? ""
                            readonly property int dispMax: Math.max(1, model.maxBrightness ?? 100)
                            readonly property int dispVal: model.brightness ?? 0
                            readonly property int dispPct: Math.round((dispVal / dispMax) * 100)

                            PlasmaComponents.ToolButton {
                                icon.name: "brightness-high-symbolic"
                                display: PlasmaComponents.AbstractButton.IconOnly
                                flat: true
                                enabled: false
                                opacity: 1.0
                            }

                            PlasmaComponents.Slider {
                                id: brightSlider
                                Layout.fillWidth: true
                                from: 0
                                to: dispMax
                                stepSize: Math.max(1, Math.round(dispMax / 100))
                                onMoved: {
                                    if (dispName.length > 0 && root.screenBrightness) {
                                        root.screenBrightness.setBrightness(dispName, Math.round(value));
                                    }
                                }

                                Binding {
                                    target: brightSlider
                                    property: "value"
                                    value: dispVal
                                    when: !brightSlider.pressed
                                }
                            }

                            PlasmaComponents.Label {
                                text: dispPct + "%"
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                horizontalAlignment: Text.AlignRight
                                Layout.preferredWidth: Math.round(Kirigami.Units.gridUnit * 2.2)
                                opacity: 0.75
                            }

                            PlasmaComponents.ToolButton {
                                icon.name: "go-next-symbolic"
                                display: PlasmaComponents.AbstractButton.IconOnly
                                flat: true
                                PlasmaComponents.ToolTip.text: "Display Settings"
                                PlasmaComponents.ToolTip.visible: hovered
                                onClicked: root.openKcm("kcm_kscreen")
                            }
                        }
                    }

                    // Keyboard Backlight (when supported & enabled)
                    RowLayout {
                        visible: Plasmoid.configuration.showKeyboardBacklight !== false
                            && root.keyboardBrightness !== null
                            && root.keyboardBrightness.isBrightnessAvailable
                            && root.keyboardBrightness.brightnessMax > 0
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing

                        readonly property int kbdPct: (root.keyboardBrightness && root.keyboardBrightness.brightnessMax > 0)
                            ? Math.round((root.keyboardBrightness.brightness / root.keyboardBrightness.brightnessMax) * 100)
                            : 0

                        PlasmaComponents.ToolButton {
                            icon.name: "input-keyboard-brightness"
                            display: PlasmaComponents.AbstractButton.IconOnly
                            flat: true
                            PlasmaComponents.ToolTip.text: "Toggle Keyboard Backlight"
                            PlasmaComponents.ToolTip.visible: hovered
                            onClicked: {
                                if (root.keyboardBrightness) {
                                    root.keyboardBrightness.brightness = root.keyboardBrightness.brightness > 0
                                        ? 0
                                        : root.keyboardBrightness.brightnessMax;
                                }
                            }
                        }

                        PlasmaComponents.Slider {
                            id: kbdSlider
                            Layout.fillWidth: true
                            from: 0
                            to: root.keyboardBrightness ? Math.max(1, root.keyboardBrightness.brightnessMax) : 1
                            stepSize: 1
                            onMoved: {
                                if (root.keyboardBrightness) {
                                    root.keyboardBrightness.brightness = Math.round(value);
                                }
                            }

                            Binding {
                                target: kbdSlider
                                property: "value"
                                value: root.keyboardBrightness ? root.keyboardBrightness.brightness : 0
                                when: !kbdSlider.pressed
                            }
                        }

                        PlasmaComponents.Label {
                            text: kbdPct + "%"
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            horizontalAlignment: Text.AlignRight
                            Layout.preferredWidth: Math.round(Kirigami.Units.gridUnit * 2.2)
                            opacity: 0.75
                        }

                        Item {
                            Layout.preferredWidth: Kirigami.Units.iconSizes.medium + Kirigami.Units.smallSpacing
                        }
                    }
                }

                Kirigami.Separator {
                    Layout.fillWidth: true
                }

                // -------------------------------------------------------------
                // 2A. Layout Mode: Authentic KDE Breeze Grid
                //     Row 1 (3 columns): Clamshell · Do Not Disturb · Stay Awake
                //     Next rows (2 columns): Wi-Fi, GP VPN, Bluetooth, Power Mode,
                //                            Airplane Mode, Dark Mode
                // -------------------------------------------------------------
                ColumnLayout {
                    visible: !fullRoot.isListLayout
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing * 1.5

                    // Row 1: 3-column quick mode strip
                    RowLayout {
                        visible: Plasmoid.configuration.showClamshellMode !== false
                            || Plasmoid.configuration.showDoNotDisturb !== false
                            || Plasmoid.configuration.showStayAwake !== false
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing * 1.5

                        QuickToggleTile {
                            visible: Plasmoid.configuration.showClamshellMode !== false
                            compact: true
                            iconName: "computer-laptop-symbolic"
                            title: root.clamshellBusy ? "Applying…" : "Clamshell"
                            tooltipText: root.clamshellActive
                                ? "Clamshell Mode: On — lid powers off display only; PC stays running"
                                : "Clamshell Mode: Off — keep PC running when closing the lid"
                            active: root.clamshellActive
                            available: !root.clamshellBusy
                            onToggled: root.toggleClamshellMode()
                        }

                        QuickToggleTile {
                            visible: Plasmoid.configuration.showDoNotDisturb !== false
                            compact: true
                            iconName: root.dndActive ? "notifications-disabled" : "notifications"
                            title: "Do Not Disturb"
                            tooltipText: root.dndActive
                                ? "Do Not Disturb: On — notifications silenced"
                                : "Do Not Disturb: Off — silence incoming notifications"
                            active: root.dndActive
                            onToggled: root.toggleDnd()
                        }

                        QuickToggleTile {
                            visible: Plasmoid.configuration.showStayAwake !== false
                            compact: true
                            iconName: "view-presentation"
                            title: "Stay Awake"
                            tooltipText: root.stayAwakeActive
                                ? "Stay Awake: On — blocking sleep, dimming, display off, and auto-lock"
                                : "Stay Awake: Off — prevent sleep, dimming, monitor off, and auto-lock indefinitely"
                            active: root.stayAwakeActive
                            onToggled: root.toggleStayAwake()
                        }
                    }

                    // Next rows: 2-column rich Breeze toggle grid
                    GridLayout {
                        id: toggleGrid
                        readonly property bool showEthSwitch: Plasmoid.configuration.showEthernetSwitch !== false && root.ethernetSwitchInstalled
                        readonly property bool showVpnTile: Plasmoid.configuration.showGpVpn !== false && root.gpVpnInstalled
                        readonly property int visibleTileCount: (Plasmoid.configuration.showWifi !== false ? 1 : 0)
                            + ((showEthSwitch || showVpnTile) ? 1 : 0)
                            + (Plasmoid.configuration.showBluetooth !== false ? 1 : 0)
                            + (Plasmoid.configuration.showPowerProfile !== false ? 1 : 0)
                            + (Plasmoid.configuration.showAirplaneMode !== false ? 1 : 0)
                            + (Plasmoid.configuration.showDarkMode !== false ? 1 : 0)

                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: Kirigami.Units.smallSpacing * 1.5
                        rowSpacing: Kirigami.Units.smallSpacing * 1.5

                        QuickToggleTile {
                            visible: Plasmoid.configuration.showWifi !== false
                            iconName: root.wifiActive
                                ? "network-wireless-connected-100-symbolic"
                                : "network-wireless-disconnected-symbolic"
                            title: "Wi-Fi"
                            subtitle: root.wifiSubtitle
                            active: root.wifiActive
                            available: nmEnabled.wirelessHwEnabled
                            hasArrow: true
                            arrowTooltip: "Network Settings"
                            onToggled: nmHandler.enableWireless(!nmEnabled.wirelessEnabled)
                            onArrowClicked: root.openKcm("kcm_networkmanagement")
                        }

                        // Right half of Wi-Fi row: optional ~1/4 Ethernet hardware switch
                        // + ~3/4 GP VPN, keeping Wi-Fi's 50% width and total panel size unchanged.
                        RowLayout {
                            id: rightNetCell
                            visible: toggleGrid.showEthSwitch || toggleGrid.showVpnTile
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 1
                            spacing: Kirigami.Units.smallSpacing * 1.5

                            readonly property int ethTileWidth: Math.max(
                                Math.round(Kirigami.Units.gridUnit * 1.9),
                                Math.round((((fullRoot.implicitWidth - Kirigami.Units.largeSpacing * 2 - toggleGrid.columnSpacing) / 2) - spacing) * 0.25)
                            )

                            QuickToggleTile {
                                visible: toggleGrid.showEthSwitch
                                iconOnly: true
                                Layout.fillWidth: !toggleGrid.showVpnTile
                                Layout.minimumWidth: toggleGrid.showVpnTile ? rightNetCell.ethTileWidth : 0
                                Layout.preferredWidth: toggleGrid.showVpnTile ? rightNetCell.ethTileWidth : 1
                                Layout.maximumWidth: toggleGrid.showVpnTile ? rightNetCell.ethTileWidth : Number.POSITIVE_INFINITY
                                iconName: "network-wired-activated"
                                tooltipText: root.ethernetBusy
                                    ? "Ethernet: Switching…"
                                    : (root.ethernetActive
                                        ? ("Ethernet: On" + (root.ethernetStatusLine.length > 0 ? (" — " + root.ethernetStatusLine) : ""))
                                        : ("Ethernet: Off" + (root.ethernetStatusLine.length > 0 ? (" — " + root.ethernetStatusLine) : "")))
                                active: root.ethernetActive
                                activeColor: Kirigami.Theme.neutralTextColor
                                available: !root.ethernetBusy
                                onToggled: root.toggleEthernetSwitch()
                            }

                            QuickToggleTile {
                                visible: toggleGrid.showVpnTile
                                narrow: toggleGrid.showEthSwitch
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.preferredWidth: 1
                                iconName: "security-high-symbolic"
                                title: "GP VPN"
                                subtitle: root.gpVpnSubtitle
                                active: root.gpVpnConnected || root.gpVpnConnecting
                                available: !root.gpVpnBusy
                                hasArrow: true
                                arrowTooltip: "GlobalProtect VPN Profiles"
                                onToggled: root.toggleGpVpn()
                                onArrowClicked: root.launchGpVpnHelper("profiles")
                            }
                        }

                        QuickToggleTile {
                            visible: Plasmoid.configuration.showBluetooth !== false
                            iconName: root.bluetoothActive
                                ? "network-bluetooth-activated-symbolic"
                                : "network-bluetooth-inactive-symbolic"
                            title: "Bluetooth"
                            subtitle: root.bluetoothSubtitle
                            active: root.bluetoothActive
                            available: root.bluetoothPresent
                            hasArrow: true
                            arrowTooltip: "Bluetooth Settings"
                            onToggled: root.toggleBluetooth()
                            onArrowClicked: root.openKcm("kcm_bluetooth")
                        }

                        QuickToggleTile {
                            visible: Plasmoid.configuration.showPowerProfile !== false
                            iconName: root.powerProfileIcon
                            title: "Power Mode"
                            subtitle: root.powerProfileLabel
                            active: root.activePowerProfile !== "balanced"
                            activeColor: root.powerProfileColor
                            hasArrow: true
                            arrowTooltip: "Power Management"
                            onToggled: root.cyclePowerProfile()
                            onArrowClicked: root.openKcm("kcm_powerdevilprofilesconfig")
                        }

                        QuickToggleTile {
                            visible: Plasmoid.configuration.showAirplaneMode !== false
                            Layout.columnSpan: (Plasmoid.configuration.showDarkMode === false && (toggleGrid.visibleTileCount % 2 === 1)) ? 2 : 1
                            iconName: "network-flightmode-on-symbolic"
                            title: "Airplane Mode"
                            subtitle: root.airplaneMode ? "On" : "Off"
                            active: root.airplaneMode
                            onToggled: nmHandler.enableAirplaneMode(!root.airplaneMode)
                        }

                        QuickToggleTile {
                            visible: Plasmoid.configuration.showDarkMode !== false
                            Layout.columnSpan: (toggleGrid.visibleTileCount % 2 === 1) ? 2 : 1
                            iconName: "contrast"
                            title: "Dark Mode"
                            subtitle: Brightness.DarkModeControl.darkMode ? "Dark" : "Light"
                            active: Brightness.DarkModeControl.darkMode
                            onToggled: Brightness.DarkModeControl.darkMode = !Brightness.DarkModeControl.darkMode
                        }
                    }
                }

                // -------------------------------------------------------------
                // 2B. Layout Mode: Modern Xfce / KDE Breeze Switch List
                // -------------------------------------------------------------
                ColumnLayout {
                    visible: fullRoot.isListLayout
                    Layout.fillWidth: true
                    spacing: 2

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showWifi !== false
                        iconName: root.wifiActive
                            ? "network-wireless-connected-100-symbolic"
                            : "network-wireless-disconnected-symbolic"
                        title: "Wi-Fi"
                        subtitle: root.wifiSubtitle
                        active: root.wifiActive
                        available: nmEnabled.wirelessHwEnabled
                        hasArrow: true
                        arrowTooltip: "Network Settings"
                        onToggled: nmHandler.enableWireless(!nmEnabled.wirelessEnabled)
                        onArrowClicked: root.openKcm("kcm_networkmanagement")
                    }

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showEthernetSwitch !== false && root.ethernetSwitchInstalled
                        iconName: "network-wired-activated"
                        title: "Ethernet"
                        subtitle: root.ethernetBusy ? "Switching…" : (root.ethernetActive ? "On" : "Off")
                        active: root.ethernetActive
                        activeColor: Kirigami.Theme.neutralTextColor
                        available: !root.ethernetBusy
                        onToggled: root.toggleEthernetSwitch()
                    }

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showGpVpn !== false && root.gpVpnInstalled
                        iconName: "security-high-symbolic"
                        title: "GP VPN"
                        subtitle: root.gpVpnSubtitle
                        active: root.gpVpnConnected || root.gpVpnConnecting
                        available: !root.gpVpnBusy
                        hasArrow: true
                        arrowTooltip: "GlobalProtect VPN Profiles"
                        onToggled: root.toggleGpVpn()
                        onArrowClicked: root.launchGpVpnHelper("profiles")
                    }

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showBluetooth !== false
                        iconName: root.bluetoothActive
                            ? "network-bluetooth-activated-symbolic"
                            : "network-bluetooth-inactive-symbolic"
                        title: "Bluetooth"
                        subtitle: root.bluetoothSubtitle
                        active: root.bluetoothActive
                        available: root.bluetoothPresent
                        hasArrow: true
                        arrowTooltip: "Bluetooth Settings"
                        onToggled: root.toggleBluetooth()
                        onArrowClicked: root.openKcm("kcm_bluetooth")
                    }

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showPowerProfile !== false
                        iconName: root.powerProfileIcon
                        title: "Power Mode"
                        active: root.activePowerProfile !== "balanced"
                        activeColor: root.powerProfileColor
                        isCycleAction: true
                        cycleLabel: root.powerProfileLabel
                        hasArrow: true
                        arrowTooltip: "Power Management"
                        onToggled: root.cyclePowerProfile()
                        onArrowClicked: root.openKcm("kcm_powerdevilprofilesconfig")
                    }

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showAirplaneMode !== false
                        iconName: "network-flightmode-on-symbolic"
                        title: "Airplane Mode"
                        subtitle: root.airplaneMode ? "On" : ""
                        active: root.airplaneMode
                        onToggled: nmHandler.enableAirplaneMode(!root.airplaneMode)
                    }

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showDarkMode !== false
                        iconName: "contrast"
                        title: "Dark Mode"
                        subtitle: Brightness.DarkModeControl.darkMode ? "Dark" : "Light"
                        active: Brightness.DarkModeControl.darkMode
                        onToggled: Brightness.DarkModeControl.darkMode = !Brightness.DarkModeControl.darkMode
                    }

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showDoNotDisturb !== false
                        iconName: root.dndActive ? "notifications-disabled" : "notifications"
                        title: "Do Not Disturb"
                        subtitle: root.dndActive ? "Silenced" : ""
                        active: root.dndActive
                        onToggled: root.toggleDnd()
                    }

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showClamshellMode !== false
                        iconName: "computer-laptop-symbolic"
                        title: "Clamshell Mode"
                        subtitle: root.clamshellBusy ? "Applying…" : (root.clamshellActive ? "Keep awake" : "")
                        active: root.clamshellActive
                        available: !root.clamshellBusy
                        onToggled: root.toggleClamshellMode()
                    }

                    QuickToggleRow {
                        visible: Plasmoid.configuration.showStayAwake !== false
                        iconName: "view-presentation"
                        title: "Stay Awake"
                        subtitle: root.stayAwakeActive ? "Blocking sleep & dim" : ""
                        active: root.stayAwakeActive
                        onToggled: root.toggleStayAwake()
                    }
                }
            }
        }
    }
}
