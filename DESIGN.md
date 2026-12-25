# bioshock · Design Specification & Roadmap

Target environment: **Fedora Linux 45 (KDE Plasma Desktop Edition)** · **Plasma 6.8.4** · **Wayland** · **14″ 2880×1800 HiDPI display**.

## Core Principles

1. **All choices parameterized, defaults clean:** Every size, gap, opacity, toggle, favorite list, and format lives in `bioshock.conf` as a configurable default—nothing hardcoded where avoidable.
2. **Visual personalization first:** Every custom Bioshock Plasmoid ships a native KDE **Right-click → Configure...** GUI (`config.qml` + `configGeneral.qml`), while `bioshock.conf` / `bioshock.local.conf` provide reproducible defaults.
3. **100% authentic Fedora-KDE Breeze & theme-adaptive:** Layouts may borrow clean ergonomics from GNOME/Ubuntu/Xfce, but every control uses native Plasma/Kirigami Breeze styling and semantic `Kirigami.Theme` roles so Light, Dark, Twilight, and custom color schemes update the whole desktop seamlessly.
4. **Reversible & reproducible:** Private timestamped backups live *outside* the repo (`~/.local/share/kde-backups/`). Scripts and `install.sh` are idempotent and safe to run via `curl -fsSL https://raw.githubusercontent.com/AsierLambarri/bioshock/main/install.sh | bash`. Zero secrets, tokens, or credentials in Git.

---

## 1. Primary Desktop Layout: Single Permanently-Floating Bottom Bar

*(An optional Top Bar script `desktop/apply-topbar.sh` remains in the repo, but the active design uses a single clean Bottom Bar tailored for a 14″ laptop screen.)*

| Property | Default | Configurable? |
| --- | --- | --- |
| Position | Bottom edge, full width (`fill`) | Yes |
| Floating behavior | **Always floating** (`BOTTOM_BAR_ALWAYS_FLOAT=true`) via `org.asier.bioshock.floatbar` — visible wallpaper gaps (`8px` bottom, `4px` top, `8px` sides) while maximized windows clip cleanly above the top gap | Yes (also editable in Panel Edit Mode) |
| Visual thickness | `44px` (`56px` total strut including top + bottom gaps) | Yes |
| Visibility | **Always Visible** (`hiding=none`) | Yes |
| Surface opacity | `97%` solid Breeze surface (`BOTTOM_BAR_FLOAT_OPACITY=97`) | Yes |
| Colors | Semantic Plasma/Kirigami theme roles (Light/Dark/accent reactive) | Always |

### Bottom Bar Zones (Left → Right)

1. **Bioshock Application Menu (`org.asier.bioshock.menu`)** — Keeps the exact stock Fedora `start-here` panel button and top thick active line (`DefaultCompactRepresentation`), opening a slim Fedora-KDE Breeze cascading Kicker menu with frecency-boosted KRunner search, Favorites + auto-learned **Frequent** suggestions (hybrid `KActivitiesStats` + 10-day decaying local frecency & prefix-affinity + passive window-open observer), cascading **Places ▸** submenu (1.5× hover delay), and a 5-icon Session & Power footer (**Lock · Log Out | Sleep · Restart · Shut Down**).
2. **Bioshock Pager (`org.asier.bioshock.pager`)** — Right next to the launcher, matching stock pager height (`boxHeightPercent=100`, `boxSpacing=1`):
   - Default **3** virtual desktops in 1 horizontal row.
   - Displays **at most 3** desktops at once with neutral bordered **`‹` / `›` overflow buttons** whenever more desktops exist.
   - **Modern Xfce styling:** Gray-on-gray boxes with darkened active desktop (`activeDarkenPercent=56`) and calm miniature window previews with desktop-scoped urgent highlights; optional desktop numbers off by default.
   - Click desktops/arrows or scroll to switch via KWin Wayland D-Bus.
