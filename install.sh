#!/usr/bin/env bash
set -euo pipefail

# bioshock installer — works both via `curl -fsSL .../install.sh | bash` and locally.
#
# Quick install / update (from GitHub):
#   curl -fsSL https://raw.githubusercontent.com/AsierLambarri/bioshock/main/install.sh | bash
#
# Pass options through curl | bash:
#   curl -fsSL https://raw.githubusercontent.com/AsierLambarri/bioshock/main/install.sh | bash -s -- --update-external
#
# Local usage:
#   bash ~/bioshock/install.sh [options]

usage() {
  cat <<'EOF'
bioshock — Reproducible Fedora KDE Plasma 6 desktop installer

Usage:
  curl -fsSL https://raw.githubusercontent.com/AsierLambarri/bioshock/main/install.sh | bash
  curl -fsSL https://raw.githubusercontent.com/AsierLambarri/bioshock/main/install.sh | bash -s -- [OPTIONS]
  bash ~/bioshock/install.sh [OPTIONS]

Options:
  --update-external   Force re-running curl installers for google-auth & gp-vpn
  --skip-external     Skip external Plasmoid curl installers (google-auth & gp-vpn)
  --no-backup         Skip pre-install KDE rollback snapshot (~/.local/share/kde-backups)
  --plasmoids-only    Install/upgrade Plasmoids without rebuilding the bottom panel
  --with-grub         Also apply crisp HiDPI GRUB settings (prompts for sudo)
  --with-login        Also sync blurred desktop wallpaper to Login & Lock screens (prompts for sudo)
  --with-ethernet     Also install the Ethernet hardware switch for Quick Settings (prompts for sudo;
                      the chip must be on). Remove: sudo bash ~/bioshock/system/ethernet-switch.sh --remove
  --topbar            Also apply the optional top bar layout (experimental)
  --restore [STAMP]   Restore KDE Plasma/KWin config from a saved backup snapshot
  --uninstall         Remove Bioshock Plasmoids (leaves backups intact for --restore)
  -h, --help          Show this help message

Environment variables (when bootstrapping via curl | bash):
  BIOSHOCK_DIR        Target checkout directory (default: ~/bioshock)
  BIOSHOCK_REPO       Git clone URL (default: https://github.com/AsierLambarri/bioshock.git)
  BIOSHOCK_REF        Branch/ref to install (default: main)
EOF
}

resolve_local_repo() {
  local src="${BASH_SOURCE[0]:-}"
  if [ -n "${src}" ] && [ -f "${src}" ]; then
    local dir
    dir="$(cd "$(dirname "${src}")" && pwd)"
    if [ -f "${dir}/bioshock.conf" ] && [ -f "${dir}/desktop/apply-bottombar.sh" ]; then
      printf '%s\n' "${dir}"
      return 0
    fi
  fi
  return 1
}

download_tarball_into() {
  local dest="$1"
  local ref="$2"
  local url="${BIOSHOCK_TARBALL_URL:-https://github.com/AsierLambarri/bioshock/archive/refs/heads/${ref}.tar.gz}"

  if ! command -v curl >/dev/null 2>&1 || ! command -v tar >/dev/null 2>&1; then
    echo "Error: curl and tar are required when git is not installed." >&2
    exit 1
  fi

  local tmpdir saved_local=""
  tmpdir="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf -- '${tmpdir}'" RETURN

  if [ -f "${dest}/bioshock.local.conf" ]; then
    saved_local="${tmpdir}/bioshock.local.conf"
    cp -a "${dest}/bioshock.local.conf" "${saved_local}"
  fi

  echo "Downloading bioshock (${ref}) from ${url}..."
  curl -fsSL "${url}" | tar -xz -C "${tmpdir}"

  local extracted
  extracted="$(find "${tmpdir}" -mindepth 1 -maxdepth 1 -type d | head -n 1 || true)"
  if [ -z "${extracted}" ] || [ ! -f "${extracted}/bioshock.conf" ]; then
    echo "Error: downloaded archive did not contain bioshock files." >&2
    exit 1
  fi

  rm -rf "${dest}"
  mv "${extracted}" "${dest}"

  if [ -n "${saved_local}" ] && [ -f "${saved_local}" ]; then
    cp -a "${saved_local}" "${dest}/bioshock.local.conf"
  fi
}

bootstrap_repo() {
  local dest="${BIOSHOCK_DIR:-${HOME}/bioshock}"
  local repo="${BIOSHOCK_REPO:-https://github.com/AsierLambarri/bioshock.git}"
  local ref="${BIOSHOCK_REF:-main}"

  if [ -d "${dest}/.git" ] && command -v git >/dev/null 2>&1; then
    if [ -z "$(git -C "${dest}" status --porcelain 2>/dev/null || true)" ]; then
      echo "Updating existing bioshock checkout at ${dest}..."
      git -C "${dest}" pull --ff-only || echo "Warning: git pull failed; continuing with local ${dest}."
    else
      echo "Note: ${dest} has local uncommitted changes; using local files as-is."
    fi
  elif [ ! -e "${dest}" ]; then
    if command -v git >/dev/null 2>&1; then
      echo "Cloning bioshock (${ref}) into ${dest}..."
      git clone --depth 1 --branch "${ref}" "${repo}" "${dest}"
    else
      download_tarball_into "${dest}" "${ref}"
    fi
  else
    download_tarball_into "${dest}" "${ref}"
  fi

  chmod +x "${dest}/install.sh" 2>/dev/null || true
  chmod +x "${dest}/desktop/"*.sh "${dest}/plasmoids/"*.sh "${dest}/system/"*.sh 2>/dev/null || true

  REPO_ROOT="${dest}"
}

apply_virtual_desktops() {
  local target_count="${1:-3}"
  local target_rows="${2:-1}"

  if ! command -v kwriteconfig6 >/dev/null 2>&1; then
    return 0
  fi

  local current_count="1"
  local current_rows="1"
  if command -v kreadconfig6 >/dev/null 2>&1; then
    current_count="$(kreadconfig6 --file kwinrc --group Desktops --key Number --default 1 || echo 1)"
    current_rows="$(kreadconfig6 --file kwinrc --group Desktops --key Rows --default 1 || echo 1)"
  fi

  local changed=false
  if [[ "${current_count}" =~ ^[0-9]+$ ]] && [ "${current_count}" -lt "${target_count}" ]; then
    kwriteconfig6 --file kwinrc --group Desktops --key Number "${target_count}"
    changed=true
  fi
  if [ "${current_rows}" != "${target_rows}" ]; then
    kwriteconfig6 --file kwinrc --group Desktops --key Rows "${target_rows}"
    changed=true
  fi

  if [ "${changed}" = true ]; then
    echo "Configured KWin virtual desktops (count>=${target_count}, rows=${target_rows})."
    if command -v qdbus6 >/dev/null 2>&1; then
      qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
    elif command -v qdbus-qt6 >/dev/null 2>&1; then
      qdbus-qt6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
    elif command -v busctl >/dev/null 2>&1; then
      busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure >/dev/null 2>&1 || true
    fi
  fi
}

uninstall_bioshock_plasmoids() {
  if ! command -v kpackagetool6 >/dev/null 2>&1; then
    echo "Error: kpackagetool6 not found." >&2
    exit 1
  fi

  local removed_any=false
  for pkg_dir in "${HOME}/.local/share/plasma/plasmoids"/org.asier.bioshock.*; do
    [ -d "${pkg_dir}" ] || continue
    local pkg_id
    pkg_id="$(basename "${pkg_dir}")"
    echo "Removing Plasmoid ${pkg_id}..."
    kpackagetool6 --type Plasma/Applet --remove "${pkg_id}" || rm -rf "${pkg_dir}"
    removed_any=true
  done

  if [ "${removed_any}" = false ]; then
    echo "No Bioshock Plasmoids installed."
  else
    echo "Removed Bioshock Plasmoids."
  fi
  echo "To restore your previous Plasma panel layout, run:"
  echo "  bash ${REPO_ROOT}/desktop/restore.sh"
}

main() {
  local opt_backup=true
  local opt_plasmoids_only=false
  local opt_with_grub=false
  local opt_with_login=false
  local opt_with_ethernet=false
  local opt_topbar=false
  local opt_restore=false
  local opt_restore_stamp=""
  local opt_uninstall=false
  local opt_external_mode=""

  local orig_args=("$@")

  while [ $# -gt 0 ]; do
    case "$1" in
      -h|--help)
        usage
        exit 0
        ;;
      --update-external)
        opt_external_mode="always"
        shift
        ;;
      --skip-external)
        opt_external_mode="never"
        shift
        ;;
      --no-backup)
        opt_backup=false
        shift
        ;;
      --plasmoids-only)
        opt_plasmoids_only=true
        shift
        ;;
      --with-grub)
        opt_with_grub=true
        shift
        ;;
      --with-login)
        opt_with_login=true
        shift
        ;;
      --with-ethernet)
        opt_with_ethernet=true
        shift
        ;;
      --topbar)
        opt_topbar=true
        shift
        ;;
      --restore)
        opt_restore=true
        shift
        if [ $# -gt 0 ] && [[ "$1" != -* ]]; then
          opt_restore_stamp="$1"
          shift
        fi
        ;;
      --uninstall)
        opt_uninstall=true
        shift
        ;;
      *)
        echo "Unknown option: $1" >&2
        echo "Run with --help for usage." >&2
        exit 1
        ;;
    esac
  done

  # If piped via `curl -fsSL .../install.sh | bash`, fetch/update ~/bioshock and re-exec from disk.
  local repo_root=""
  if repo_root="$(resolve_local_repo)"; then
    REPO_ROOT="${repo_root}"
  else
    if [ "${BIOSHOCK_BOOTSTRAPPED:-0}" = "1" ]; then
      echo "Error: failed to locate bioshock repository after bootstrap." >&2
      exit 1
    fi
    bootstrap_repo
    export BIOSHOCK_BOOTSTRAPPED=1
    if [ ${#orig_args[@]} -gt 0 ]; then
      exec bash "${REPO_ROOT}/install.sh" "${orig_args[@]}"
    else
      exec bash "${REPO_ROOT}/install.sh"
    fi
  fi

  if [ -f "${REPO_ROOT}/bioshock.local.conf" ]; then
    # shellcheck source=/dev/null
    source "${REPO_ROOT}/bioshock.local.conf"
  fi
  # shellcheck source=/dev/null
  source "${REPO_ROOT}/bioshock.conf"

  if [ -n "${opt_external_mode}" ]; then
    INSTALL_EXTERNAL_PLASMOIDS="${opt_external_mode}"
    export INSTALL_EXTERNAL_PLASMOIDS
  fi

  if [ "${opt_restore}" = true ]; then
    if [ -n "${opt_restore_stamp}" ]; then
      exec bash "${REPO_ROOT}/desktop/restore.sh" "${opt_restore_stamp}"
    else
      exec bash "${REPO_ROOT}/desktop/restore.sh"
    fi
  fi

  if [ "${opt_uninstall}" = true ]; then
    uninstall_bioshock_plasmoids
    exit 0
  fi

  if ! command -v kpackagetool6 >/dev/null 2>&1; then
    echo "Error: KDE Plasma 6 tools (kpackagetool6) not found. Is Plasma 6 installed?" >&2
    exit 1
  fi

  echo "==> bioshock install (${REPO_ROOT})"

  if [ "${opt_backup}" = true ] && [ "${opt_plasmoids_only}" = false ]; then
    echo ""
    echo "==> Saving KDE Plasma rollback backup..."
    bash "${REPO_ROOT}/desktop/backup.sh"
  fi

  if [ "${opt_plasmoids_only}" = true ]; then
    echo ""
    echo "==> Installing/upgrading Bioshock Plasmoids..."
    bash "${REPO_ROOT}/plasmoids/install-plasmoids.sh"
    echo ""
    echo "==> Checking external Plasmoids (google-auth, gp-vpn)..."
    export INSTALL_EXTERNAL_PLASMOIDS \
      BOTTOM_BAR_ENABLE_GOOGLE_AUTH \
      GOOGLE_AUTH_ICON_SIZE \
      GOOGLE_AUTH_INSTALL_URL \
      BOTTOM_BAR_ENABLE_GPVPN \
      GPVPN_INSTALL_URL
    bash "${REPO_ROOT}/plasmoids/install-external.sh"
    echo ""
    echo "==> Reloading plasmashell..."
    sleep 1
    systemctl --user restart plasma-plasmashell.service
  else
    echo ""
    echo "==> Ensuring virtual desktop defaults (${DESKTOPS_COUNT} desktops, ${DESKTOPS_ROWS} row)..."
    apply_virtual_desktops "${DESKTOPS_COUNT}" "${DESKTOPS_ROWS}"

    echo ""
    echo "==> Applying input & KWin hot-corner defaults..."
    bash "${REPO_ROOT}/desktop/apply-input.sh"

    echo ""
    echo "==> Applying Bioshock Bottom Bar & Plasmoids..."
    bash "${REPO_ROOT}/desktop/apply-bottombar.sh"

    echo ""
    echo "==> Configuring fixed-slot (Meta+1..9 / Meta+Shift+1..9) & Quick Settings shortcuts..."
    bash "${REPO_ROOT}/desktop/apply-shortcuts.sh"

    if [ "${opt_topbar}" = true ]; then
      echo ""
      echo "==> Applying optional Top Bar..."
      bash "${REPO_ROOT}/desktop/apply-topbar.sh"
    fi
  fi

  if [ "${opt_with_grub}" = true ]; then
    echo ""
    echo "==> Applying HiDPI GRUB configuration (requires sudo)..."
    sudo bash "${REPO_ROOT}/system/grub-hidpi.sh"
  fi

  if [ "${opt_with_login}" = true ]; then
    echo ""
    echo "==> Syncing blurred desktop wallpaper to Login & Lock screens (requires sudo)..."
    sudo bash "${REPO_ROOT}/system/apply-login.sh"
  fi

  if [ "${opt_with_ethernet}" = true ]; then
    echo ""
    echo "==> Installing the Ethernet hardware switch for Quick Settings (requires sudo)..."
    sudo bash "${REPO_ROOT}/system/ethernet-switch.sh"
  fi

  echo ""
  echo "bioshock setup complete!"
  echo "  Customize visually: right-click any Bioshock widget -> Configure..."
  echo "  Override defaults:  ${REPO_ROOT}/bioshock.local.conf"
  echo "  Restore previous:   bash ${REPO_ROOT}/desktop/restore.sh"
}

main "$@"
