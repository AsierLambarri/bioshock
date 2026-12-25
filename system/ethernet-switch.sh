#!/usr/bin/env bash
set -euo pipefail

# Install (or remove) the Ethernet hardware switch used by Quick Settings and `bioshock-ethernet-switch`:
# switches the wired Ethernet chip fully off (removed from the PCI bus, so it uses no power) or back on, no password.
#
# Usage:
#   sudo bash ~/bioshock/system/ethernet-switch.sh            install (the Ethernet chip must be on at that moment)
#   sudo bash ~/bioshock/system/ethernet-switch.sh --remove   remove (switches the chip back on first)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="${SCRIPT_DIR}/ethernet"
CONF=/etc/bioshock/ethernet.conf
FILES=(/usr/local/sbin/bioshock-ethernet /usr/local/bin/bioshock-ethernet-switch
       /etc/systemd/system/bioshock-ethernet-on.service /etc/systemd/system/bioshock-ethernet-off.service
       /etc/polkit-1/rules.d/50-bioshock-ethernet.rules "${CONF}")

[ "$(id -u)" = 0 ] || { echo "Error: run with sudo." >&2; exit 1; }

if [ "${1:-}" = "--remove" ]; then
  if [ -x /usr/local/sbin/bioshock-ethernet ]; then /usr/local/sbin/bioshock-ethernet on || true; fi
  rm -f "${FILES[@]}"; rmdir /etc/bioshock 2>/dev/null || true
  systemctl daemon-reload
  echo "==> Ethernet hardware switch removed."
  exit 0
fi

# Find the wired PCI Ethernet chip (a network interface with a PCI device and no wireless directory).
eth=""
for n in /sys/class/net/*; do
  if [ -e "${n}/device" ] && [ ! -d "${n}/wireless" ] && [ "$(basename "$(readlink -f "${n}/device/subsystem")")" = pci ]; then
    eth="$(basename "$(readlink -f "${n}/device")")"; break
  fi
done
if [ -z "${eth}" ] && [ -r "${CONF}" ]; then
  echo "==> Ethernet chip is switched off right now: keeping the saved address from ${CONF}."
else
  [ -n "${eth}" ] || { echo "Error: no wired PCI Ethernet chip found (if it is switched off right now, switch it on and run this again)." >&2; exit 1; }
  dev="/sys/bus/pci/devices/${eth}"
  port="$(basename "$(dirname "$(readlink -f "${dev}")")")"
  case "$(cat "/sys/bus/pci/devices/${port}/class" 2>/dev/null)" in
    0x0604*) ;;
    *) echo "Error: the Ethernet chip ${eth} is not behind a PCIe port: not supported." >&2; exit 1 ;;
  esac
  mkdir -p /etc/bioshock
  printf '# Written by bioshock system/ethernet-switch.sh on %s\nETH=%s\nPORT=%s\nID="%s %s"\n' \
    "$(date +%F)" "${eth}" "${port}" "$(cat "${dev}/vendor")" "$(cat "${dev}/device")" > "${CONF}"
fi

install -m 755 "${SRC}/bioshock-ethernet" /usr/local/sbin/bioshock-ethernet
install -m 755 "${SRC}/bioshock-ethernet-switch" /usr/local/bin/bioshock-ethernet-switch
install -m 644 "${SRC}/bioshock-ethernet-on.service" /etc/systemd/system/bioshock-ethernet-on.service
install -m 644 "${SRC}/bioshock-ethernet-off.service" /etc/systemd/system/bioshock-ethernet-off.service
install -m 644 "${SRC}/50-bioshock-ethernet.rules" /etc/polkit-1/rules.d/50-bioshock-ethernet.rules
systemctl daemon-reload
echo "==> Ethernet hardware switch installed ($(sed -n 's/^ETH=//p' "${CONF}")): Quick Settings button + bioshock-ethernet-switch."
