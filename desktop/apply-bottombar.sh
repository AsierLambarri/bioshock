#!/usr/bin/env bash
set -euo pipefail

# Build/update the single clean Bottom Bar according to bioshock.conf.
# Idempotent: replaces any existing panel on BOTTOM_BAR_LOCATION with a clean,
# clutter-free permanently-floating Fedora KDE bar featuring:
#   Left:  Fedora launcher + org.asier.bioshock.pager (max 3, Xfce gray/dark, overflow arrows)
#   Main:  Icons-and-Text Task Manager (pinned apps + all virtual desktops)
#   Right: Google Auth + Bioshock Clipboard + Bioshock Quick Settings (w/ GP VPN) + Notifications & Calendar
#
# Examples:
#   bash ~/bioshock/desktop/apply-bottombar.sh
#   BOTTOM_BAR_ALWAYS_FLOAT=false BOTTOM_BAR_HEIGHT=42 bash ~/bioshock/desktop/apply-bottombar.sh
#   BOTTOM_BAR_QUICKSETTINGS_LAYOUT=list bash ~/bioshock/desktop/apply-bottombar.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ -f "${REPO_ROOT}/bioshock.local.conf" ]; then
  # shellcheck source=/dev/null
  source "${REPO_ROOT}/bioshock.local.conf"
fi
# shellcheck source=/dev/null
source "${REPO_ROOT}/bioshock.conf"

validate_bool() {
  local name="$1"
  local val="$2"
  case "${val}" in
    true|false) ;;
    *) echo "Invalid ${name}='${val}' (use true or false)" >&2; exit 1 ;;
  esac
}

validate_bool "BOTTOM_BAR_ALWAYS_FLOAT" "${BOTTOM_BAR_ALWAYS_FLOAT}"
validate_bool "BOTTOM_BAR_FLOAT_TRANSLUCENT" "${BOTTOM_BAR_FLOAT_TRANSLUCENT}"
validate_bool "BOTTOM_BAR_FLOATING" "${BOTTOM_BAR_FLOATING}"
validate_bool "MENU_SHOW_PLACES" "${MENU_SHOW_PLACES}"
validate_bool "MENU_SHOW_ALL_APPS" "${MENU_SHOW_ALL_APPS}"
validate_bool "MENU_SHOW_SWITCH_USER" "${MENU_SHOW_SWITCH_USER}"
validate_bool "MENU_ACTIVE_LEARNING" "${MENU_ACTIVE_LEARNING}"
validate_bool "BOTTOM_BAR_SHOW_ALL_DESKTOPS" "${BOTTOM_BAR_SHOW_ALL_DESKTOPS}"
validate_bool "TASKS_KEEP_LAST_EXPANDED" "${TASKS_KEEP_LAST_EXPANDED}"
validate_bool "TASKS_STRIP_APP_NAME" "${TASKS_STRIP_APP_NAME}"
validate_bool "TASKS_SHOW_QUICKVIEW" "${TASKS_SHOW_QUICKVIEW}"
validate_bool "TASKS_CTRL_CLICK_CLOSE" "${TASKS_CTRL_CLICK_CLOSE}"
validate_bool "BOTTOM_BAR_SHOW_APP_TRAY" "${BOTTOM_BAR_SHOW_APP_TRAY}"
validate_bool "BOTTOM_BAR_ENABLE_GOOGLE_AUTH" "${BOTTOM_BAR_ENABLE_GOOGLE_AUTH}"
validate_bool "BOTTOM_BAR_ENABLE_GPVPN" "${BOTTOM_BAR_ENABLE_GPVPN}"
validate_bool "BOTTOM_BAR_QUICKSETTINGS_SHOW_BATTERY_PCT" "${BOTTOM_BAR_QUICKSETTINGS_SHOW_BATTERY_PCT}"
validate_bool "BOTTOM_BAR_QUICKSETTINGS_SHOW_BATTERY_POWER" "${BOTTOM_BAR_QUICKSETTINGS_SHOW_BATTERY_POWER}"
validate_bool "BOTTOM_BAR_QUICKSETTINGS_SHOW_CLAMSHELL" "${BOTTOM_BAR_QUICKSETTINGS_SHOW_CLAMSHELL}"
validate_bool "BOTTOM_BAR_QUICKSETTINGS_SHOW_STAY_AWAKE" "${BOTTOM_BAR_QUICKSETTINGS_SHOW_STAY_AWAKE}"
validate_bool "BOTTOM_BAR_SHOW_CLIPBOARD" "${BOTTOM_BAR_SHOW_CLIPBOARD}"
validate_bool "CLIPBOARD_SHOW_SEARCH" "${CLIPBOARD_SHOW_SEARCH}"
validate_bool "CLIPBOARD_SHOW_ACTIONS" "${CLIPBOARD_SHOW_ACTIONS}"
validate_bool "BOTTOM_BAR_UNIFIED_DATETIME" "${BOTTOM_BAR_UNIFIED_DATETIME}"
validate_bool "DATETIME_CLOCK_STACKED" "${DATETIME_CLOCK_STACKED}"
validate_bool "BOTTOM_BAR_CLOCK_24H" "${BOTTOM_BAR_CLOCK_24H}"
validate_bool "BOTTOM_BAR_SHOW_DESKTOP_BTN" "${BOTTOM_BAR_SHOW_DESKTOP_BTN}"
validate_bool "PAGER_SHOW_WINDOWS" "${PAGER_SHOW_WINDOWS}"
validate_bool "PAGER_SHOW_NUMBERS" "${PAGER_SHOW_NUMBERS}"
validate_bool "PAGER_SHOW_ADD_BUTTON" "${PAGER_SHOW_ADD_BUTTON}"
validate_bool "PAGER_SCROLL_SWITCHES" "${PAGER_SCROLL_SWITCHES}"

