#!/usr/bin/env bash
set -euo pipefail

# Sync the active KDE Plasma desktop wallpaper to Fedora's Plasma Login Manager
# (plasmalogin) — and optionally the KDE Lock Screen (kscreenlocker) — rendered
# as a world-readable, resolution-normalized Gaussian-blurred PNG.
#
# Why a rendered system copy?
#   1. User home directories on Fedora are mode 0700, so the `plasmalogin` system
#      greeter cannot read wallpapers inside ~/Downloads or ~/Pictures directly.
#   2. Formats like multi-layer/16-bit TIFF or JXL are flattened cleanly to 8-bit
#      sRGB PNG for instant Wayland greeter loading.
#   3. Zero personal wallpaper binaries are ever committed to Git — re-running
#      this script dynamically mirrors whatever desktop wallpaper you set.
#
# Usage:
#   sudo bash ~/bioshock/system/apply-login.sh
#   sudo bash ~/bioshock/system/apply-login.sh --blur 18
#   sudo bash ~/bioshock/system/apply-login.sh --blur 14 --dim 10
#   sudo bash ~/bioshock/system/apply-login.sh --no-lockscreen
#   sudo bash ~/bioshock/system/apply-login.sh --dry-run

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ -f "${REPO_ROOT}/bioshock.local.conf" ]; then
  # shellcheck source=/dev/null
  source "${REPO_ROOT}/bioshock.local.conf"
fi
# shellcheck source=/dev/null
source "${REPO_ROOT}/bioshock.conf"

DRY_RUN=false
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --blur)
      LOGIN_WALLPAPER_BLUR="${2:?Missing value for --blur}"
      shift 2
      ;;
    --dim)
      LOGIN_WALLPAPER_DIM="${2:?Missing value for --dim}"
      shift 2
      ;;
    --source)
      LOGIN_WALLPAPER_SOURCE="${2:?Missing value for --source}"
      shift 2
      ;;
    --output)
      LOGIN_WALLPAPER_OUTPUT="${2:?Missing value for --output}"
      shift 2
      ;;
    --no-lockscreen)
      LOGIN_SYNC_LOCKSCREEN="false"
      shift
      ;;
    --with-lockscreen)
      LOGIN_SYNC_LOCKSCREEN="true"
      shift
      ;;
    -h|--help)
      cat <<'EOF'
Usage: sudo bash ~/bioshock/system/apply-login.sh [OPTIONS]

Shares your current KDE Plasma desktop wallpaper to Fedora's Plasma Login Manager
(/etc/plasmalogin.conf) and KDE Lock Screen (~/.config/kscreenlockerrc) with a
smooth frosted Gaussian blur effect.

Options:
  --blur N           Gaussian blur sigma normalized to 1080p height (default: 14; 0 = sharp)
  --dim PCT          Optional darkening overlay 0-40% (default: 0)
  --source PATH      Override source image (default: desktop = auto-detect Plasma wallpaper)
  --output PATH      Output PNG path (default: /usr/share/backgrounds/bioshock/login-wallpaper.png)
  --no-lockscreen    Only update Plasma Login Manager (leave kscreenlockerrc untouched)
  --with-lockscreen  Also update ~/.config/kscreenlockerrc (default)
  --dry-run          Print resolved source, blur math, and targets without modifying files
  -h, --help         Show this help message
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Run with --help for usage." >&2
      exit 1
      ;;
  esac
done

if [ "${DRY_RUN}" = false ] && [ "$(id -u)" -ne 0 ]; then
  echo "Error: please run with sudo (e.g. sudo bash ${BASH_SOURCE[0]})." >&2
  exit 1
fi

for cmd in python3 kwriteconfig6; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "Error: required tool '${cmd}' not found." >&2
    exit 1
  fi
done

TARGET_USER="${SUDO_USER:-$(id -un)}"
TARGET_HOME="$(getent passwd "${TARGET_USER}" | cut -d: -f6 || true)"
if [ -z "${TARGET_HOME}" ] || [ ! -d "${TARGET_HOME}" ]; then
  echo "Error: could not resolve home directory for user '${TARGET_USER}'." >&2
  exit 1
fi

# Resolve the active desktop wallpaper file & FillMode from TARGET_USER's Plasma config
RESOLVED_INFO="$(python3 -B - "${TARGET_HOME}" "${LOGIN_WALLPAPER_SOURCE}" <<'PYEOF'
import os
import re
import sys
import urllib.parse

target_home = sys.argv[1]
source_arg = sys.argv[2].strip()

