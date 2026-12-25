#!/usr/bin/env bash
set -euo pipefail

# Configure KDE Plasma 6 global fixed-slot & Quick Settings shortcuts:
#   - Meta+1..9       : GNOME-style — focus/unminimize/cycle fixed slot N if open, launch if closed
#   - Meta+Shift+1..9 : Always open a brand-new window of fixed slot N
#   - Meta+S          : Toggle Bioshock Quick Settings open/closed
#
# Dynamically tracks whatever apps are pinned in Bioshock Accordion Tasks
# (regardless of whether an app is already open or closed). Applies LIVE over
# D-Bus without restarting KWin or logging out.
#
# Usage:
#   bash ~/bioshock/desktop/apply-shortcuts.sh
#   bash ~/bioshock/desktop/apply-shortcuts.sh --list
#   bash ~/bioshock/desktop/apply-shortcuts.sh --reset

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ -f "${REPO_ROOT}/bioshock.local.conf" ]; then
  # shellcheck source=/dev/null
  source "${REPO_ROOT}/bioshock.local.conf"
fi
# shellcheck source=/dev/null
source "${REPO_ROOT}/bioshock.conf"

MODE="apply"
for arg in "$@"; do
  case "${arg}" in
    --list)
      MODE="list"
      ;;
    --reset)
      MODE="reset"
      ;;
    -h|--help)
      cat <<'EOF'
Usage: bash ~/bioshock/desktop/apply-shortcuts.sh [--list | --reset]

Binds fixed-slot & Quick Settings global shortcuts:
  Meta+1..N        Focus/cycle app in fixed slot N if open, or launch if closed
  Meta+Shift+1..N  Always open a brand-new window of fixed slot N
  Meta+S           Toggle Quick Settings open/closed (SHORTCUT_QUICKSETTINGS)

Options:
  --list    Print current fixed slot -> app command resolution
  --reset   Remove Bioshock Meta+1..9 & Quick Settings shortcuts and restore stock Plasma defaults
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: ${arg}" >&2
      exit 1
      ;;
  esac
done

SLOT_COUNT="${SHORTCUT_PINNED_SLOTS_COUNT:-9}"
if ! [[ "${SLOT_COUNT}" =~ ^[1-9]$ ]]; then
  echo "Invalid SHORTCUT_PINNED_SLOTS_COUNT='${SLOT_COUNT}' (must be 1-9)" >&2
  exit 1
fi

INSTALLED_SCRIPT="${HOME}/.local/share/plasma/plasmoids/org.asier.bioshock.tasks/contents/scripts/launch-pinned-slot.py"
REPO_SCRIPT="${REPO_ROOT}/plasmoids/org.asier.bioshock.tasks/contents/scripts/launch-pinned-slot.py"

if [ -f "${REPO_SCRIPT}" ]; then
  mkdir -p "$(dirname "${INSTALLED_SCRIPT}")"
  cp -f "${REPO_SCRIPT}" "${INSTALLED_SCRIPT}"
  chmod +x "${INSTALLED_SCRIPT}"
fi

if [ ! -f "${INSTALLED_SCRIPT}" ]; then
  echo "Error: ${INSTALLED_SCRIPT} not found." >&2
  exit 1
fi

if [ "${MODE}" = "list" ]; then
  python3 -B "${INSTALLED_SCRIPT}" --list
  exit 0
fi

APP_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/applications"
mkdir -p "${APP_DIR}"

if [ "${MODE}" = "reset" ]; then
  echo "Restoring stock Plasma Meta+1..9 task manager shortcuts..."
  for n in $(seq 1 9); do
    rm -f "${APP_DIR}/bioshock-slot-${n}.desktop" "${APP_DIR}/bioshock-slot-new-${n}.desktop"
  done
  if command -v kbuildsycoca6 >/dev/null 2>&1; then
    kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
  fi
  python3 -B - <<'PYEOF'
import re
import shutil
import subprocess

gdbus = shutil.which("gdbus")
kwrite = shutil.which("kwriteconfig6")