# Track whether existing Bioshock Plasmoids are being upgraded (need plasmashell reload)
upgraded_existing=false
for pkg_dir in "${REPO_ROOT}/plasmoids"/org.asier.bioshock.*; do
  [ -d "${pkg_dir}" ] || continue
  pkg_id="$(basename "${pkg_dir}")"
  if [ -d "${HOME}/.local/share/plasma/plasmoids/${pkg_id}" ]; then
    upgraded_existing=true
    break
  fi
done

# Install / upgrade all custom Bioshock Plasmoids
bash "${REPO_ROOT}/plasmoids/install-plasmoids.sh"

# Ensure external personal Plasmoids (google-auth & gp-vpn via curl) are installed
# and Google Authenticator's bar icon matches Clipboard's size.
export INSTALL_EXTERNAL_PLASMOIDS \
  BOTTOM_BAR_ENABLE_GOOGLE_AUTH \
  GOOGLE_AUTH_ICON_SIZE \
  GOOGLE_AUTH_INSTALL_URL \
  BOTTOM_BAR_ENABLE_GPVPN \
  GPVPN_INSTALL_URL
bash "${REPO_ROOT}/plasmoids/install-external.sh"

# Apply Do Not Disturb default in plasmanotifyrc
if command -v kwriteconfig6 >/dev/null 2>&1; then
  case "${NOTIFICATIONS_DND_DEFAULT}" in
    true)
      kwriteconfig6 --file plasmanotifyrc --group DoNotDisturb --key Until "2099,1,1,0,0,0"
      ;;
    false)
      kwriteconfig6 --file plasmanotifyrc --group DoNotDisturb --key Until ""
      ;;
    keep)
      ;;
    *)
      echo "Invalid NOTIFICATIONS_DND_DEFAULT='${NOTIFICATIONS_DND_DEFAULT}' (use true, false, or keep)" >&2
      exit 1
      ;;
  esac
fi

eval_plasma_js() {
  local js="$1"
  local qdbus_bin
  qdbus_bin="$(command -v qdbus6 || command -v qdbus-qt6 || command -v qdbus || true)"
  if [ -n "${qdbus_bin}" ]; then
    "${qdbus_bin}" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "${js}"
  elif command -v busctl >/dev/null 2>&1; then
    busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s "${js}"
  else
    echo "Error: neither qdbus6/qdbus-qt6 nor busctl found." >&2
    exit 1
  fi
}

CLOCK_24H_MODE=0
if [ "${BOTTOM_BAR_CLOCK_24H}" = "true" ]; then
  CLOCK_24H_MODE=2
fi

