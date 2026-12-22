#!/usr/bin/env bash
set -euo pipefail

# Replace ONLY the virtual desktop pager on the bottom panel with
# org.asier.bioshock.pager right next to the Fedora launcher (exact stock
# position and size), leaving all other bottom-panel widgets untouched.
#
# Idempotent: safe to re-run after tweaking bioshock.conf or QML.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ -f "${REPO_ROOT}/bioshock.local.conf" ]; then
  # shellcheck source=/dev/null
  source "${REPO_ROOT}/bioshock.local.conf"
fi
# shellcheck source=/dev/null
source "${REPO_ROOT}/bioshock.conf"

# Ensure org.asier.bioshock.pager is installed/up-to-date
bash "${REPO_ROOT}/plasmoids/install-plasmoids.sh"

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

JS_SCRIPT="$(cat <<EOF
var pagerMaxVisible = ${PAGER_MAX_VISIBLE};
var pagerShowWindows = ${PAGER_SHOW_WINDOWS};
var pagerShowNumbers = ${PAGER_SHOW_NUMBERS};
var pagerShowAddButton = ${PAGER_SHOW_ADD_BUTTON};
var pagerActiveDarken = ${PAGER_ACTIVE_DARKEN};
var pagerBoxSpacing = ${PAGER_BOX_SPACING};
var pagerBoxHeightPct = ${PAGER_BOX_HEIGHT_PCT};
var pagerScrollSwitches = ${PAGER_SCROLL_SWITCHES};

var bottomPanel = null;
var ids = panelIds;
for (var i = 0; i < ids.length; i++) {
    var p = panelById(ids[i]);
    if (p && p.location === "bottom") {
        bottomPanel = p;
        break;
    }
}

if (!bottomPanel) {
    print("ERROR:no_bottom_panel");
} else {
    bottomPanel.currentConfigGroup = ["General"];
    var rawOrder = bottomPanel.readConfig("AppletOrder", "");
    var order = [];
    if (rawOrder && rawOrder.length > 0) {
        var parts = rawOrder.split(";");
        for (var k = 0; k < parts.length; k++) {
            var trimmed = parts[k].trim();
            if (trimmed.length > 0) {
                order.push(parseInt(trimmed, 10));
            }
        }
    }
    if (order.length === 0) {
        order = bottomPanel.widgetIds.slice();
    }

    var launcherId = -1;
    var removedIds = [];
    var wids = bottomPanel.widgetIds;
    for (var j = 0; j < wids.length; j++) {
        var w = bottomPanel.widgetById(wids[j]);
        if (!w) continue;
        if (w.type === "org.kde.plasma.kickoff"
                || w.type === "org.kde.plasma.kicker"
                || w.type === "org.kde.plasma.kickerdash") {
            launcherId = w.id;
        }
        if (w.type === "org.kde.plasma.pager" || w.type === "org.asier.bioshock.pager") {
            removedIds.push(w.id);
            w.remove();
        }
    }

    var filteredOrder = [];
    for (var m = 0; m < order.length; m++) {
        if (removedIds.indexOf(order[m]) === -1) {
            filteredOrder.push(order[m]);
        }
    }

    // Place right after the Fedora launcher button (exact stock position)
    var insertIdx = 0;
    if (launcherId !== -1) {
        var launcherPos = filteredOrder.indexOf(launcherId);
        if (launcherPos !== -1) {
            insertIdx = launcherPos + 1;
        }
    }

    var newPager = bottomPanel.addWidget("org.asier.bioshock.pager");
    if (newPager) {
        newPager.currentConfigGroup = ["General"];
        newPager.writeConfig("maxVisibleDesktops", pagerMaxVisible);
        newPager.writeConfig("showWindows", pagerShowWindows);
        newPager.writeConfig("showDesktopNumbers", pagerShowNumbers);
        newPager.writeConfig("showAddButton", pagerShowAddButton);
        newPager.writeConfig("activeDarkenPercent", pagerActiveDarken);
        newPager.writeConfig("boxSpacing", pagerBoxSpacing);
        newPager.writeConfig("boxHeightPercent", pagerBoxHeightPct);
        newPager.writeConfig("scrollSwitchesDesktop", pagerScrollSwitches);
        newPager.reloadConfig();

        filteredOrder.splice(insertIdx, 0, newPager.id);
        print("RESULT:" + bottomPanel.id + ":" + filteredOrder.join(";"));
    }
}
EOF
)"

echo "Swapping bottom-panel pager to org.asier.bioshock.pager..."
OUT="$(eval_plasma_js "${JS_SCRIPT}")"
echo "${OUT}"

RESULT_LINE="$(printf '%s\n' "${OUT}" | grep -oE 'RESULT:[0-9]+:[0-9;]+' | tail -n 1 || true)"
if [ -z "${RESULT_LINE}" ]; then
  echo "Error: failed to determine panel ID / AppletOrder from Plasma." >&2
  exit 1
fi

PANEL_ID="$(printf '%s' "${RESULT_LINE}" | cut -d: -f2)"
DESIRED_ORDER="$(printf '%s' "${RESULT_LINE}" | cut -d: -f3)"

# Stop plasmashell BEFORE writing AppletOrder so its shutdown flush cannot
# overwrite the slot order back to the end of the panel.
echo "Applying AppletOrder=${DESIRED_ORDER} on Panel ${PANEL_ID}..."
sleep 1
systemctl --user stop plasma-plasmashell.service
kwriteconfig6 --file plasma-org.kde.plasma.desktop-appletsrc \
  --group Containments --group "${PANEL_ID}" --group General \
  --key AppletOrder "${DESIRED_ORDER}"
systemctl --user start plasma-plasmashell.service
echo "Done."