def detect_key_sig():
    if not gdbus:
        return None
    try:
        out = subprocess.check_output(
            [gdbus, "introspect", "--session",
             "--dest", "org.kde.kglobalaccel",
             "--object-path", "/kglobalaccel"],
            text=True, stderr=subprocess.DEVNULL
        )
        m = re.search(
            r"setForeignShortcutKeys\s*\(\s*in\s+as\b[^,]*,\s*in\s+(a\(ai\)|ai)\b",
            out,
            re.DOTALL,
        )
        return m.group(1) if m else "a(ai)"
    except Exception:
        return None

sig = detect_key_sig()

for n in range(1, 10):
    desktop_id = f"bioshock-slot-{n}.desktop"
    new_desktop_id = f"bioshock-slot-new-{n}.desktop"
    keycode = 0x10000000 | (0x30 + n)
    if gdbus and sig:
        empty_keys = "@a(ai) []" if sig == "a(ai)" else "@ai []"
        one_key = f"[([{keycode}, 0, 0, 0],)]" if sig == "a(ai)" else f"[{keycode}]"
        for did, label in (
            (desktop_id, f"Bioshock Fixed Slot {n}"),
            (new_desktop_id, f"Bioshock Fixed Slot {n} (New Window)"),
        ):
            subprocess.run(
                [gdbus, "call", "--session",
                 "--dest", "org.kde.kglobalaccel",
                 "--object-path", "/kglobalaccel",
                 "--method", "org.kde.KGlobalAccel.setForeignShortcutKeys",
                 f"['{did}', '_launch', '{label}', '{label}']",
                 empty_keys],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )
            subprocess.run(
                [gdbus, "call", "--session",
                 "--dest", "org.kde.kglobalaccel",
                 "--object-path", "/kglobalaccel",
                 "--method", "org.kde.KGlobalAccel.unregister",
                 did, "_launch"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )
        subprocess.run(
            [gdbus, "call", "--session",
             "--dest", "org.kde.kglobalaccel",
             "--object-path", "/kglobalaccel",
             "--method", "org.kde.KGlobalAccel.setForeignShortcutKeys",
             f"['plasmashell', 'activate task manager entry {n}', 'plasmashell', 'Activate Task Manager Entry {n}']",
             one_key],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
    if kwrite:
        for did in (desktop_id, new_desktop_id):
            subprocess.run(
                [kwrite, "--file", "kglobalshortcutsrc",
                 "--group", "services", "--group", did,
                 "--key", "_launch", "--delete"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )
        subprocess.run(
            [kwrite, "--file", "kglobalshortcutsrc",
             "--group", "plasmashell",
             "--key", f"activate task manager entry {n}",
             f"Meta+{n},Meta+{n},Activate Task Manager Entry {n}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
print("Restored stock Meta+1..9 bindings.")
PYEOF
  # Also clear any Bioshock Quick Settings widget activation shortcut
  qdbus_bin="$(command -v qdbus6 || command -v qdbus-qt6 || command -v qdbus || true)"
  if [ -n "${qdbus_bin}" ]; then
    "${qdbus_bin}" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript '
      var allPanels = panels();
      for (var i = 0; i < allPanels.length; i++) {
        var ws = allPanels[i].widgets();
        for (var j = 0; j < ws.length; j++) {
          if (ws[j].type === "org.asier.bioshock.quicksettings") {
            ws[j].currentConfigGroup = ["General"];
            ws[j].writeConfig("defaultGlobalShortcut", "");
            ws[j].writeConfig("globalShortcutInitialized", true);
            ws[j].reloadConfig();
            try { ws[j].globalShortcut = ""; } catch (e) {}
          }
        }
      }
    ' >/dev/null 2>&1 || true
  fi
  exit 0
fi

if [ "${SHORTCUT_PINNED_SLOTS_ENABLED:-true}" != "true" ]; then
  echo "Skipping fixed-slot shortcuts (SHORTCUT_PINNED_SLOTS_ENABLED=${SHORTCUT_PINNED_SLOTS_ENABLED})."
  exit 0
fi

# 1 & 2. Generate hidden KDE Command Shortcut .desktop stubs (layout-aware for
#        KWin 6 Wayland's consumed-Shift keysyms on Meta+Shift+1..N), refresh
#        sycoca, clear conflicting [plasmashell] activate task manager entry 1..N,
#        and register Bioshock Fixed Slot 1..N LIVE over org.kde.KGlobalAccel D-Bus.
PYTHON_BIN="$(command -v python3)"
python3 -B - "${SLOT_COUNT}" "${INSTALLED_SCRIPT}" "${APP_DIR}" "${PYTHON_BIN}" <<'PYEOF'
import ctypes
import os
import re
import shutil
import subprocess
import sys
import time

slot_count = int(sys.argv[1])
launcher_script = sys.argv[2]
app_dir = sys.argv[3]
python_bin = sys.argv[4]

gdbus = shutil.which("gdbus")
kwrite = shutil.which("kwriteconfig6")
kbuild = shutil.which("kbuildsycoca6")

# Fallback Shift+1..9 characters for common XKB layouts if libxkbcommon is unavailable
FALLBACK_SHIFT_DIGITS = {
    "es":    '!"·$%&/()',
    "latam": '!"#$%&/()',
    "de":    '!"§$%&/()',
    "it":    '!"£$%&/()',
    "pt":    '!"#$%&/()',
    "se":    '!"#¤%&/()',
    "no":    '!"#¤%&/()',
    "dk":    '!"#¤%&/()',
    "fi":    '!"#¤%&/()',
    "gb":    '!"£$%^&*(',
    "us":    '!@#$%^&*(',
}


def detect_xkb_layout():
    """Detect active keyboard (layout, variant) for KWin Wayland consumed-Shift resolution."""
    # 1. Live KDE Plasma keyboard daemon via D-Bus
    if gdbus:
        try:
            list_out = subprocess.check_output(
                [gdbus, "call", "--session",
                 "--dest", "org.kde.keyboard",
                 "--object-path", "/Layouts",
                 "--method", "org.kde.KeyboardLayouts.getLayoutsList"],
                text=True, stderr=subprocess.DEVNULL
            )
            idx_out = subprocess.check_output(
                [gdbus, "call", "--session",
                 "--dest", "org.kde.keyboard",
                 "--object-path", "/Layouts",
                 "--method", "org.kde.KeyboardLayouts.getLayout"],
                text=True, stderr=subprocess.DEVNULL
            )
            layouts = re.findall(r"\('([^']*)',\s*'([^']*)',\s*'[^']*'\)", list_out)
            m_idx = re.search(r"(\d+)", idx_out)
            if layouts:
                idx = int(m_idx.group(1)) if m_idx else 0
                if 0 <= idx < len(layouts) and layouts[idx][0]:
                    return layouts[idx][0], layouts[idx][1]
        except Exception:
            pass

    # 2. KDE kxkbrc user config
    cfg_home = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    kxkbrc = os.path.join(cfg_home, "kxkbrc")
    if os.path.isfile(kxkbrc):
        try:
            layout_list, variant_list = "", ""
            with open(kxkbrc, "r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    s = line.strip()
                    if s.startswith("LayoutList="):
                        layout_list = s.split("=", 1)[1].strip()
                    elif s.startswith("VariantList="):
                        variant_list = s.split("=", 1)[1].strip()
            if layout_list:
                lay = layout_list.split(",")[0].strip()
                var = variant_list.split(",")[0].strip() if variant_list else ""
                if lay:
                    return lay, var
        except OSError:
            pass

    # 3. systemd-localed X11 keyboard config (/etc/X11/xorg.conf.d/00-keyboard.conf)
    xorg_kb = "/etc/X11/xorg.conf.d/00-keyboard.conf"
    if os.path.isfile(xorg_kb):
        try:
            lay, var = "", ""
            with open(xorg_kb, "r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    m_l = re.search(r'Option\s+"XkbLayout"\s+"([^"]+)"', line)
                    m_v = re.search(r'Option\s+"XkbVariant"\s+"([^"]+)"', line)
                    if m_l:
                        lay = m_l.group(1).split(",")[0].strip()
                    if m_v:
                        var = m_v.group(1).split(",")[0].strip()
            if lay:
                return lay, var
        except OSError:
            pass

    # 4. /etc/vconsole.conf KEYMAP fallback
    if os.path.isfile("/etc/vconsole.conf"):
        try:
            with open("/etc/vconsole.conf", "r", encoding="utf-8", errors="replace") as f:
                for line in f:
                    m = re.match(r'\s*KEYMAP\s*=\s*"?([a-zA-Z0-9_-]+)"?', line)
                    if m:
                        km = m.group(1).lower()
                        if km.startswith("uk"):
                            return "gb", ""
                        base = km.split("-")[0].split("_")[0]
                        if base:
                            return base, ""
        except OSError:
            pass

    return "us", ""


def resolve_shifted_digit_codepoints(layout, variant):
    """Return dict {1..9: unicode_codepoint} for Level-1 Shift+AE01..AE09 in the active XKB layout.

    On Wayland, KWin's Xkb::modifiersRelevantForGlobalShortcuts() marks Shift as consumed
    for non-letter symbols produced by Shift+1..9 (e.g. '!' '"' '·' '$' '%' '&' '/' '(' ')'
    on 'es', or '!@#$%^&*(' on 'us'), so KGlobalAccel receives Meta+<shifted_symbol> rather
    than Meta+Shift+<digit>.
    """
    result = {}
    try:
        lib = ctypes.CDLL("libxkbcommon.so.0")

        class XkbRuleNames(ctypes.Structure):
            _fields_ = [
                ("rules", ctypes.c_char_p),
                ("model", ctypes.c_char_p),
                ("layout", ctypes.c_char_p),
                ("variant", ctypes.c_char_p),
                ("options", ctypes.c_char_p),
            ]

        lib.xkb_context_new.argtypes = [ctypes.c_int]
        lib.xkb_context_new.restype = ctypes.c_void_p
        lib.xkb_context_unref.argtypes = [ctypes.c_void_p]
        lib.xkb_keymap_new_from_names.argtypes = [
            ctypes.c_void_p,
            ctypes.POINTER(XkbRuleNames),
            ctypes.c_int,
        ]
        lib.xkb_keymap_new_from_names.restype = ctypes.c_void_p
        lib.xkb_keymap_unref.argtypes = [ctypes.c_void_p]
        lib.xkb_keymap_key_get_syms_by_level.argtypes = [
            ctypes.c_void_p,
            ctypes.c_uint32,
            ctypes.c_uint32,
            ctypes.c_uint32,
            ctypes.POINTER(ctypes.POINTER(ctypes.c_uint32)),
        ]
        lib.xkb_keymap_key_get_syms_by_level.restype = ctypes.c_int
        lib.xkb_keysym_to_utf32.argtypes = [ctypes.c_uint32]
        lib.xkb_keysym_to_utf32.restype = ctypes.c_uint32

        ctx = lib.xkb_context_new(0)
        if ctx:
            try:
                names = XkbRuleNames(
                    rules=None,
                    model=None,
                    layout=layout.encode("utf-8") if layout else None,
                    variant=variant.encode("utf-8") if variant else None,
                    options=None,
                )
                keymap = lib.xkb_keymap_new_from_names(ctx, ctypes.byref(names), 0)
                if keymap:
                    try:
                        # EVDEV keycodes: <AE01>=10 .. <AE09>=18
                        for n in range(1, 10):
                            syms = ctypes.POINTER(ctypes.c_uint32)()
                            count = lib.xkb_keymap_key_get_syms_by_level(
                                keymap, 9 + n, 0, 1, ctypes.byref(syms)
                            )
                            if count > 0:
                                cp = int(lib.xkb_keysym_to_utf32(syms[0]))
                                # Latin-1 non-letter, non-digit symbols map 1:1 to Qt::Key
                                if 0x20 <= cp <= 0xFF and not chr(cp).isalnum():
                                    result[n] = cp
                    finally:
                        lib.xkb_keymap_unref(keymap)
            finally:
                lib.xkb_context_unref(ctx)
    except Exception:
        pass

    if len(result) < 9:
        fb = FALLBACK_SHIFT_DIGITS.get(layout, FALLBACK_SHIFT_DIGITS["us"])
        for n in range(1, 10):
            if n not in result and n - 1 < len(fb):
                cp = ord(fb[n - 1])
                if 0x20 <= cp <= 0xFF and not chr(cp).isalnum():
                    result[n] = cp
    return result


xkb_layout, xkb_variant = detect_xkb_layout()
shifted_cps = resolve_shifted_digit_codepoints(xkb_layout, xkb_variant)

# Write hidden KDE Command Shortcut .desktop stubs
for n in range(1, slot_count + 1):
    focus_desktop = os.path.join(app_dir, f"bioshock-slot-{n}.desktop")
    with open(focus_desktop, "w", encoding="utf-8") as f:
        f.write(
            "[Desktop Entry]\n"
            "Type=Application\n"
            f"Name=Bioshock Fixed Slot {n}\n"
            f"Comment=Focus or launch the app pinned in taskbar slot {n}\n"
            f'Exec={python_bin} -B "{launcher_script}" {n}\n'
            "Icon=preferences-system-windows\n"
            "NoDisplay=true\n"
            "StartupNotify=false\n"
            "X-KDE-GlobalAccel-CommandShortcut=true\n"
            f"X-KDE-Shortcuts=Meta+{n}\n"
        )

    cp = shifted_cps.get(n)
    x_kde_shortcuts = [f"Meta+Shift+{n}"]
    if cp is not None and chr(cp) != ",":
        x_kde_shortcuts.insert(0, f"Meta+{chr(cp)}")

    new_desktop = os.path.join(app_dir, f"bioshock-slot-new-{n}.desktop")
    with open(new_desktop, "w", encoding="utf-8") as f:
        f.write(
            "[Desktop Entry]\n"
            "Type=Application\n"
            f"Name=Bioshock Fixed Slot {n} (New Window)\n"
            f"Comment=Always open a brand-new window of the app pinned in taskbar slot {n}\n"
            f'Exec={python_bin} -B "{launcher_script}" --new-window {n}\n'
            "Icon=window-new\n"
            "NoDisplay=true\n"
            "StartupNotify=false\n"
            "X-KDE-GlobalAccel-CommandShortcut=true\n"
            f"X-KDE-Shortcuts={','.join(x_kde_shortcuts)}\n"
        )

# Remove any leftover stubs above slot_count
for n in range(slot_count + 1, 10):
    for prefix in ("bioshock-slot", "bioshock-slot-new"):
        try:
            os.remove(os.path.join(app_dir, f"{prefix}-{n}.desktop"))
        except OSError:
            pass

# Refresh KDE service cache so kglobalacceld immediately sees the .desktop files
if kbuild:
    subprocess.run([kbuild], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def introspect_kglobalaccel():
    if not gdbus:
        return None, None
    try:
        out = subprocess.check_output(
            [gdbus, "introspect", "--session",
             "--dest", "org.kde.kglobalaccel",
             "--object-path", "/kglobalaccel"],
            text=True, stderr=subprocess.DEVNULL
        )
        m_foreign = re.search(
            r"setForeignShortcutKeys\s*\(\s*in\s+as\b[^,]*,\s*in\s+(a\(ai\)|ai)\b",
            out,
            re.DOTALL,
        )
        m_set = re.search(
            r"setShortcutKeys\s*\(\s*in\s+as\b[^,]*,\s*in\s+(a\(ai\)|ai)\b",
            out,
            re.DOTALL,
        )
        return (
            m_foreign.group(1) if m_foreign else "a(ai)",
            m_set.group(1) if m_set else "a(ai)",
        )
    except Exception:
        return None, None


def format_keys(sig, keycodes):
    if sig == "a(ai)":
        if not keycodes:
            return "@a(ai) []"
        inner = ", ".join(f"([{kc}, 0, 0, 0],)" for kc in keycodes)
        return f"[{inner}]"
    if not keycodes:
        return "@ai []"
    return "[" + ", ".join(str(kc) for kc in keycodes) + "]"


def gdbus_call(method, *args):
    res = subprocess.run(
        [gdbus, "call", "--session",
         "--dest", "org.kde.kglobalaccel",
         "--object-path", "/kglobalaccel",
         "--method", f"org.kde.KGlobalAccel.{method}",
         *args],
        capture_output=True, text=True
    )
    return res.returncode == 0, res.stdout.strip(), res.stderr.strip()


foreign_sig, set_sig = introspect_kglobalaccel()

# Brief pause so kbuildsycoca6 update propagates to kglobalacceld
time.sleep(0.25)

live_focus_ok = 0
live_new_ok = 0


def bind_desktop_shortcut(desktop_id, label, keycodes, key_strs):
    action = f"['{desktop_id}', '_launch', '{label}', '{label}']"
    bound = False
    if gdbus and set_sig:
        gdbus_call("doRegister", action)
        # flags=6 -> KGlobalAccel::SetPresent (2) | KGlobalAccel::NoAutoloading (4)
        ok, out, _ = gdbus_call("setShortcutKeys", action, format_keys(set_sig, keycodes), "6")
        if ok and any(str(kc) in out for kc in keycodes):
            bound = True
        elif foreign_sig:
            ok2, _, _ = gdbus_call("setForeignShortcutKeys", action, format_keys(foreign_sig, keycodes))
            if ok2:
                ok3, out3, _ = gdbus_call("shortcutKeys", action)
                if ok3 and any(str(kc) in out3 for kc in keycodes):
                    bound = True
    if not bound and kwrite:
        joined = "\t".join(key_strs)
        subprocess.run(
            [kwrite, "--file", "kglobalshortcutsrc",
             "--group", "services", "--group", desktop_id,
             "--key", "_launch", f"{joined},none,{label}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
    return bound


for n in range(1, slot_count + 1):
    # Qt::MetaModifier (0x10000000) | Qt::Key_1..9 (0x31..0x39)
    keycode = 0x10000000 | (0x30 + n)
    # Qt::MetaModifier | Qt::ShiftModifier (0x02000000) | Qt::Key_1..9
    shift_digit_kc = 0x12000000 | (0x30 + n)

    shift_keycodes = []
    shift_strs = []
    cp = shifted_cps.get(n)
    if cp is not None:
        # KWin Wayland consumed-Shift binding (e.g. Meta+!, Meta+", Meta+· on 'es')
        shift_keycodes.append(0x10000000 | cp)
        shift_strs.append(f"Meta+{chr(cp)}")
    shift_keycodes.append(shift_digit_kc)
    shift_strs.append(f"Meta+Shift+{n}")

    plasma_action = f"['plasmashell', 'activate task manager entry {n}', 'plasmashell', 'Activate Task Manager Entry {n}']"

    # Step A: Clear conflicting stock Plasma task manager Meta+N binding
    cleared_live = False
    if gdbus and foreign_sig:
        cleared_live, _, _ = gdbus_call("setForeignShortcutKeys", plasma_action, format_keys(foreign_sig, []))
    if not cleared_live and kwrite:
        subprocess.run(
            [kwrite, "--file", "kglobalshortcutsrc",
             "--group", "plasmashell",
             "--key", f"activate task manager entry {n}",
             f"none,Meta+{n},Activate Task Manager Entry {n}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )

    # Step B: Bind Meta+N (focus/cycle or launch) and Meta+Shift+N (always new window) live
    if bind_desktop_shortcut(f"bioshock-slot-{n}.desktop", f"Bioshock Fixed Slot {n}", [keycode], [f"Meta+{n}"]):
        live_focus_ok += 1
    if bind_desktop_shortcut(f"bioshock-slot-new-{n}.desktop", f"Bioshock Fixed Slot {n} (New Window)", shift_keycodes, shift_strs):
        live_new_ok += 1

shifted_preview = " ".join(chr(shifted_cps[n]) for n in range(1, slot_count + 1) if n in shifted_cps)
layout_desc = f"{xkb_layout}({xkb_variant})" if xkb_variant else xkb_layout
print(f"Detected keyboard layout: {layout_desc} (Wayland Shift+1..{slot_count}: {shifted_preview})")
print(f"Registered Meta+1..{slot_count} ({live_focus_ok}/{slot_count} live) and Meta+Shift+1..{slot_count} ({live_new_ok}/{slot_count} live).")
if live_focus_ok < slot_count or live_new_ok < slot_count:
    print("Note: any non-live entries were written to kglobalshortcutsrc and will activate on next login.")

print("")
print("Current fixed-slot mapping:")
subprocess.run([sys.executable, "-B", launcher_script, "--list"], check=False)
PYEOF

# 3. Bind Quick Settings toggle shortcut (default: Meta+S) natively on the live widget
if [ -n "${SHORTCUT_QUICKSETTINGS:-}" ]; then
  # Clear any stale removed-widget entry in kglobalshortcutsrc holding the same shortcut
  python3 -B - "${SHORTCUT_QUICKSETTINGS}" <<'PYEOF'
import os
import re
import shutil
import subprocess
import sys

target_shortcut = sys.argv[1].strip()
home = os.path.expanduser("~")
cfg_home = os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config")
applets_rc = os.path.join(cfg_home, "plasma-org.kde.plasma.desktop-appletsrc")
shortcuts_rc = os.path.join(cfg_home, "kglobalshortcutsrc")

# Find currently active quicksettings applet ID(s)
active_qs_ids = set()
if os.path.isfile(applets_rc):
    cur = None
    with open(applets_rc, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            s = line.strip()
            if s.startswith("[") and s.endswith("]"):
                cur = s
            elif cur and s == "plugin=org.asier.bioshock.quicksettings":
                m = re.fullmatch(r"\[Containments\]\[\d+\]\[Applets\]\[(\d+)\]", cur)
                if m:
                    active_qs_ids.add(m.group(1))

# Clear stale 'activate widget <oldId>' entries holding target_shortcut
stale_entries = []
if os.path.isfile(shortcuts_rc):
    in_plasma = False
    with open(shortcuts_rc, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            s = line.strip()
            if s.startswith("[") and s.endswith("]"):
                in_plasma = (s == "[plasmashell]")
                continue
            if not in_plasma or "=" not in s:
                continue
            k, v = s.split("=", 1)
            m = re.fullmatch(r"activate widget (\d+)", k.strip())
            if not m:
                continue
            wid = m.group(1)
            if wid in active_qs_ids:
                continue
            parts = v.split(",", 2)
            if parts and parts[0].strip().lower() == target_shortcut.lower():
                friendly = parts[2].strip() if len(parts) > 2 else k.strip()
                stale_entries.append((k.strip(), friendly))

gdbus = shutil.which("gdbus")
kwrite = shutil.which("kwriteconfig6")
for key, friendly in stale_entries:
    if gdbus:
        subprocess.run(
            [gdbus, "call", "--session",
             "--dest", "org.kde.kglobalaccel",
             "--object-path", "/kglobalaccel",
             "--method", "org.kde.KGlobalAccel.setForeignShortcutKeys",
             f"['plasmashell', '{key}', 'plasmashell', '{friendly}']",
             "@a(ai) []"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
    if kwrite:
        subprocess.run(
            [kwrite, "--file", "kglobalshortcutsrc",
             "--group", "plasmashell",
             "--key", key, f"none,none,{friendly}"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
PYEOF

  qdbus_bin="$(command -v qdbus6 || command -v qdbus-qt6 || command -v qdbus || true)"
  qs_js="
    var found = 0;
    var allPanels = panels();
    for (var i = 0; i < allPanels.length; i++) {
      var ws = allPanels[i].widgets();
      for (var j = 0; j < ws.length; j++) {
        if (ws[j].type === \"org.asier.bioshock.quicksettings\") {
          ws[j].currentConfigGroup = [\"General\"];
          ws[j].writeConfig(\"defaultGlobalShortcut\", \"${SHORTCUT_QUICKSETTINGS}\");
          ws[j].writeConfig(\"globalShortcutInitialized\", false);
          ws[j].reloadConfig();
          try { ws[j].globalShortcut = \"${SHORTCUT_QUICKSETTINGS}\"; } catch (e) {}
          found++;
        }
      }
    }
    print(\"Quick Settings toggle shortcut set to ${SHORTCUT_QUICKSETTINGS} (widgets updated: \" + found + \")\");
  "
  if [ -n "${qdbus_bin}" ]; then
    "${qdbus_bin}" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "${qs_js}" || true
  elif command -v busctl >/dev/null 2>&1; then
    busctl --user call org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell evaluateScript s "${qs_js}" >/dev/null || true
  fi
fi