appletsrc = os.path.join(target_home, ".config", "plasma-org.kde.plasma.desktop-appletsrc")
kdeglobals = os.path.join(target_home, ".config", "kdeglobals")

IMG_EXTS = (".png", ".jpg", ".jpeg", ".webp", ".tif", ".tiff", ".jxl", ".avif", ".bmp")

def is_dark_theme():
    if not os.path.isfile(kdeglobals):
        return True
    try:
        with open(kdeglobals, "r", encoding="utf-8", errors="replace") as f:
            txt = f.read().lower()
        return "dark" in txt
    except OSError:
        return True

def resolve_kpackage_dir(dirpath, fragment=""):
    prefer_dark = (fragment == "dark") or (fragment != "light" and is_dark_theme())
    sub_order = ["contents/images_dark", "contents/images"] if prefer_dark else ["contents/images", "contents/images_dark"]
    for sub in sub_order:
        cand_dir = os.path.join(dirpath, sub)
        if not os.path.isdir(cand_dir):
            continue
        best = None
        best_area = -1
        for name in sorted(os.listdir(cand_dir)):
            full = os.path.join(cand_dir, name)
            if not os.path.isfile(full) or not name.lower().endswith(IMG_EXTS):
                continue
            m = re.match(r"^(\d+)x(\d+)", name)
            area = int(m.group(1)) * int(m.group(2)) if m else os.path.getsize(full)
            if area > best_area:
                best_area = area
                best = full
        if best:
            return best
    # Fallback: pick largest image directly inside dirpath
    best = None
    best_size = -1
    for root_d, _, files in os.walk(dirpath):
        for name in sorted(files):
            if name.lower().endswith(IMG_EXTS):
                full = os.path.join(root_d, name)
                sz = os.path.getsize(full)
                if sz > best_size:
                    best_size = sz
                    best = full
    return best

def clean_uri(raw):
    raw = raw.strip()
    frag = ""
    if "#" in raw:
        raw, frag = raw.rsplit("#", 1)
        frag = frag.strip().lower()
    if raw.startswith("file://"):
        raw = urllib.parse.unquote(raw[7:])
    else:
        raw = urllib.parse.unquote(raw)
    if raw.startswith("~/"):
        raw = os.path.join(target_home, raw[2:])
    return raw, frag

def parse_kconfig(path):
    sections = {}
    cur = None
    if not os.path.isfile(path):
        return sections
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            s = line.strip()
            if not s or s.startswith("#") or s.startswith(";"):
                continue
            if s.startswith("[") and s.endswith("]"):
                cur = s
                sections.setdefault(cur, {})
            elif cur is not None and "=" in s:
                k, v = s.split("=", 1)
                sections[cur][k.strip()] = v.strip()
    return sections

fill_mode = "2"
raw_image = ""

if source_arg and source_arg.lower() != "desktop":
    raw_image = source_arg
else:
    secs = parse_kconfig(appletsrc)
    desktops = []
    for header, kv in secs.items():
        m = re.fullmatch(r"\[Containments\]\[(\d+)\]", header)
        if not m:
            continue
        plugin = kv.get("plugin", "")
        if plugin not in ("org.kde.plasma.folder", "org.kde.plasma.desktop"):
            continue
        cid = int(m.group(1))
        try:
            screen = int(kv.get("lastScreen", "99"))
        except ValueError:
            screen = 99
        wplugin = kv.get("wallpaperplugin", "org.kde.image") or "org.kde.image"
        desktops.append((0 if screen == 0 else (1 if screen >= 0 else 2), screen, cid, wplugin))

    desktops.sort()
    for _, _, cid, wplugin in desktops:
        gen_hdr = f"[Containments][{cid}][Wallpaper][{wplugin}][General]"
        gen = secs.get(gen_hdr, {})
        img = gen.get("Image", "")
        if img:
            raw_image = img
            fill_mode = gen.get("FillMode", "2") or "2"
            break
        # Fallback: check org.kde.image even if wallpaperplugin was unset/different
        img_gen = secs.get(f"[Containments][{cid}][Wallpaper][org.kde.image][General]", {})
        if img_gen.get("Image", ""):
            raw_image = img_gen["Image"]
            fill_mode = img_gen.get("FillMode", "2") or "2"
            break

if not raw_image:
    sys.stderr.write(f"Error: could not find a desktop wallpaper in {appletsrc}\n")
    sys.exit(2)

path, frag = clean_uri(raw_image)
if os.path.isdir(path):
    resolved = resolve_kpackage_dir(path, frag)
    if not resolved:
        sys.stderr.write(f"Error: no image files found inside wallpaper directory: {path}\n")
        sys.exit(3)
    path = resolved