SHOW_ONLY_CURRENT_DESKTOP=true
if [ "${BOTTOM_BAR_SHOW_ALL_DESKTOPS}" = "true" ]; then
  SHOW_ONLY_CURRENT_DESKTOP=false
fi

EFFECTIVE_PANEL_HEIGHT="${BOTTOM_BAR_HEIGHT}"
EFFECTIVE_PANEL_FLOATING="${BOTTOM_BAR_FLOATING}"
if [ "${BOTTOM_BAR_ALWAYS_FLOAT}" = "true" ]; then
  # Reserve visual bar height + top/bottom wallpaper gaps as a native Wayland
  # Always-Visible strut, while org.asier.bioshock.floatbar draws the inset
  # rounded Breeze bar with real transparent wallpaper around all 4 edges.
  EFFECTIVE_PANEL_HEIGHT="$(( BOTTOM_BAR_HEIGHT + BOTTOM_BAR_GAP_TOP + BOTTOM_BAR_GAP_BOTTOM ))"
  # Keep panel thickness even (Plasma expects even panel heights)
  if (( EFFECTIVE_PANEL_HEIGHT % 2 != 0 )); then
    EFFECTIVE_PANEL_HEIGHT="$(( EFFECTIVE_PANEL_HEIGHT + 1 ))"
  fi
  EFFECTIVE_PANEL_FLOATING="false"
fi

JS_SCRIPT="$(cat <<EOF
var targetLocation = "${BOTTOM_BAR_LOCATION}";
var targetHeight = ${EFFECTIVE_PANEL_HEIGHT};
var targetFloating = ${EFFECTIVE_PANEL_FLOATING};
var alwaysFloat = ${BOTTOM_BAR_ALWAYS_FLOAT};
var floatTopGap = ${BOTTOM_BAR_GAP_TOP};
var floatBottomGap = ${BOTTOM_BAR_GAP_BOTTOM};
var floatSideGap = ${BOTTOM_BAR_GAP_SIDE};
var floatOpacity = ${BOTTOM_BAR_FLOAT_OPACITY};
var floatTranslucent = ${BOTTOM_BAR_FLOAT_TRANSLUCENT};
var targetOpacity = "${BOTTOM_BAR_OPACITY}";
var targetHiding = "${BOTTOM_BAR_HIDING}";
var targetLengthMode = "${BOTTOM_BAR_LENGTH_MODE}";
var targetAlignment = "${BOTTOM_BAR_ALIGNMENT}";
var targetMinLength = ${BOTTOM_BAR_MIN_LENGTH};
var targetMaxLength = ${BOTTOM_BAR_MAX_LENGTH};
var targetOffset = ${BOTTOM_BAR_OFFSET};

var menuPlugin = "${BOTTOM_BAR_MENU_PLUGIN}";
var menuIcon = "${BOTTOM_BAR_MENU_ICON}";
var menuWidthUnits = ${MENU_WIDTH_UNITS};
var menuSubmenuWidthUnits = ${MENU_SUBMENU_WIDTH_UNITS};
var menuShowPlaces = ${MENU_SHOW_PLACES};
var menuShowAllApps = ${MENU_SHOW_ALL_APPS};
var menuShowSwitchUser = ${MENU_SHOW_SWITCH_USER};
var menuActiveLearning = ${MENU_ACTIVE_LEARNING};
var menuFrequentCount = ${MENU_FREQUENT_COUNT};

var pagerMaxVisible = ${PAGER_MAX_VISIBLE};
var pagerShowWindows = ${PAGER_SHOW_WINDOWS};
var pagerShowNumbers = ${PAGER_SHOW_NUMBERS};
var pagerShowAddButton = ${PAGER_SHOW_ADD_BUTTON};
var pagerActiveDarken = ${PAGER_ACTIVE_DARKEN};
var pagerBoxSpacing = ${PAGER_BOX_SPACING};
var pagerBoxHeightPct = ${PAGER_BOX_HEIGHT_PCT};
var pagerScrollSwitches = ${PAGER_SCROLL_SWITCHES};