3. **Bioshock Accordion Tasks (`org.asier.bioshock.tasks`)** — Native full-height (`CanFillArea`) flat Breeze task manager (`216px` tabs, 1–2 line cleaned titles, `36–38px` icons, all virtual desktops):
   - Closed pinned favorites (**Firefox → Konsole → Dolphin → Okular**) stay in fixed pinned order on the left; launching one hides its left icon and moves it into the alphabetically sorted opened-apps section on the right.
   - **Smart selective Accordion:** Up to 2 windows per app (`TASKS_UNGROUPED_MAX_WINDOWS=2`) stay as normal separate flat tabs when the bar has room, while 3+ windows become an Accordion; when the bar gets crowded, inactive 2-window apps selectively accordion from right to left (only as many as needed).
   - **Folded & Expanded Accordions:** Folded stacks render as 2 or 3 non-overlapping clipped layers with a mute-all speaker icon; active Accordions unfold inline (up to 4 tabs + `+N` overflow) inside a crisp `1px` Plasma-blue outer frame with a `3px` top indicator bar and per-window clickable speaker icons.
   - Gliding Wayland PipeWire hover window quickviews + middle-click / `Shift+click` new instance + `Ctrl+Click` close tab or folded Accordion + native Right-click Configure GUI.
4. **Native Margins Separator** + **Bioshock Permanent Float (`org.asier.bioshock.floatbar`)** (0px wide in normal use; reveals pin handle in Panel Edit Mode).
5. **Reserved extension slot** (`BOTTOM_BAR_RIGHT_WIDGETS`) + optional stripped 3rd-party tray (`BOTTOM_BAR_SHOW_APP_TRAY=false`).
6. **Google Authenticator (`org.asier.googleauthenticator`)** — Installed via `curl -fsSL https://raw.githubusercontent.com/AsierLambarri/google-auth/main/install.sh | bash`; bar icon aligned to `19px` with matching Breeze hover highlight (`17 × 23.8` popup).
7. **Bioshock Clipboard (`org.asier.bioshock.clipboard`)** — Compact Klipper history menu to the left of Quick Settings:
   - `19px` bar icon; popup matched pixel-for-pixel to Authenticator (`17.0 × 23.8` grid units).
   - Search filter, Starred-only header toggle, real image thumbnails & URL icons, and all 5 stock KDE row buttons on hover (**Invoke action**, **Show QR code** w/ Copy & drag-and-drop, **Edit contents**, **Remove**, **Star/Unstar**).
8. **Bioshock Quick Settings (`org.asier.bioshock.quicksettings`)** — Displays **Wi-Fi · Volume · Battery** directly on the bar (`20px` icons, `8px` spacing) and toggles open/closed natively with **`Win+S`** (`SHORTCUT_QUICKSETTINGS=Meta+S`):
   - **GlobalProtect VPN (`gp-vpn`)** installed via `curl -fsSL https://raw.githubusercontent.com/AsierLambarri/gp-vpn/main/install.sh | bash` and integrated inside Quick Settings; turns the bar **Wi-Fi icon Fedora-KDE blue** (`Kirigami.Theme.highlightColor`) when connected instead of adding another bar icon.
   - **Optional Ethernet hardware switch:** bioshock's own switch, installed with `install.sh --with-ethernet` (`system/ethernet-switch.sh`: switches the wired chip fully off/on through `bioshock-ethernet`, no password); shown whenever `/usr/local/sbin/bioshock-ethernet` is present (hidden cleanly otherwise); sits as a compact `~1/4`-width `network-wired-activated` orange/neutral switch between Wi-Fi (unchanged 50% width) and GP VPN (`~3/4` of the right half), leaving the overall panel dimensions unchanged.
   - **Battery icon & header:** Preserves Breeze's native green charger plug (`ColorScheme-PositiveText`) on the bar and header (omitting redundant `"Charging"` / `"On battery"` text), displaying equal-length `% · Xh Xm left/full · X.XW` (`1.5W` / `11W` / `123W`) estimates via UPower D-Bus + on-demand sysfs fallback inside a width-locked `PlasmoidHeading` (zero background polling when closed; 1.5s sysfs refresh while open).
   - Clicking or pressing `Win+S` opens one unified **KDE Breeze / Modern Xfce Quick Settings popup** (`19` grid units fixed width, switchable 3+2 Grid vs. Switch-List in Configure) with Volume, Screen Brightness (self-healing `Loader`), and Keyboard Backlight sliders, a compact 3-column top row (**Clamshell** — sets PowerDevil `LidAction=64` + `AutoSuspendAction=0` live over D-Bus; **Do Not Disturb**; **Stay Awake** — native `BatteryMonitor.InhibitionControl` blocking sleep, dimming, display off, and auto-lock indefinitely), and a 3×2 grid below (Wi-Fi, optional Ethernet switch + GlobalProtect VPN, Bluetooth, semantic-colored **Power Mode** [green Power Saver / neutral Balanced / orange Performance], Airplane Mode, Dark Mode).