if not os.path.isfile(path):
    sys.stderr.write(f"Error: resolved wallpaper file does not exist: {path}\n")
    sys.exit(4)

print(f"{path}\t{fill_mode}")
PYEOF
)"

IFS=$'\t' read -r RESOLVED_SOURCE RESOLVED_FILL_MODE <<< "${RESOLVED_INFO}"

echo "Bioshock Login Wallpaper Sync:"
echo "  User:           ${TARGET_USER}"
echo "  Desktop source: ${RESOLVED_SOURCE}"
echo "  FillMode:       ${RESOLVED_FILL_MODE}"
echo "  Blur sigma:     ${LOGIN_WALLPAPER_BLUR} (normalized to 1080p height)"
echo "  Dim overlay:    ${LOGIN_WALLPAPER_DIM}%"
echo "  Output PNG:     ${LOGIN_WALLPAPER_OUTPUT}"
echo "  Login manager:  /etc/plasmalogin.conf"
echo "  Lock screen:    ${LOGIN_SYNC_LOCKSCREEN} (${TARGET_HOME}/.config/kscreenlockerrc)"

if [ "${DRY_RUN}" = true ]; then
  echo "[dry-run] Would render blurred wallpaper PNG and update /etc/plasmalogin.conf (and lock screen if enabled)."
  exit 0
fi

OUT_DIR="$(dirname "${LOGIN_WALLPAPER_OUTPUT}")"
mkdir -p "${OUT_DIR}"
chmod 0755 "${OUT_DIR}"

# Render the high-res sRGB blurred PNG atomically using ImageMagick 7 (preferred;
# handles 16-bit/CMYK/multi-layer TIFF & JXL cleanly) with Pillow as fallback.
python3 -B - "${RESOLVED_SOURCE}" "${LOGIN_WALLPAPER_OUTPUT}" "${LOGIN_WALLPAPER_BLUR}" "${LOGIN_WALLPAPER_DIM}" <<'PYEOF'
import os
import shutil
import subprocess
import sys
import tempfile

src = sys.argv[1]
dst = sys.argv[2]
blur_base = max(0.0, min(60.0, float(sys.argv[3])))
dim_pct = max(0.0, min(80.0, float(sys.argv[4])))

dst_dir = os.path.dirname(dst)
fd, tmp_path = tempfile.mkstemp(prefix=".login-wallpaper-", suffix=".png", dir=dst_dir)
os.close(fd)

def cleanup_tmp():
    try:
        if os.path.exists(tmp_path):
            os.remove(tmp_path)
    except OSError:
        pass

try:
    magick_bin = shutil.which("magick")
    if magick_bin:
        # Read frame [0] dimensions after EXIF orientation to compute resolution-independent sigma
        ident = subprocess.run(
            [magick_bin, f"{src}[0]", "-auto-orient", "-format", "%w %h", "info:"],
            capture_output=True, text=True, check=True
        ).stdout.strip().split()
        w, h = int(ident[0]), int(ident[1])
        scale = min(1.0, 3840.0 / max(w, h, 1))
        eff_h = max(1.0, h * scale)
        sigma = round(blur_base * (eff_h / 1080.0), 2)

        cmd = [
            magick_bin,
            f"{src}[0]",
            "-auto-orient",
            "-colorspace", "sRGB",
            "-alpha", "remove",
            "-alpha", "off",
            "-resize", "3840x3840>",
        ]
        if sigma > 0.05:
            # Separable 2-pass Gaussian blur (identical kernel to -gaussian-blur, ~30x faster)
            cmd += ["-blur", f"0x{sigma}"]
        if dim_pct > 0.05:
            cmd += ["-fill", "black", "-colorize", f"{dim_pct:.1f}%"]
        cmd += ["-depth", "8", "-strip", f"PNG24:{tmp_path}"]
        subprocess.run(cmd, check=True)
        print(f"  Rendered via ImageMagick ({w}x{h} -> sigma={sigma}px)")
    else:
        from PIL import Image, ImageFilter, ImageOps

        with Image.open(src) as im:
            im = ImageOps.exif_transpose(im)
            if im.mode != "RGB":
                im = im.convert("RGB")
            w, h = im.size
            if max(w, h) > 3840:
                im.thumbnail((3840, 3840), Image.Resampling.LANCZOS)
            eff_h = im.size[1]
            sigma = round(blur_base * (eff_h / 1080.0), 2)
            if sigma > 0.05:
                im = im.filter(ImageFilter.GaussianBlur(radius=sigma))
            if dim_pct > 0.05:
                black = Image.new("RGB", im.size, (0, 0, 0))
                im = Image.blend(im, black, dim_pct / 100.0)
            im.save(tmp_path, format="PNG", optimize=True)
        print(f"  Rendered via Pillow ({w}x{h} -> sigma={sigma}px)")

    os.chmod(tmp_path, 0o644)
    os.replace(tmp_path, dst)