var tasksPlugin = "${BOTTOM_BAR_TASKS_PLUGIN}";
var tasksMaxWidth = "${BOTTOM_BAR_TASKS_MAX_WIDTH}";
var tasksButtonWidth = ${TASKS_BUTTON_WIDTH};
var tasksUngroupedMaxWindows = ${TASKS_UNGROUPED_MAX_WINDOWS};
var tasksMaxExpanded = ${TASKS_MAX_EXPANDED};
var tasksKeepLastExpanded = ${TASKS_KEEP_LAST_EXPANDED};
var tasksStripAppName = ${TASKS_STRIP_APP_NAME};
var tasksCollapsedIndicator = "${TASKS_COLLAPSED_INDICATOR}";
var tasksShowQuickView = ${TASKS_SHOW_QUICKVIEW};
var tasksMiddleClick = "${TASKS_MIDDLE_CLICK}";
var tasksCtrlClickClose = ${TASKS_CTRL_CLICK_CLOSE};
var showOnlyCurrentDesktop = ${SHOW_ONLY_CURRENT_DESKTOP};
var favoritesCsv = "${BOTTOM_BAR_FAVORITES}";

var rightWidgetsCsv = "${BOTTOM_BAR_RIGHT_WIDGETS}";
var showAppTray = ${BOTTOM_BAR_SHOW_APP_TRAY};
var enableGoogleAuth = ${BOTTOM_BAR_ENABLE_GOOGLE_AUTH};
var enableGpVpn = ${BOTTOM_BAR_ENABLE_GPVPN};

var qsLayout = "${BOTTOM_BAR_QUICKSETTINGS_LAYOUT}";
var qsIconSize = ${BOTTOM_BAR_QUICKSETTINGS_ICON_SIZE};
var qsIconSpacing = ${BOTTOM_BAR_QUICKSETTINGS_ICON_SPACING};
var qsShowBatteryPct = ${BOTTOM_BAR_QUICKSETTINGS_SHOW_BATTERY_PCT};
var qsShowBatteryPower = ${BOTTOM_BAR_QUICKSETTINGS_SHOW_BATTERY_POWER};
var qsShowClamshell = ${BOTTOM_BAR_QUICKSETTINGS_SHOW_CLAMSHELL};
var qsShowStayAwake = ${BOTTOM_BAR_QUICKSETTINGS_SHOW_STAY_AWAKE};
var qsShowEthernet = ${BOTTOM_BAR_QUICKSETTINGS_SHOW_ETHERNET};
var qsPopupWidth = ${BOTTOM_BAR_QUICKSETTINGS_POPUP_WIDTH};
var qsShortcut = "${SHORTCUT_QUICKSETTINGS}";

var showClipboard = ${BOTTOM_BAR_SHOW_CLIPBOARD};
var clipIconSize = ${CLIPBOARD_ICON_SIZE};
var clipPopupWidth = ${CLIPBOARD_POPUP_WIDTH};
var clipPopupHeight = ${CLIPBOARD_POPUP_HEIGHT};
var clipMaxLines = ${CLIPBOARD_MAX_LINES};
var clipShowSearch = ${CLIPBOARD_SHOW_SEARCH};
var clipShowActions = ${CLIPBOARD_SHOW_ACTIONS};

var unifiedDatetime = ${BOTTOM_BAR_UNIFIED_DATETIME};
var dtSplitPercent = ${DATETIME_SPLIT_PERCENT};
var dtPopupWidth = ${DATETIME_POPUP_WIDTH};
var dtPopupHeight = ${DATETIME_POPUP_HEIGHT};
var dtClockStacked = ${DATETIME_CLOCK_STACKED};
var dtClockFontSize = ${DATETIME_CLOCK_FONT_SIZE};
var clockUse24h = ${BOTTOM_BAR_CLOCK_24H};

var notifStyle = "${BOTTOM_BAR_NOTIF_STYLE}";
var notifIconSize = ${BOTTOM_BAR_NOTIF_ICON_SIZE};

var clockDateFormat = "${BOTTOM_BAR_CLOCK_DATE_FORMAT}";
var clockLayout = "${BOTTOM_BAR_CLOCK_LAYOUT}";
var clock24hMode = ${CLOCK_24H_MODE};
var clockFirstDay = ${BOTTOM_BAR_CLOCK_FIRST_DAY_OF_WEEK};
var clockFontFamily = "${BOTTOM_BAR_CLOCK_FONT_FAMILY}";
var clockFontSize = ${BOTTOM_BAR_CLOCK_FONT_SIZE};
var clockFontWeight = ${BOTTOM_BAR_CLOCK_FONT_WEIGHT};

