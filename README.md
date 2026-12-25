# bioshock

> Reproducible Fedora KDE Plasma 6 desktop setup — permanently-floating Breeze Bottom Bar, custom QML Plasmoids, external applet integrations, and system tweaks.

*(Named **bioshock** because KDE Plasma widgets are called **Plasmoids**.)*

## Quick Install

Install (or update) directly on Fedora KDE Plasma 6:

```bash
curl -fsSL https://raw.githubusercontent.com/AsierLambarri/bioshock/main/install.sh | bash
```

What this does automatically:
1. Clones (or safely fast-forward updates) `~/bioshock`.
2. Saves a private timestamped KDE rollback snapshot in `~/.local/share/kde-backups/`.
3. Installs/updates the external personal Plasmoids via their official installers (configurable in [`bioshock.conf`](bioshock.conf)):
   - [`google-auth`](https://github.com/AsierLambarri/google-auth) (`curl -fsSL https://raw.githubusercontent.com/AsierLambarri/google-auth/main/install.sh | bash`) — placed directly on the bar and aligned to `19px`
   - [`gp-vpn`](https://github.com/AsierLambarri/gp-vpn) (`curl -fsSL https://raw.githubusercontent.com/AsierLambarri/gp-vpn/main/install.sh | bash`) — integrated directly into Quick Settings (turns the bar Wi-Fi icon Fedora-KDE blue when connected, without adding an extra icon)
4. Installs all custom Bioshock QML Plasmoids, configures KWin virtual desktops (3 desktops, 1 row) + input/hot-corner defaults, builds the permanently-floating Bottom Bar, and binds GNOME-style fixed-slot (`Win+1..9`, `Win+Shift+1..9`) & Quick Settings (`Win+S`) global shortcuts.

### Installer Options

Pass flags either locally (`bash ~/bioshock/install.sh ...`) or through `curl`:

```bash
# Refresh google-auth & gp-vpn from GitHub and re-apply bioshock
curl -fsSL https://raw.githubusercontent.com/AsierLambarri/bioshock/main/install.sh | bash -s -- --update-external

# Install without external google-auth / gp-vpn applets
curl -fsSL https://raw.githubusercontent.com/AsierLambarri/bioshock/main/install.sh | bash -s -- --skip-external

# Also install the Ethernet hardware switch shown in Quick Settings (sudo; the chip must be on)
bash ~/bioshock/install.sh --with-ethernet

# Restore your previous KDE Plasma layout from the latest backup
bash ~/bioshock/install.sh --restore
```

Run `bash ~/bioshock/install.sh --help` for all flags.

## What You Get

A clean, 100% Light/Dark theme-adaptive **single permanently-floating Bottom Bar** (authentic Fedora-KDE Breeze styling with modern Xfce compactness, visible wallpaper gaps on all 4 edges, maximized windows clipping cleanly above the bar):

Left → Right:
1. **`org.asier.bioshock.menu`** — Slim Fedora-KDE Breeze cascading application menu (keeps the exact stock Fedora `start-here` panel button and top thick active line) with live frecency-boosted KRunner search, Favorites + auto-learned **Frequent** suggestions (10-day exponential decay trained from menu launches, prefix affinity, KDE Popular, and passive window opens across all desktops), cascading **Places ▸** submenu (1.5× hover delay to prevent accidental flashes), and a 5-icon Session & Power footer (**Lock · Log Out | Sleep · Restart · Shut Down**)
2. **`org.asier.bioshock.pager`** — Modern Xfce-style virtual desktop pager (gray-on-gray with darkened active well, miniature windows with desktop-scoped urgent highlights, max 3 visible + `<` / `>` overflow arrows, click & scroll navigation)
3. **`org.asier.bioshock.tasks`** — Bioshock Accordion Tasks in native full-height flat Breeze style: closed pinned favorites (`Firefox`, `Konsole`, `Dolphin`, `Okular`) stay in fixed pinned order on the left and move alphabetically into the opened-apps section on the right when launched; up to 2 windows per app stay separate tabs when space allows while 3+ windows become Accordions (and when crowded, 2-window apps selectively accordion right-to-left only as needed); folded stacks use clean 1–2–3 layers, active Accordions unfold inline inside a Plasma-blue Breeze frame with per-window clickable audio mute indicators, gliding PipeWire hover previews, `Shift+Click` / middle-click new window, and `Ctrl+Click` close
4. **`org.asier.bioshock.floatbar`** — Keeps the bar permanently floating with configurable wallpaper gaps & opacity while maximized windows clip cleanly above it (0px wide in normal use; editable in Panel Edit Mode)
5. **Google Authenticator** (`org.asier.googleauthenticator`) — 2FA codes right on the bar (`19px` icon, `17 × 23.8` popup)
6. **`org.asier.bioshock.clipboard`** — Compact Klipper history menu matched to Authenticator's `17 × 23.8` size, with all 5 KDE row actions on hover (Invoke Action, QR Code, Edit, Remove, Star + Starred filter)
7. **`org.asier.bioshock.quicksettings`** — `Wi-Fi · Volume · Battery` (with Breeze green charging plug on bar, blue Wi-Fi indicator when GlobalProtect VPN is active, and **`Win+S`** global toggle) opening one unified KDE Breeze / Modern Xfce Quick Settings popup (`19` grid units fixed width) with an icon-only battery header (`XX% · Xh Xm left/full · X.XW`, using UPower + on-demand sysfs fallback), Volume / Brightness / Keyboard Backlight sliders, a compact 3-column mode row (**Clamshell** · **Do Not Disturb** · **Stay Awake** via native PowerDevil/ScreenSaver inhibition), and a 3×2 toggle grid (Wi-Fi, optional compact orange/neutral Ethernet hardware switch (`install.sh --with-ethernet`) alongside GlobalProtect VPN, Bluetooth, semantic-colored Power Mode [green Power Saver / neutral Balanced / orange Performance], Airplane Mode, Dark Mode)
8. **`org.asier.bioshock.datetime`** — Unified Notifications + Calendar button (`Dec 22 16:44`, Do Not Disturb default) opening a 60/40 side-by-side Notifications + Calendar Breeze popup

Every custom Bioshock Plasmoid includes a native KDE **Right-click → Configure...** GUI, and all script defaults live in [`bioshock.conf`](bioshock.conf) (override privately in an untracked `bioshock.local.conf`).

## Documentation

- [`DESIGN.md`](DESIGN.md) — Desktop specification, component architecture, and staged roadmap.
- [`SYSTEM_NOTES.md`](SYSTEM_NOTES.md) — Base OS setup notes (Fedora 45 KDE, Slimbook Executive 14 driver trim, HiDPI GRUB, US-English + European locale).

## Repository Structure

```text
bioshock/
├── README.md
├── DESIGN.md
├── SYSTEM_NOTES.md
├── bioshock.conf                          # Central defaults (sizes, gaps, opacity, toggles)
├── install.sh                             # curl | bash & local staged installer
├── desktop/
│   ├── backup.sh                          # Private timestamped rollback snapshot (~/.local/share/kde-backups)
│   ├── restore.sh                         # Full clean restore from a snapshot
│   ├── apply-bottombar.sh                 # Idempotent single permanently-floating Bottom Bar builder
│   ├── apply-input.sh                     # Dynamic KWin Wayland natural scroll + tight hot-corner ratio
│   ├── apply-shortcuts.sh                 # GNOME-style Win+1..9 / Win+Shift+1..9 fixed-slot & Win+S shortcuts
│   ├── apply-bottom-pager.sh              # Standalone helper to swap only the stock pager
│   ├── apply-topbar.sh                    # Optional Top Bar builder
│   └── remove-topbar.sh                   # Cleanly remove optional Top Bar
├── system/
│   ├── grub-hidpi.sh                      # Reproducible native HiDPI GRUB (gfxterm + 32px .pf2 font)
│   └── apply-login.sh                     # Sync blurred desktop wallpaper to plasmalogin & kscreenlocker
└── plasmoids/
    ├── install-plasmoids.sh               # Install/upgrade custom Bioshock Plasma 6 Plasmoids
    ├── install-external.sh                # curl-based installer for google-auth & gp-vpn + icon alignment
    ├── org.asier.bioshock.menu/           # Slim Fedora-KDE Kicker menu w/ Places, footer bar & frecency learning
    ├── org.asier.bioshock.pager/          # Max-3 modern Xfce-style workspace switcher
    ├── org.asier.bioshock.tasks/          # Flat Breeze selective Accordion task manager w/ 1-2-3 stacks & audio mute
    ├── org.asier.bioshock.floatbar/       # Permanent floating bar helper (gaps + opacity)
    ├── org.asier.bioshock.clipboard/      # Compact Klipper popup with Edit, QR, Action, Star, Remove
    ├── org.asier.bioshock.quicksettings/  # Unified KDE Breeze Quick Settings + GP VPN + Clamshell + live power draw
    ├── org.asier.bioshock.datetime/       # Unified 60/40 Notifications & Calendar popup
    └── org.asier.bioshock.notifications/  # Standalone minimal Notifications Plasmoid
```

## Status

- [x] Base Fedora 45 KDE system trimmed & configured ([`SYSTEM_NOTES.md`](SYSTEM_NOTES.md))
- [x] Repo foundation (`bioshock.conf`, `.gitignore`, `desktop/backup.sh` & `restore.sh`)
- [x] Single permanently-floating Bottom Bar (`apply-bottombar.sh` + `org.asier.bioshock.floatbar`)
- [x] Custom Plasmoids (`menu` w/ frecency learning, `pager`, `tasks` selective Accordion, `clipboard`, `quicksettings` w/ `gp-vpn`, Clamshell Mode & live power draw, `datetime` 60/40)
- [x] Input & hot-corner defaults (`desktop/apply-input.sh`: dynamic natural scrolling + `ElectricBorderCornerRatio=0.05`)
- [x] Global shortcuts (`desktop/apply-shortcuts.sh`: GNOME-style `Win+1..9` focus/cycle/launch, layout-aware `Win+Shift+1..9` new window, `Win+S` Quick Settings toggle)
- [x] Reproducible HiDPI GRUB script (`system/grub-hidpi.sh` + `install.sh --with-grub`)
- [x] External `curl -fsSL ... | bash` integration (`google-auth`, `gp-vpn`) & root `bioshock` `curl | bash` installer (`install.sh`)
- [x] Login screen (`plasmalogin`) & lock screen (`kscreenlocker`) shared blurred desktop wallpaper (`system/apply-login.sh` + `install.sh --with-login`)
- [ ] Display & KWin defaults (`2880×1800 @ 155%`, `60 Hz`, brightness, animation speed)
- [ ] Full Light / Dark theme polish sweep
- [ ] Applications polish (Konsole, Dolphin, Firefox, Okular)
- [ ] Reproducible US-English + European locale script under `system/`