9. **Bioshock Notifications & Calendar (`org.asier.bioshock.datetime`)** — Far right: monochrome bell/dot + `Dec 22 16:44` (`10pt`, 24h, Monday-first week, Do Not Disturb ON by default). Clicking opens an authentic Breeze **60% / 40%** (`43 × 24` grid units) side-by-side Notifications + Calendar popup with Pin/Keep Open & DND switch.

---

## 2. Workspaces, Input & Display Defaults

- **Virtual desktops:** 1 horizontal row of **3** desktops (`DESKTOPS_COUNT=3`, `DESKTOPS_ROWS=1`).
- **Input & Hot Corner (`desktop/apply-input.sh`):** Dynamic KWin Wayland natural scrolling for touchpads and external mice (`TOUCHPAD_NATURAL_SCROLL=true`, `MOUSE_NATURAL_SCROLL=true`, zero hardcoded hardware IDs) + tight top-left Overview hot corner (`KWIN_CORNER_RATIO=0.05`).
- **Global Shortcuts (`desktop/apply-shortcuts.sh`):** Dynamically tracks pinned taskbar slots (`launch-pinned-slot.py` + live `~/.local/state/bioshock/pinned-slots.json` sync): **`Win+1..9`** (`Meta+1..9`) focuses/unminimizes/switches-desktop to an open app (cycling windows when already focused) or launches it if closed; **`Win+Shift+1..9`** always opens a new window (auto-detecting the active XKB layout via `libxkbcommon` to bind Wayland consumed-Shift keysyms alongside `Meta+Shift+N`); **`Win+S`** (`SHORTCUT_QUICKSETTINGS=Meta+S`) toggles Quick Settings natively.
- **Touchpad gestures:** Native Plasma 6.8 Wayland 3-finger horizontal swipe (no external gesture daemons).
- **Display targets (upcoming stage):**
  - `2880×1800` @ **`155%`** scale
  - Default refresh rate: **`60 Hz`**
  - Default screen brightness: **`60%`** (`0.6`)
  - Animation speed: `AnimationDurationFactor=0.5`

---

## 3. Staged Build Plan

- **Stage 0 — Foundation & Rollback Safety** *(done)*: `.gitignore`, `bioshock.conf`, `SYSTEM_NOTES.md`, private backup/restore scripts (`desktop/backup.sh`, `desktop/restore.sh`).
- **Stage 1 — Single Permanently-Floating Bottom Bar, Custom Plasmoids, Input, Shortcuts & HiDPI GRUB** *(done)*: `menu` (Slim Kicker + Places + Footer + Hybrid Active Learning), `pager`, `tasks` (selective right-to-left Accordion + live pinned-slot sync), `floatbar`, `clipboard`, `quicksettings` (w/ `gp-vpn`, optional Ethernet hardware switch, green charging plug, symmetric `left`/`full` battery ETA & power draw, semantic Power Mode colors, Clamshell Mode, Stay Awake, `Win+S` toggle), `datetime` (60/40), `google-auth` (`19px` bar icon alignment), `desktop/apply-input.sh` (natural scroll + tight hot corner), `desktop/apply-shortcuts.sh` (`Win+1..9` / `Win+Shift+1..9` / `Win+S`), `system/grub-hidpi.sh`, and root `curl -fsSL .../install.sh | bash` package (`install.sh` + `plasmoids/install-external.sh`).
- **Stage 2 — Login Screen (`plasmalogin`) & Lock Screen (`kscreenlocker`)** *(done — blurred shared wallpaper)*: `system/apply-login.sh` dynamically resolves the active Plasma desktop wallpaper, renders a resolution-normalized Gaussian-blurred 8-bit sRGB PNG into `/usr/share/backgrounds/bioshock/login-wallpaper.png` (world-readable with SELinux context), and configures both `/etc/plasmalogin.conf` and `~/.config/kscreenlockerrc` (`install.sh --with-login`).
- **Stage 3 — Display & KWin Defaults**: Script `2880×1800 @ 155%`, `60 Hz`, default brightness, and KWin animation/shortcut polish.
- **Stage 4 — Theme Switching & Visual Polish**: Verify Light / Dark / custom color schemes across every widget, decoration, and GTK/Qt app.
- **Stage 5 — Applications Polish**: Codify Konsole, Dolphin, Firefox, and Okular under `apps/`.
- **Stage 6 — Remaining `system/` Scripts**: Codify US-English + European locale script under `system/`.