var showDesktopBtn = ${BOTTOM_BAR_SHOW_DESKTOP_BTN};

// Replace existing panel on target edge cleanly (preserves exact left-to-right widget order)
var existingIds = panelIds;
for (var i = 0; i < existingIds.length; i++) {
    var p = panelById(existingIds[i]);
    if (p && p.location === targetLocation) {
        p.remove();
    }
}

var panel = new Panel();
panel.location = targetLocation;
panel.height = targetHeight;
panel.floating = targetFloating;
panel.opacity = targetOpacity;
panel.hiding = targetHiding;
panel.lengthMode = targetLengthMode;
panel.alignment = targetAlignment;

if (targetLengthMode === "custom") {
    if (targetMinLength > 0) panel.minimumLength = targetMinLength;
    if (targetMaxLength > 0) panel.maximumLength = targetMaxLength;
    panel.offset = targetOffset;
}

// 1. Fedora Launcher (bottom-left)
var appMenu = panel.addWidget(menuPlugin);
if (appMenu) {
    appMenu.currentConfigGroup = ["General"];
    appMenu.writeConfig("icon", menuIcon);
    if (menuPlugin === "org.asier.bioshock.menu") {
        appMenu.writeConfig("menuWidthUnits", menuWidthUnits);
        appMenu.writeConfig("submenuWidthUnits", menuSubmenuWidthUnits);
        appMenu.writeConfig("showPlaces", menuShowPlaces);
        appMenu.writeConfig("showAllApps", menuShowAllApps);
        appMenu.writeConfig("showSwitchUser", menuShowSwitchUser);
        appMenu.writeConfig("activeLearning", menuActiveLearning);
        appMenu.writeConfig("frequentCount", menuFrequentCount);
    } else if (menuPlugin === "org.kde.plasma.kicker") {
        appMenu.writeConfig("useCustomButtonImage", false);
    }
    appMenu.reloadConfig();
}

// 2. Bioshock Virtual Desktops Pager (right beside Fedora launcher)
var pager = panel.addWidget("org.asier.bioshock.pager");
if (pager) {
    pager.currentConfigGroup = ["General"];
    pager.writeConfig("maxVisibleDesktops", pagerMaxVisible);
    pager.writeConfig("showWindows", pagerShowWindows);
    pager.writeConfig("showDesktopNumbers", pagerShowNumbers);
    pager.writeConfig("showAddButton", pagerShowAddButton);
    pager.writeConfig("activeDarkenPercent", pagerActiveDarken);
    pager.writeConfig("boxSpacing", pagerBoxSpacing);
    pager.writeConfig("boxHeightPercent", pagerBoxHeightPct);
    pager.writeConfig("scrollSwitchesDesktop", pagerScrollSwitches);
    pager.reloadConfig();
}

// 3. Task Manager (Bioshock Accordion Tasks by default; supports stock taskmanager/icontasks)
var tasks = panel.addWidget(tasksPlugin);
if (tasks) {
    tasks.currentConfigGroup = ["General"];
    tasks.writeConfig("showOnlyCurrentDesktop", showOnlyCurrentDesktop);
    if (tasksPlugin === "org.asier.bioshock.tasks") {
        tasks.writeConfig("taskWidth", tasksButtonWidth);
        tasks.writeConfig("ungroupedMaxWindows", tasksUngroupedMaxWindows);
        tasks.writeConfig("maxExpandedSlots", tasksMaxExpanded);
        tasks.writeConfig("keepLastExpanded", tasksKeepLastExpanded);
        tasks.writeConfig("stripAppName", tasksStripAppName);
        tasks.writeConfig("collapsedIndicator", tasksCollapsedIndicator);
        tasks.writeConfig("showQuickView", tasksShowQuickView);
        tasks.writeConfig("middleClickAction", tasksMiddleClick);
        tasks.writeConfig("ctrlClickCloses", tasksCtrlClickClose);
    } else if (tasksPlugin === "org.kde.plasma.taskmanager" && tasksMaxWidth && tasksMaxWidth.length > 0) {
        tasks.writeConfig("taskMaxWidth", tasksMaxWidth);
    }
    if (favoritesCsv && favoritesCsv.length > 0) {
        tasks.writeConfig("launchers", favoritesCsv);
    }
    tasks.reloadConfig();
}