except Exception:
    cleanup_tmp()
    raise
PYEOF

if command -v restorecon >/dev/null 2>&1; then
  restorecon -RF "${OUT_DIR}" >/dev/null 2>&1 || true
fi

# Configure Fedora Plasma Login Manager (/etc/plasmalogin.conf)
PLASMALOGIN_CONF="/etc/plasmalogin.conf"
if [ -f "${PLASMALOGIN_CONF}" ]; then
  # Keep a single initial pre-bioshock backup, plus avoid spamming backups on re-syncs
  if ! ls /etc/plasmalogin.conf.bioshock.bak.* >/dev/null 2>&1; then
    BACKUP_PATH="/etc/plasmalogin.conf.bioshock.bak.$(date +%Y%m%d-%H%M%S)"
    cp -a "${PLASMALOGIN_CONF}" "${BACKUP_PATH}"
    echo "  Saved backup:   ${BACKUP_PATH}"
  fi
fi

WALLPAPER_URI="file://${LOGIN_WALLPAPER_OUTPUT}"

kwriteconfig6 --file "${PLASMALOGIN_CONF}" \
  --group Greeter \
  --key WallpaperPlugin "org.kde.image"
kwriteconfig6 --file "${PLASMALOGIN_CONF}" \
  --group Greeter --group Wallpaper --group org.kde.image --group General \
  --key Image "${WALLPAPER_URI}"
kwriteconfig6 --file "${PLASMALOGIN_CONF}" \
  --group Greeter --group Wallpaper --group org.kde.image --group General \
  --key PreviewImage "${WALLPAPER_URI}"
kwriteconfig6 --file "${PLASMALOGIN_CONF}" \
  --group Greeter --group Wallpaper --group org.kde.image --group General \
  --key FillMode "${RESOLVED_FILL_MODE}"

chmod 0644 "${PLASMALOGIN_CONF}"
if command -v restorecon >/dev/null 2>&1; then
  restorecon -F "${PLASMALOGIN_CONF}" >/dev/null 2>&1 || true
fi

# Also sync user's KDE Lock Screen (~/.config/kscreenlockerrc) preserving user ownership
if [ "${LOGIN_SYNC_LOCKSCREEN}" = "true" ]; then
  LOCKSCREEN_RC="${TARGET_HOME}/.config/kscreenlockerrc"
  run_as_user() {
    if [ "${TARGET_USER}" != "root" ] && command -v runuser >/dev/null 2>&1; then
      runuser -u "${TARGET_USER}" -- env HOME="${TARGET_HOME}" XDG_CONFIG_HOME="${TARGET_HOME}/.config" "$@"
    elif [ "${TARGET_USER}" != "root" ] && command -v sudo >/dev/null 2>&1; then
      sudo -u "${TARGET_USER}" env HOME="${TARGET_HOME}" XDG_CONFIG_HOME="${TARGET_HOME}/.config" "$@"
    else
      "$@"
    fi
  }

  run_as_user kwriteconfig6 --file "${LOCKSCREEN_RC}" \
    --group Greeter \
    --key WallpaperPlugin "org.kde.image"
  run_as_user kwriteconfig6 --file "${LOCKSCREEN_RC}" \
    --group Greeter --group Wallpaper --group org.kde.image --group General \
    --key Image "${WALLPAPER_URI}"
  run_as_user kwriteconfig6 --file "${LOCKSCREEN_RC}" \
    --group Greeter --group Wallpaper --group org.kde.image --group General \
    --key PreviewImage "${WALLPAPER_URI}"
  run_as_user kwriteconfig6 --file "${LOCKSCREEN_RC}" \
    --group Greeter --group Wallpaper --group org.kde.image --group General \
    --key FillMode "${RESOLVED_FILL_MODE}"
fi

echo ""
echo "Login wallpaper synced successfully!"
echo "  Preview Login Screen (safe, no logout): /usr/libexec/plasma-login-greeter --test"
if [ "${LOGIN_SYNC_LOCKSCREEN}" = "true" ]; then
  echo "  Preview Lock Screen  (safe, no lock):   /usr/libexec/kscreenlocker_greet --testing"
fi
echo "  Re-sync anytime after changing wallpaper: sudo bash ${REPO_ROOT}/system/apply-login.sh"
