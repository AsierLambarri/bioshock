#!/usr/bin/env bash
set -euo pipefail

# Build/update ONLY the Top Bar according to bioshock.conf variables.
# Idempotent: replaces any existing panel on TOP_BAR_LOCATION without touching
# panels on other edges (e.g., your current bottom panel).
#
# Tip: Once applied, you can also personalize the panel, clock, notifications,
# and quick settings directly in KDE via Right-click -> Configure...!
#
# Examples:
#   bash ~/bioshock/desktop/apply-topbar.sh
#   TOP_BAR_CLOCK_FONT_SIZE=9 bash ~/bioshock/desktop/apply-topbar.sh
#   TOP_BAR_QUICKSETTINGS_LAYOUT=list bash ~/bioshock/desktop/apply-topbar.sh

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

validate_bool "TOP_BAR_FLOATING" "${TOP_BAR_FLOATING}"
validate_bool "TOP_BAR_ENABLE_LEFT" "${TOP_BAR_ENABLE_LEFT}"
validate_bool "TOP_BAR_ENABLE_CENTER" "${TOP_BAR_ENABLE_CENTER}"
validate_bool "TOP_BAR_ENABLE_RIGHT" "${TOP_BAR_ENABLE_RIGHT}"
validate_bool "TOP_BAR_CLOCK_24H" "${TOP_BAR_CLOCK_24H}"
validate_bool "TOP_BAR_SHOW_APP_TRAY" "${TOP_BAR_SHOW_APP_TRAY}"
validate_bool "TOP_BAR_QUICKSETTINGS_SHOW_BATTERY_PCT" "${TOP_BAR_QUICKSETTINGS_SHOW_BATTERY_PCT}"
validate_bool "PAGER_SHOW_WINDOWS" "${PAGER_SHOW_WINDOWS}"
validate_bool "PAGER_SHOW_NUMBERS" "${PAGER_SHOW_NUMBERS}"
validate_bool "PAGER_SHOW_ADD_BUTTON" "${PAGER_SHOW_ADD_BUTTON}"
validate_bool "PAGER_SCROLL_SWITCHES" "${PAGER_SCROLL_SWITCHES}"

# Detect whether any custom Bioshock Plasmoids are already installed (if so,
# plasmashell caches old QML in memory until restarted).
upgraded_existing=false
for pkg_dir in "${REPO_ROOT}/plasmoids"/org.asier.bioshock.*; do
  [ -d "${pkg_dir}" ] || continue
  pkg_id="$(basename "${pkg_dir}")"
  if [ -d "${HOME}/.local/share/plasma/plasmoids/${pkg_id}" ]; then
    upgraded_existing=true
    break
  fi
done

# Install / upgrade all Bioshock Plasmoids before placing them on the panel
if [ "${TOP_BAR_ENABLE_LEFT}" = "true" ] || [ "${TOP_BAR_ENABLE_CENTER}" = "true" ] || [ "${TOP_BAR_ENABLE_RIGHT}" = "true" ]; then
  bash "${REPO_ROOT}/plasmoids/install-plasmoids.sh"
fi

# Apply Do Not Disturb default in plasmanotifyrc (watched live by NotificationManager)
if [ "${TOP_BAR_ENABLE_CENTER}" = "true" ] && command -v kwriteconfig6 >/dev/null 2>&1; then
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
if [ "${TOP_BAR_CLOCK_24H}" = "true" ]; then
  CLOCK_24H_MODE=2
fi

JS_SCRIPT="$(cat <<EOF
var targetLocation = "${TOP_BAR_LOCATION}";
var targetHeight = ${TOP_BAR_HEIGHT};
var targetFloating = ${TOP_BAR_FLOATING};
var targetOpacity = "${TOP_BAR_OPACITY}";
var targetHiding = "${TOP_BAR_HIDING}";
var targetLengthMode = "${TOP_BAR_LENGTH_MODE}";
var targetAlignment = "${TOP_BAR_ALIGNMENT}";
var targetMinLength = ${TOP_BAR_MIN_LENGTH};
var targetMaxLength = ${TOP_BAR_MAX_LENGTH};
var targetOffset = ${TOP_BAR_OFFSET};

var enableLeft = ${TOP_BAR_ENABLE_LEFT};
var enableCenter = ${TOP_BAR_ENABLE_CENTER};
var enableRight = ${TOP_BAR_ENABLE_RIGHT};

var menuPlugin = "${TOP_BAR_MENU_PLUGIN}";
var menuIcon = "${TOP_BAR_MENU_ICON}";
var pagerMaxVisible = ${PAGER_MAX_VISIBLE};
var pagerShowWindows = ${PAGER_SHOW_WINDOWS};
var pagerShowNumbers = ${PAGER_SHOW_NUMBERS};
var pagerShowAddButton = ${PAGER_SHOW_ADD_BUTTON};
var pagerActiveDarken = ${PAGER_ACTIVE_DARKEN};
var pagerBoxSpacing = ${PAGER_BOX_SPACING};
var pagerScrollSwitches = ${PAGER_SCROLL_SWITCHES};

var clockDateFormat = "${TOP_BAR_CLOCK_DATE_FORMAT}";
var clock24hMode = ${CLOCK_24H_MODE};
var clockFirstDay = ${TOP_BAR_CLOCK_FIRST_DAY_OF_WEEK};
var clockFontFamily = "${TOP_BAR_CLOCK_FONT_FAMILY}";
var clockFontSize = ${TOP_BAR_CLOCK_FONT_SIZE};
var clockFontWeight = ${TOP_BAR_CLOCK_FONT_WEIGHT};

var notifStyle = "${TOP_BAR_NOTIF_STYLE}";
var notifIconSize = ${TOP_BAR_NOTIF_ICON_SIZE};