// 4. Native Plasma Margins Separator before the right-hand controls
panel.addWidget("org.kde.plasma.marginsseparator");

// 4b. Permanent Floating Bar Helper (0px wide in normal use; editable in Panel Edit Mode)
if (alwaysFloat) {
    var floatHelper = panel.addWidget("org.asier.bioshock.floatbar");
    if (floatHelper) {
        floatHelper.currentConfigGroup = ["General"];
        floatHelper.writeConfig("enabled", true);
        floatHelper.writeConfig("topGap", floatTopGap);
        floatHelper.writeConfig("bottomGap", floatBottomGap);
        floatHelper.writeConfig("sideGap", floatSideGap);
        floatHelper.writeConfig("bgOpacityPercent", floatOpacity);
        floatHelper.writeConfig("useTranslucentSvg", floatTranslucent);
        floatHelper.reloadConfig();
    }
}

// 5. Reserved space for optional user Plasmoids/extensions
if (rightWidgetsCsv && rightWidgetsCsv.length > 0) {
    var extraWidgets = rightWidgetsCsv.split(",");
    for (var w = 0; w < extraWidgets.length; w++) {
        var wid = extraWidgets[w].trim();
        if (wid.length > 0) {
            panel.addWidget(wid);
        }
    }
}

// 6. Optional stripped 3rd-party-only System Tray (off by default)
if (showAppTray) {
    var tray = panel.addWidget("org.kde.plasma.systemtray");
    if (tray) {
        var knownBuiltins = [
            "org.kde.kdeconnect",
            "org.kde.kscreen",
            "org.kde.plasma.battery",
            "org.kde.plasma.bluetooth",
            "org.kde.plasma.brightness",
            "org.kde.plasma.cameraindicator",
            "org.kde.plasma.clipboard",
            "org.kde.plasma.devicenotifier",
            "org.kde.plasma.dwellclicker",
            "org.kde.plasma.keyboardindicator",
            "org.kde.plasma.keyboardlayout",
            "org.kde.plasma.manage-inputmethod",
            "org.kde.plasma.mediacontroller",
            "org.kde.plasma.networkmanagement",
            "org.kde.plasma.notifications",
            "org.kde.plasma.printmanager",
            "org.kde.plasma.vault",
            "org.kde.plasma.volume",
            "org.kde.plasma.weather"
        ].join(",");

        var systrayId = tray.readConfig("SystrayContainmentId");
        var trayTarget = systrayId ? desktopById(systrayId) : tray;
        if (trayTarget) {
            trayTarget.currentConfigGroup = ["General"];
            trayTarget.writeConfig("knownItems", knownBuiltins);
            trayTarget.writeConfig("extraItems", "");
            trayTarget.writeConfig("scaleIconsToFit", true);
            trayTarget.reloadConfig();
        }
    }
}

// 7a. Google Authenticator directly on the bar (org.asier.googleauthenticator)
if (enableGoogleAuth) {
    panel.addWidget("org.asier.googleauthenticator");
}

// 7b. Compact Bioshock Clipboard (to the left of Quick Settings)
if (showClipboard) {
    var clip = panel.addWidget("org.asier.bioshock.clipboard");
    if (clip) {
        clip.currentConfigGroup = ["General"];
        clip.writeConfig("barIconSize", clipIconSize);
        clip.writeConfig("popupWidthUnits", clipPopupWidth);
        clip.writeConfig("popupHeightUnits", clipPopupHeight);
        clip.writeConfig("maxLines", clipMaxLines);
        clip.writeConfig("showSearch", clipShowSearch);
        clip.writeConfig("showActionButtons", clipShowActions);
        clip.reloadConfig();
    }
}

