#!/usr/bin/env bash
set -euo pipefail

# Apply reproducible KDE Plasma 6 Wayland input & screen-edge defaults from bioshock.conf:
#   - Natural scrolling for touchpads and/or mice via KWin InputDevice D-Bus + kcminputrc
#     (dynamically detects devices at runtime — zero hardcoded vendor/product IDs in Git)
#   - Optional touchpad tap-to-click
#   - Tight KWin hot-corner trigger ratio (ElectricBorderCornerRatio=0.05)
#
# Usage:
#   bash ~/bioshock/desktop/apply-input.sh
#   MOUSE_NATURAL_SCROLL=false bash ~/bioshock/desktop/apply-input.sh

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

validate_bool "TOUCHPAD_NATURAL_SCROLL" "${TOUCHPAD_NATURAL_SCROLL}"
validate_bool "MOUSE_NATURAL_SCROLL" "${MOUSE_NATURAL_SCROLL}"
case "${TOUCHPAD_TAP_TO_CLICK}" in
  true|false|keep) ;;
  *) echo "Invalid TOUCHPAD_TAP_TO_CLICK='${TOUCHPAD_TAP_TO_CLICK}' (use true, false, or keep)" >&2; exit 1 ;;
esac

# 1. KWin hot-corner trigger zone ratio (strictly top-left corner, not 25% down the left side)
if command -v kwriteconfig6 >/dev/null 2>&1 && [ -n "${KWIN_CORNER_RATIO:-}" ]; then
  kwriteconfig6 --file kwinrc --group Windows --key ElectricBorderCornerRatio "${KWIN_CORNER_RATIO}"
  echo "Set KWin ElectricBorderCornerRatio=${KWIN_CORNER_RATIO}"
  if command -v qdbus6 >/dev/null 2>&1; then
    qdbus6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
  elif command -v qdbus-qt6 >/dev/null 2>&1; then
    qdbus-qt6 org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
  elif command -v busctl >/dev/null 2>&1; then
    busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure >/dev/null 2>&1 || true
  fi
fi

# 2. Live KWin Wayland libinput device configuration + persistent kcminputrc writes
if ! command -v busctl >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  echo "Warning: busctl or python3 not found; skipping live KWin input configuration." >&2
  exit 0
fi

python3 - "${TOUCHPAD_NATURAL_SCROLL}" "${MOUSE_NATURAL_SCROLL}" "${TOUCHPAD_TAP_TO_CLICK}" <<'PYEOF'
import json
import shutil
import subprocess
import sys

tp_natural = sys.argv[1] == "true"
mouse_natural = sys.argv[2] == "true"
tp_tap = sys.argv[3]  # "true" | "false" | "keep"
has_kwrite = shutil.which("kwriteconfig6") is not None


def run_busctl(*args):
    res = subprocess.run(
        ["busctl", "--user", *args],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        return None
    return res.stdout.strip()


raw_list = run_busctl(
    "--json=short",
    "get-property",
    "org.kde.KWin",
    "/org/kde/KWin/InputDevice",
    "org.kde.KWin.InputDeviceManager",
    "devicesSysNames",
)
if not raw_list:
    print("Warning: KWin InputDeviceManager not available (Wayland session running?).", file=sys.stderr)
    sys.exit(0)

try:
    devices = json.loads(raw_list).get("data", [])
except Exception as exc:
    print(f"Warning: failed to parse KWin device list: {exc}", file=sys.stderr)
    sys.exit(0)


def persist_libinput(vendor, product, name, key, bool_val):
    if not has_kwrite or not name:
        return
    subprocess.run(
        [
            "kwriteconfig6",
            "--file", "kcminputrc",
            "--group", "Libinput",
            "--group", str(vendor),
            "--group", str(product),
            "--group", str(name),
            "--key", key,
            "true" if bool_val else "false",
        ],
        check=False,
    )


updated = 0
for sysname in devices:
    path = f"/org/kde/KWin/InputDevice/{sysname}"
    raw_props = run_busctl(
        "--json=short",
        "call",
        "org.kde.KWin",
        path,
        "org.freedesktop.DBus.Properties",
        "GetAll",
        "s",
        "org.kde.KWin.InputDevice",
    )
    if not raw_props:
        continue

    try:
        parsed = json.loads(raw_props)
        pmap = parsed["data"][0] if isinstance(parsed.get("data"), list) and parsed["data"] else {}
    except Exception:
        continue

    def prop(key, default=None):
        val = pmap.get(key)
        if isinstance(val, dict) and "data" in val:
            return val["data"]
        return val if val is not None else default

    is_touchpad = bool(prop("touchpad", False))
    is_pointer = bool(prop("pointer", False))
    supports_nat = bool(prop("supportsNaturalScroll", False))
    supports_tap = bool(prop("supportsTapToClick", False))
    name = str(prop("name", "") or "")
    vendor = prop("vendor", 0)
    product = prop("product", 0)

    if not is_touchpad and not is_pointer:
        continue

    kind = "Touchpad" if is_touchpad else "Mouse/Pointer"

    if supports_nat:
        desired = tp_natural if is_touchpad else mouse_natural
        val_str = "true" if desired else "false"
        run_busctl(
            "set-property",
            "org.kde.KWin",
            path,
            "org.kde.KWin.InputDevice",
            "naturalScroll",
            "b",
            val_str,
        )
        persist_libinput(vendor, product, name, "NaturalScroll", desired)
        print(f"  {kind} [{sysname}] {name}: NaturalScroll={val_str}")
        updated += 1

    if is_touchpad and supports_tap and tp_tap in ("true", "false"):
        desired_tap = tp_tap == "true"
        run_busctl(
            "set-property",
            "org.kde.KWin",
            path,
            "org.kde.KWin.InputDevice",
            "tapToClick",
            "b",
            tp_tap,
        )
        persist_libinput(vendor, product, name, "TapToClick", desired_tap)
        print(f"  {kind} [{sysname}] {name}: TapToClick={tp_tap}")

if updated == 0:
    print("No pointer/touchpad devices supporting NaturalScroll were found.")
PYEOF

echo "Done."
