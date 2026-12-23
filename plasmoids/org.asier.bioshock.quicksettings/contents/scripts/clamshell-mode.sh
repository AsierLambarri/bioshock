#!/usr/bin/env bash
set -euo pipefail

# Bioshock Clamshell Mode helper for KDE Plasma 6 PowerDevil.
#
# Enabling Clamshell Mode:
#   - Saves existing LidAction & AutoSuspendAction values from ~/.config/powerdevilrc
#     to ~/.local/state/bioshock/clamshell-backup.env (once, never clobbering backup).
#   - Sets LidAction=64 (PowerDevil::PowerButtonAction::TurnOffScreen) and
#     AutoSuspendAction=0 (NoAction) across AC, Battery, and LowBattery profiles so
#     closing the lid powers down the display while all tasks continue running.
#   - Restarts plasma-powerdevil.service so the new lid/suspend policy applies live.
#
# Disabling Clamshell Mode:
#   - Restores the saved powerdevilrc keys (deleting keys that were originally unset
#     so PowerDevil falls back cleanly to its default Sleep action) and reloads PowerDevil.
#
# Usage: clamshell-mode.sh status | on | off | toggle

STATE_DIR="${XDG_STATE_HOME:-${HOME}/.local/state}/bioshock"
BACKUP_FILE="${STATE_DIR}/clamshell-backup.env"
LID_TURN_OFF_SCREEN="64"
AUTO_SUSPEND_NONE="0"
PROFILES=(AC Battery LowBattery)

read_pd_key() {
  local profile="$1"
  local key="$2"
  kreadconfig6 --file powerdevilrc --group "${profile}" --group SuspendAndShutdown --key "${key}" --default "__UNSET__"
}

write_pd_key() {
  local profile="$1"
  local key="$2"
  local val="$3"
  if [ "${val}" = "__UNSET__" ] || [ -z "${val}" ]; then
    kwriteconfig6 --file powerdevilrc --group "${profile}" --group SuspendAndShutdown --key "${key}" --delete
  else
    kwriteconfig6 --file powerdevilrc --group "${profile}" --group SuspendAndShutdown --key "${key}" "${val}"
  fi
}

is_clamshell_active() {
  local ac_lid bat_lid
  ac_lid="$(read_pd_key AC LidAction)"
  bat_lid="$(read_pd_key Battery LidAction)"
  [ "${ac_lid}" = "${LID_TURN_OFF_SCREEN}" ] && [ "${bat_lid}" = "${LID_TURN_OFF_SCREEN}" ]
}

reload_powerdevil() {
  # Reload PowerDevil's powerdevilrc live in-place over D-Bus without restarting
  # plasma-powerdevil.service (restarting the daemon drops org.kde.ScreenBrightness
  # and causes brightness sliders to disappear).
  local reloaded=false
  if command -v busctl >/dev/null 2>&1; then
    if busctl --user call org.kde.Solid.PowerManagement \
      /org/kde/Solid/PowerManagement \
      org.kde.Solid.PowerManagement reparseConfiguration >/dev/null 2>&1; then
      reloaded=true
    fi
    if busctl --user call org.kde.Solid.PowerManagement \
      /org/kde/Solid/PowerManagement \
      org.kde.Solid.PowerManagement refreshStatus >/dev/null 2>&1; then
      reloaded=true
    fi
  else
    local qdbus_bin
    qdbus_bin="$(command -v qdbus6 || command -v qdbus-qt6 || command -v qdbus || true)"
    if [ -n "${qdbus_bin}" ]; then
      if "${qdbus_bin}" org.kde.Solid.PowerManagement \
        /org/kde/Solid/PowerManagement \
        org.kde.Solid.PowerManagement.reparseConfiguration >/dev/null 2>&1; then
        reloaded=true
      fi
      if "${qdbus_bin}" org.kde.Solid.PowerManagement \
        /org/kde/Solid/PowerManagement \
        org.kde.Solid.PowerManagement.refreshStatus >/dev/null 2>&1; then
        reloaded=true
      fi
    fi
  fi

  if [ "${reloaded}" = false ] && command -v systemctl >/dev/null 2>&1; then
    systemctl --user restart plasma-powerdevil.service >/dev/null 2>&1 || true
  fi
}

enable_clamshell() {
  mkdir -p "${STATE_DIR}"

  if ! is_clamshell_active && [ ! -f "${BACKUP_FILE}" ]; then
    {
      for p in "${PROFILES[@]}"; do
        printf 'ORIG_%s_LID=%q\n' "${p}" "$(read_pd_key "${p}" LidAction)"
        printf 'ORIG_%s_AUTOSUSPEND=%q\n' "${p}" "$(read_pd_key "${p}" AutoSuspendAction)"
      done
    } > "${BACKUP_FILE}"
  fi

  for p in "${PROFILES[@]}"; do
    write_pd_key "${p}" LidAction "${LID_TURN_OFF_SCREEN}"
    write_pd_key "${p}" AutoSuspendAction "${AUTO_SUSPEND_NONE}"
  done

  reload_powerdevil
  printf '{"ok":true,"active":true}\n'
}

disable_clamshell() {
  if [ -f "${BACKUP_FILE}" ]; then
    # shellcheck source=/dev/null
    source "${BACKUP_FILE}"
    for p in "${PROFILES[@]}"; do
      local lid_var="ORIG_${p}_LID"
      local auto_var="ORIG_${p}_AUTOSUSPEND"
      write_pd_key "${p}" LidAction "${!lid_var:-__UNSET__}"
      write_pd_key "${p}" AutoSuspendAction "${!auto_var:-__UNSET__}"
    done
    rm -f "${BACKUP_FILE}"
  else
    for p in "${PROFILES[@]}"; do
      write_pd_key "${p}" LidAction "__UNSET__"
      write_pd_key "${p}" AutoSuspendAction "__UNSET__"
    done
  fi

  reload_powerdevil
  printf '{"ok":true,"active":false}\n'
}

if ! command -v kreadconfig6 >/dev/null 2>&1 || ! command -v kwriteconfig6 >/dev/null 2>&1; then
  printf '{"ok":false,"active":false,"error":"kreadconfig6/kwriteconfig6 not found"}\n'
  exit 1
fi

case "${1:-status}" in
  status)
    if is_clamshell_active; then
      printf '{"ok":true,"active":true}\n'
    else
      printf '{"ok":true,"active":false}\n'
    fi
    ;;
  on)
    enable_clamshell
    ;;
  off)
    disable_clamshell
    ;;
  toggle)
    if is_clamshell_active; then
      disable_clamshell
    else
      enable_clamshell
    fi
    ;;
  *)
    printf '{"ok":false,"active":false,"error":"unknown subcommand"}\n'
    exit 1
    ;;
esac