// 7c. Bioshock Unified KDE Quick Settings (Wi-Fi [blue when GP VPN active] + Volume + Battery)
var qs = panel.addWidget("org.asier.bioshock.quicksettings");
if (qs) {
    qs.currentConfigGroup = ["General"];
    qs.writeConfig("layoutStyle", qsLayout);
    qs.writeConfig("barIconSize", qsIconSize);
    qs.writeConfig("iconSpacing", qsIconSpacing);
    qs.writeConfig("showBatteryPercentage", qsShowBatteryPct);
    qs.writeConfig("showBatteryPowerDraw", qsShowBatteryPower);
    qs.writeConfig("popupWidthUnits", qsPopupWidth);
    qs.writeConfig("showGpVpn", enableGpVpn);
    qs.writeConfig("showEthernetSwitch", qsShowEthernet);
    qs.writeConfig("showClamshellMode", qsShowClamshell);
    qs.writeConfig("showStayAwake", qsShowStayAwake);
    if (qsShortcut && qsShortcut.length > 0) {
        qs.writeConfig("defaultGlobalShortcut", qsShortcut);
        qs.writeConfig("globalShortcutInitialized", false);
    }
    qs.reloadConfig();
    if (qsShortcut && qsShortcut.length > 0) {
        try { qs.globalShortcut = qsShortcut; } catch (e) {}
    }
}

// 8. Unified 65/35 Notifications + Calendar (or separate fallback widgets)
if (unifiedDatetime) {
    var dt = panel.addWidget("org.asier.bioshock.datetime");
    if (dt) {
        dt.currentConfigGroup = ["General"];
        dt.writeConfig("splitPercent", dtSplitPercent);
        dt.writeConfig("popupWidthUnits", dtPopupWidth);
        dt.writeConfig("popupHeightUnits", dtPopupHeight);
        dt.writeConfig("iconStyle", notifStyle);
        dt.writeConfig("iconSize", notifIconSize);
        dt.writeConfig("dateFormat", clockDateFormat);
        dt.writeConfig("use24hFormat", clockUse24h);
        dt.writeConfig("stackedClock", dtClockStacked);
        dt.writeConfig("clockFontSize", dtClockFontSize);
        dt.writeConfig("firstDayOfWeek", clockFirstDay);
        dt.reloadConfig();
    }
} else {
    var notif = panel.addWidget("org.asier.bioshock.notifications");
    if (notif) {
        notif.currentConfigGroup = ["General"];
        notif.writeConfig("iconStyle", notifStyle);
        notif.writeConfig("iconSize", notifIconSize);
        notif.reloadConfig();
    }

    var clock = panel.addWidget("org.kde.plasma.digitalclock");
    if (clock) {
        clock.currentConfigGroup = ["Appearance"];
        clock.writeConfig("showDate", true);
        clock.writeConfig("dateDisplayFormat", clockLayout);
        clock.writeConfig("dateFormat", "custom");
        clock.writeConfig("customDateFormat", clockDateFormat);
        clock.writeConfig("use24hFormat", clock24hMode);
        clock.writeConfig("firstDayOfWeek", clockFirstDay);
        clock.writeConfig("showLocalTimezone", false);
        clock.writeConfig("autoFontAndSize", false);
        if (clockFontFamily && clockFontFamily.length > 0) {
            clock.writeConfig("fontFamily", clockFontFamily);
        }
        clock.writeConfig("fontSize", clockFontSize);
        clock.writeConfig("fontWeight", clockFontWeight);
        clock.reloadConfig();
    }
}

// 10. Optional Peek-at-Desktop button (off by default)
if (showDesktopBtn) {
    panel.addWidget("org.kde.plasma.showdesktop");
}

print("Applied Bottom Bar id=" + panel.id
    + " (height=" + panel.height + "px, floating=" + panel.floating
    + ", hiding=" + panel.hiding + ", opacity=" + panel.opacity
    + ", widgets=" + panel.widgetIds.length + ")");
EOF
)"

echo "Applying Bottom Bar (visual=${BOTTOM_BAR_HEIGHT}px, panel=${EFFECTIVE_PANEL_HEIGHT}px, alwaysFloat=${BOTTOM_BAR_ALWAYS_FLOAT}, hiding=${BOTTOM_BAR_HIDING})..."
eval_plasma_js "${JS_SCRIPT}"

if [ "${upgraded_existing}" = "true" ]; then
  echo "Reloading plasmashell to ensure fresh Plasmoid QML..."
  sleep 1
  systemctl --user restart plasma-plasmashell.service
fi

echo "Done."
