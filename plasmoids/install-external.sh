#!/usr/bin/env bash
set -euo pipefail

# Install/update external personal Plasmoids via their official curl installers
# and align Google Authenticator's bar icon size with Bioshock Clipboard.
#
# Controlled by bioshock.conf (or env overrides):
#   INSTALL_EXTERNAL_PLASMOIDS=auto|always|never  (default: auto)
#   BOTTOM_BAR_ENABLE_GOOGLE_AUTH=true|false      (default: true)
#   GOOGLE_AUTH_ICON_SIZE=19
#   GOOGLE_AUTH_INSTALL_URL=https://raw.githubusercontent.com/AsierLambarri/google-auth/main/install.sh
#   BOTTOM_BAR_ENABLE_GPVPN=true|false            (default: true)
#   GPVPN_INSTALL_URL=https://raw.githubusercontent.com/AsierLambarri/gp-vpn/main/install.sh
#
# Usage:
#   bash ~/bioshock/plasmoids/install-external.sh
#   INSTALL_EXTERNAL_PLASMOIDS=always bash ~/bioshock/plasmoids/install-external.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ -f "${REPO_ROOT}/bioshock.local.conf" ]; then
  # shellcheck source=/dev/null
  source "${REPO_ROOT}/bioshock.local.conf"
fi
# shellcheck source=/dev/null
source "${REPO_ROOT}/bioshock.conf"

if ! command -v curl >/dev/null 2>&1; then
  echo "Error: curl is required to install external Plasmoids." >&2
  exit 1
fi

install_external_if_needed() {
  local name="$1"
  local target_dir="$2"
  local url="$3"

  case "${INSTALL_EXTERNAL_PLASMOIDS}" in
    never)
      return 0
      ;;
    always)
      echo "Installing/updating ${name} via ${url}..."
      curl -fsSL "${url}" | bash
      ;;
    auto)
      if [ ! -d "${target_dir}" ]; then
        echo "Installing ${name} via ${url}..."
        curl -fsSL "${url}" | bash
      else
        echo "${name} already installed (${target_dir}); skipping download (use INSTALL_EXTERNAL_PLASMOIDS=always to refresh)."
      fi
      ;;
    *)
      echo "Invalid INSTALL_EXTERNAL_PLASMOIDS='${INSTALL_EXTERNAL_PLASMOIDS}' (use auto, always, or never)" >&2
      exit 1
      ;;
  esac
}

patch_google_auth_icon_size() {
  local gauth_qml="${HOME}/.local/share/plasma/plasmoids/org.asier.googleauthenticator/contents/ui/main.qml"
  if [ ! -f "${gauth_qml}" ] || ! command -v python3 >/dev/null 2>&1; then
    return 0
  fi

  python3 - "${gauth_qml}" "${GOOGLE_AUTH_ICON_SIZE}" <<'PYEOF'
import re, sys

path, size_s = sys.argv[1], sys.argv[2]
size = max(12, min(28, int(size_s)))

with open(path, "r", encoding="utf-8") as f:
    src = f.read()

replacement = f"""    compactRepresentation: MouseArea {{
        id: compactRoot
        // bioshock-icon-size: {size}
        readonly property int effectiveIconSize: Math.min({size}, Math.max(12, height - 4))
        Layout.minimumWidth: effectiveIconSize + Kirigami.Units.smallSpacing * 3
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.fillHeight: true
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: Qt.PointingHandCursor
        onClicked: root.expanded = !root.expanded

        Rectangle {{
            anchors.fill: parent
            anchors.topMargin: 2
            anchors.bottomMargin: 2
            radius: Kirigami.Units.cornerRadius
            color: {{
                if (root.expanded) {{
                    return Qt.alpha(Kirigami.Theme.highlightColor, 0.18);
                }}
                if (compactRoot.containsMouse) {{
                    return Qt.alpha(Kirigami.Theme.textColor, 0.09);
                }}
                return "transparent";
            }}
            border.width: root.expanded ? 1 : 0
            border.color: Kirigami.Theme.highlightColor

            Behavior on color {{
                ColorAnimation {{ duration: Kirigami.Units.shortDuration }}
            }}
        }}

        Kirigami.Icon {{
            anchors.centerIn: parent
            implicitWidth: compactRoot.effectiveIconSize
            implicitHeight: compactRoot.effectiveIconSize
            width: compactRoot.effectiveIconSize
            height: compactRoot.effectiveIconSize
            source: Qt.resolvedUrl("../images/gauth-symbolic.svg")
            isMask: true
            active: compactRoot.containsMouse
            color: Kirigami.Theme.textColor
        }}
    }}"""

pattern = re.compile(
    r"    compactRepresentation: MouseArea \{.*?\n    \}(?=\n\n    fullRepresentation:)",
    re.DOTALL,
)
new_src, count = pattern.subn(replacement, src, count=1)
if count == 1 and new_src != src:
    with open(path, "w", encoding="utf-8") as f:
        f.write(new_src)
    print(f"Aligned google-auth bar icon to {size}px.")
PYEOF
}

if [ "${BOTTOM_BAR_ENABLE_GOOGLE_AUTH}" = "true" ]; then
  install_external_if_needed \
    "google-auth" \
    "${HOME}/.local/share/plasma/plasmoids/org.asier.googleauthenticator" \
    "${GOOGLE_AUTH_INSTALL_URL}"
  patch_google_auth_icon_size
fi

if [ "${BOTTOM_BAR_ENABLE_GPVPN}" = "true" ]; then
  install_external_if_needed \
    "gp-vpn" \
    "${HOME}/.local/share/plasma/plasmoids/org.asier.gpvpn" \
    "${GPVPN_INSTALL_URL}"
fi