var rightWidgetsCsv = "${TOP_BAR_RIGHT_WIDGETS}";
var showAppTray = ${TOP_BAR_SHOW_APP_TRAY};
var qsLayout = "${TOP_BAR_QUICKSETTINGS_LAYOUT}";
var qsIconSize = ${TOP_BAR_QUICKSETTINGS_ICON_SIZE};
var qsIconSpacing = ${TOP_BAR_QUICKSETTINGS_ICON_SPACING};
var qsShowBatteryPct = ${TOP_BAR_QUICKSETTINGS_SHOW_BATTERY_PCT};
var qsPopupWidth = ${TOP_BAR_QUICKSETTINGS_POPUP_WIDTH};

// Remove any existing panel on the target edge so re-running stays idempotent
var existingIds = panelIds;
for (var i = 0; i < existingIds.length; i++) {
    var p = panelById(existingIds[i]);
    if (p && p.location === targetLocation) {
        p.remove();
    }
}

// Create clean top bar with configured shell geometry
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

// --- Left Zone: Fedora ArcMenu-style Applications Menu + Bioshock Pager ---
if (enableLeft) {
    var appMenu = panel.addWidget(menuPlugin);
    if (appMenu) {
        appMenu.currentConfigGroup = ["General"];
        appMenu.writeConfig("icon", menuIcon);
        appMenu.writeConfig("useCustomButtonImage", false);
        appMenu.reloadConfig();
    }

    var pager = panel.addWidget("org.asier.bioshock.pager");
    if (pager) {
        pager.currentConfigGroup = ["General"];
        pager.writeConfig("maxVisibleDesktops", pagerMaxVisible);
        pager.writeConfig("showWindows", pagerShowWindows);
        pager.writeConfig("showDesktopNumbers", pagerShowNumbers);
        pager.writeConfig("showAddButton", pagerShowAddButton);
        pager.writeConfig("activeDarkenPercent", pagerActiveDarken);
        pager.writeConfig("boxSpacing", pagerBoxSpacing);
        pager.writeConfig("scrollSwitchesDesktop", pagerScrollSwitches);
        pager.reloadConfig();
    }
}

// --- Expanding Spacer 1 (true-centers the middle group) ---
if (enableCenter || enableRight) {
    var leftSpacer = panel.addWidget("org.kde.plasma.panelspacer");
    if (leftSpacer) {
        leftSpacer.currentConfigGroup = ["General"];
        leftSpacer.writeConfig("expanding", true);
    }
}

// --- Centre Zone: Digital Clock (crisp custom font size) + Minimal Notifications ---
if (enableCenter) {
    var clock = panel.addWidget("org.kde.plasma.digitalclock");
    if (clock) {
        clock.currentConfigGroup = ["Appearance"];
        clock.writeConfig("showDate", true);
        clock.writeConfig("dateDisplayFormat", "BesideTime");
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

    var notif = panel.addWidget("org.asier.bioshock.notifications");
    if (notif) {
        notif.currentConfigGroup = ["General"];
        notif.writeConfig("iconStyle", notifStyle);
        notif.writeConfig("iconSize", notifIconSize);
        notif.reloadConfig();
    }
}

// --- Expanding Spacer 2 (pushes right zone to the far right edge) ---
if (enableCenter && enableRight) {
    var rightSpacer = panel.addWidget("org.kde.plasma.panelspacer");
    if (rightSpacer) {
        rightSpacer.currentConfigGroup = ["General"];
        rightSpacer.writeConfig("expanding", true);
    }
}

// --- Right Zone: Reserved Plasmoids/Extensions Slot + Unified KDE Quick Settings ---
if (enableRight) {
    // 1. Optional user-configured Plasmoids/widgets in the reserved slot
    if (rightWidgetsCsv && rightWidgetsCsv.length > 0) {
        var extraWidgets = rightWidgetsCsv.split(",");
        for (var w = 0; w < extraWidgets.length; w++) {
            var wid = extraWidgets[w].trim();
            if (wid.length > 0) {
                panel.addWidget(wid);
            }
        }
    }

    // 2. Optional stripped app-only System Tray (disabled by default)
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

    // 3. Far-right unified KDE Quick Settings
    var qs = panel.addWidget("org.asier.bioshock.quicksettings");
    if (qs) {
        qs.currentConfigGroup = ["General"];
        qs.writeConfig("layoutStyle", qsLayout);
        qs.writeConfig("barIconSize", qsIconSize);
        qs.writeConfig("iconSpacing", qsIconSpacing);
        qs.writeConfig("showBatteryPercentage", qsShowBatteryPct);
        qs.writeConfig("popupWidthUnits", qsPopupWidth);
        qs.reloadConfig();
    }
}

print("Applied Top Bar id=" + panel.id
    + " (" + panel.location + ", " + panel.height + "px, clock=" + clockFontSize + "pt"
    + ", qs=" + qsLayout + ", widgets=" + panel.widgetIds.length + ")");
EOF
)"

echo "Applying Top Bar (${TOP_BAR_LOCATION}, ${TOP_BAR_HEIGHT}px, clock=${TOP_BAR_CLOCK_FONT_SIZE}pt, qs=${TOP_BAR_QUICKSETTINGS_LAYOUT})..."
eval_plasma_js "${JS_SCRIPT}"

# If an existing custom Plasmoid was upgraded, restart plasmashell cleanly so
# the QML engine drops its in-memory cache and loads the new UI & config dialogs.
if [ "${upgraded_existing}" = "true" ]; then
  echo "Reloading plasmashell to apply updated Plasmoid QML..."
  sleep 1
  systemctl --user restart plasma-plasmashell.service
fi

echo "Done."
