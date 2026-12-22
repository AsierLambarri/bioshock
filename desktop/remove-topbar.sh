#!/usr/bin/env bash
set -euo pipefail

# Remove the Top Bar panel cleanly (leaves bottom panel untouched).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ -f "${REPO_ROOT}/bioshock.local.conf" ]; then
  # shellcheck source=/dev/null
  source "${REPO_ROOT}/bioshock.local.conf"
fi
# shellcheck source=/dev/null
source "${REPO_ROOT}/bioshock.conf"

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
var targetLocation = "${TOP_BAR_LOCATION}";
var existingIds = panelIds;
var removed = 0;
for (var i = 0; i < existingIds.length; i++) {
    var p = panelById(existingIds[i]);
    if (p && p.location === targetLocation) {
        p.remove();
        removed++;
    }
}
print("Removed " + removed + " panel(s) on " + targetLocation);
EOF
)"

eval_plasma_js "${JS_SCRIPT}"
