#!/usr/bin/env bash
set -euo pipefail

# Configure crisp native-resolution HiDPI GRUB (gfxterm + static .pf2 font + visible menu)
# on Fedora Linux, preserving existing kernel command-line arguments safely.
#
# Usage:
#   sudo bash ~/bioshock/system/grub-hidpi.sh
#   sudo bash ~/bioshock/system/grub-hidpi.sh --dry-run
#   GRUB_HIDPI_GFXMODE=1920x1080,auto GRUB_HIDPI_FONT_SIZE=24 sudo -E bash ~/bioshock/system/grub-hidpi.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ -f "${REPO_ROOT}/bioshock.local.conf" ]; then
  # shellcheck source=/dev/null
  source "${REPO_ROOT}/bioshock.local.conf"
fi
# shellcheck source=/dev/null
source "${REPO_ROOT}/bioshock.conf"

DRY_RUN=false
for arg in "$@"; do
  case "${arg}" in
    --dry-run)
      DRY_RUN=true
      ;;
    -h|--help)
      cat <<'EOF'
Usage: sudo bash ~/bioshock/system/grub-hidpi.sh [--dry-run]

Configures graphical HiDPI GRUB on Fedora using defaults from bioshock.conf:
  GRUB_HIDPI_TIMEOUT       Menu timeout in seconds (default: 5)
  GRUB_HIDPI_GFXMODE       Resolution list (default: 2880x1800,auto)
  GRUB_HIDPI_FONT_SIZE     Monospace .pf2 font size in px (default: 32)
  GRUB_HIDPI_FONT_FAMILY   Fontconfig match list for source TTF/OTF
  GRUB_HIDPI_FONT_PATH     Output .pf2 path (default: /boot/grub2/fonts/hidpi32.pf2)
  GRUB_HIDPI_UNHIDE_MENU   Unset Fedora menu_auto_hide (default: true)
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: ${arg}" >&2
      exit 1
      ;;
  esac
done

if [ "${DRY_RUN}" = false ] && [ "$(id -u)" -ne 0 ]; then
  echo "Error: please run with sudo (e.g. sudo bash ${BASH_SOURCE[0]})." >&2
  exit 1
fi

for cmd in fc-match grub2-mkfont grub2-mkconfig grub2-editenv; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "Error: required tool '${cmd}' not found." >&2
    exit 1
  fi
done

GRUB_DEFAULT_FILE="/etc/default/grub"
GRUB_CFG_PATH="/boot/grub2/grub.cfg"

if [ ! -f "${GRUB_DEFAULT_FILE}" ]; then
  echo "Error: ${GRUB_DEFAULT_FILE} not found." >&2
  exit 1
fi

SOURCE_FONT="$(fc-match -f '%{file}\n' "${GRUB_HIDPI_FONT_FAMILY}" | head -n 1 || true)"
if [ -z "${SOURCE_FONT}" ] || [ ! -f "${SOURCE_FONT}" ]; then
  echo "Error: could not locate a monospace font matching '${GRUB_HIDPI_FONT_FAMILY}'." >&2
  exit 1
fi

set_grub_key() {
  local file="$1"
  local key="$2"
  local value="$3"
  local tmp
  tmp="$(mktemp)"
  awk -v k="${key}" -v v="${value}" '
    BEGIN { found = 0 }
    $0 ~ ("^[[:space:]]*#?[[:space:]]*" k "=") {
      if (!found) {
        print k "=" v
        found = 1
      }
      next
    }
    { print }
    END {
      if (!found) {
        print k "=" v
      }
    }
  ' "${file}" > "${tmp}"
  cat "${tmp}" > "${file}"
  rm -f "${tmp}"
}

echo "HiDPI GRUB configuration:"
echo "  Source font: ${SOURCE_FONT}"
echo "  Output .pf2: ${GRUB_HIDPI_FONT_PATH} (${GRUB_HIDPI_FONT_SIZE}px)"
echo "  GFXMODE:     ${GRUB_HIDPI_GFXMODE}"
echo "  Timeout:     ${GRUB_HIDPI_TIMEOUT}s (unhide=${GRUB_HIDPI_UNHIDE_MENU})"

if [ "${DRY_RUN}" = true ]; then
  echo "[dry-run] Would generate ${GRUB_HIDPI_FONT_PATH}, update ${GRUB_DEFAULT_FILE}, and rebuild ${GRUB_CFG_PATH}."
  exit 0
fi

mkdir -p "$(dirname "${GRUB_HIDPI_FONT_PATH}")"
grub2-mkfont -s "${GRUB_HIDPI_FONT_SIZE}" -o "${GRUB_HIDPI_FONT_PATH}" "${SOURCE_FONT}"

BACKUP_PATH="/etc/default/grub.bioshock.bak.$(date +%Y%m%d-%H%M%S)"
cp -a "${GRUB_DEFAULT_FILE}" "${BACKUP_PATH}"
echo "Saved backup: ${BACKUP_PATH}"

# Update only HiDPI graphical settings; preserve existing GRUB_CMDLINE_LINUX untouched.
set_grub_key "${GRUB_DEFAULT_FILE}" "GRUB_TIMEOUT" "${GRUB_HIDPI_TIMEOUT}"
set_grub_key "${GRUB_DEFAULT_FILE}" "GRUB_DEFAULT" "saved"
set_grub_key "${GRUB_DEFAULT_FILE}" "GRUB_DISABLE_SUBMENU" "true"
set_grub_key "${GRUB_DEFAULT_FILE}" "GRUB_TERMINAL_OUTPUT" "\"gfxterm\""
set_grub_key "${GRUB_DEFAULT_FILE}" "GRUB_GFXMODE" "${GRUB_HIDPI_GFXMODE}"
set_grub_key "${GRUB_DEFAULT_FILE}" "GRUB_GFXPAYLOAD_LINUX" "keep"
set_grub_key "${GRUB_DEFAULT_FILE}" "GRUB_FONT" "\"${GRUB_HIDPI_FONT_PATH}\""
set_grub_key "${GRUB_DEFAULT_FILE}" "GRUB_DISABLE_RECOVERY" "\"true\""
set_grub_key "${GRUB_DEFAULT_FILE}" "GRUB_ENABLE_BLSCFG" "true"

if [ "${GRUB_HIDPI_UNHIDE_MENU}" = "true" ]; then
  grub2-editenv - unset menu_auto_hide || true
fi

grub2-mkconfig -o "${GRUB_CFG_PATH}"
echo "HiDPI GRUB applied successfully."
