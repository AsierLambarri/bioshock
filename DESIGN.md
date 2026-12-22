# bioshock · Design Specification & Roadmap

Target environment: **Fedora Linux 45 (KDE Plasma Desktop Edition)** · **Plasma 6.8.4** · **Wayland** · **14″ 2880×1800 HiDPI display**.

## Core Principles

1. **All choices parameterized, defaults clean:** Every size, toggle, opacity, refresh rate, favorite list, and format lives in `bioshock.conf` as a configurable default—nothing hardcoded where avoidable.
2. **100% theme-adaptive:** Every panel, dock, and custom Plasmoid uses KDE's semantic `Kirigami.Theme` / Plasma color roles so switching Light, Dark, Twilight, or any custom color scheme automatically updates the whole desktop.
3. **Native KDE first, clean QML where needed:** Use native Plasma/KWin features first; build small, zero-dependency QML Plasmoids (and KWin scripts only if needed) where stock Plasma lacks a specific layout feature. Avoid external key-interception daemons and third-party store bloat.
4. **Reversible & reproducible:** Private timestamped backups live *outside* the repo (e.g. `~/.local/share/kde-backups/`). Scripts are idempotent (re-running does not duplicate panels or widgets). No secrets, credentials, machine IDs, or hardcoded usernames in Git.

---

## 1. Two-Panel Desktop Layout

### Top Bar (Docked, Slim, Adaptive)

| Property | Default | Configurable? |
| --- | --- | --- |
| Position | Top edge, docked edge-to-edge (`floating=0`) | Yes |
| Thickness | `~28px` (roughly 1/2 to 2/3 of Plasma's 46px stock panel) | Yes |
| Opacity | **Adaptive** (`adaptive`: frosted over wallpaper, solid when maximized) | Yes (`adaptive` / `opaque` / `translucent`) |
| Colors | Semantic Plasma theme colors (follows Light/Dark/accent automatically) | Always |

#### Top Bar Zones (Left → Centre → Right)

- **Top Left**
  1. **Applications Menu** with Fedora `start-here` logo icon (compact menu with categories, favorites, and search; test `Kicker` vs `Kickoff`).
  2. **Workspace Pager (`org.asier.bioshock.pager`)** directly beside the menu:
     - Default **3** virtual desktops in 1 horizontal row.
     - Displays **at most 3** desktops at once, with subtle **`‹` / `›` overflow indicators** whenever additional desktops exist to the left or right (prevents top-bar clutter if many desktops are spawned).
     - **Xfce-inspired active styling:** Active desktop subtly **darkens its background** relative to the bar (instead of a bright solid blue fill), with miniature window previews/outlines inside each desktop box, adapting cleanly to any KDE color scheme.

- **Top Centre** *(truly centred using flexible spacers on both sides)*
  - **Digital Clock / Calendar** + custom minimal **Notifications (`org.asier.bioshock.notifications`)** grouped cleanly in the center.
  - Date/time format: compact single-line 24h format, e.g. **`Dec 22 16:44`** (`MMM d`, crisp manual font sizing, European 24h & Monday-first calendar).
  - **Notifications** directly beside the clock, defaulting to **Do Not Disturb ON**, with configurable minimal bell / subtle dot icon style via native KDE **Right-click → Configure**.

- **Top Right** *(reading left → right)*
  1. **Reserved Plasmoid / extension space:** Clean space for future widgets/Plasmoids/extensions (network speed, Dropbox, usage meters, etc.) plus optional stripped third-party-only app tray.
  2. **Far right — Unified KDE Quick Settings (`org.asier.bioshock.quicksettings`):**
     - Displays **Wi-Fi**, **Speakers/Volume**, and **Battery** directly on the bar.
     - Clicking opens a single **authentic KDE Breeze / Modern Xfce Quick Settings popup** (`PlasmoidHeading`, crisp Breeze corners, live-switchable **KDE Breeze Grid** vs. **Modern Xfce Switch List** via Right-click → Configure) with direct toggles/sliders for: **Wi-Fi, Bluetooth, Speakers/Volume, Brightness, Keyboard Backlight, Power Mode, Airplane Mode, Dark Mode, Do Not Disturb**.

### Bottom Dock (Floating, Dodge Windows)

| Property | Default | Configurable? |
| --- | --- | --- |
| Position | Bottom centre, floating (`floating=1`), fit-content width | Yes |
| Visibility | **Dodge Windows** (visible on empty desktop, hides when touched by a window, reappears on bottom-edge hover) | Yes |
| Scope | Pinned favorites + running apps from **all virtual desktops** | Yes |
| Initial pinned order | **1. Firefox → 2. Konsole → 3. Dolphin → 4. Okular** | Yes |

---

## 2. Workspaces, Overview & Input

- **Virtual desktops:** 1 horizontal row of **3** desktops by default.
- **Super / Meta tap:** Toggle **Overview** (with visible windows, workspaces, type-to-search, and drag-between-desktops), while keeping the top-left menu clickable and `Meta+...` chords intact.
- **Touchpad:** Native Plasma 6.8 Wayland 3-finger horizontal swipe already works smoothly—keep native gestures without external gesture daemons.
- **Desktop creation/removal & window moves:** Use native Overview controls and KWin actions first; only add a small removable KWin script if a desired shortcut is missing.

---

## 3. Visual Mood, Display & Hardware Defaults

- **Theme & Palette:** Automatically follows current desktop mode (Light / Dark / Twilight / custom scheme). Default accent color: **Classic Plasma Blue** (Breeze default).
- **Display:**
  - Resolution: `2880×1800`
  - Scale: **`155%`**
  - Default refresh rate: **`60 Hz`** (preferred for battery efficiency; configurable in `bioshock.conf`)
  - Default screen brightness: **`60%`** (`0.6`)
- **Visual refinement target:** Crisp KDE look with cohesive typography, spacing, Breeze window decorations, animation speed (`0.5`), and clean appearance across Dolphin, Konsole, and Firefox.

---

## 4. Login Screen, Lock Screen & Applications

- **Login Screen (`plasmalogin`) & Lock Screen (`kscreenlocker`):** Styled to match the finished desktop (wallpaper, Dark/Light theme, fonts, cursor, HiDPI scale).
- **Applications:** Polish daily apps (Konsole profile/font/colors, Dolphin layout/sidebar/toolbar, Firefox Wayland/headerbar/KDE file dialog, Okular) and keep GTK apps aligned via `kde-gtk-config` + `xdg-desktop-portal-kde`.

---

## 5. Staged Build Plan (One Step at a Time)

Each stage is tested interactively on the live desktop and committed cleanly to `~/bioshock` before moving to the next:

- **Step 0 — Foundation & Rollback Safety**
  - Create `.gitignore`, `bioshock.conf`, and `system/` scripts capturing already-completed OS tweaks (HiDPI GRUB, US-English + European locale, Slimbook driver notes).
  - Save a private timestamped backup of existing `~/.config` Plasma/KWin files to `~/.local/share/kde-backups/` (outside Git).
  - Verify display modes (`kscreen-doctor -o`: 2880×1800, 60 Hz, 155% scale, 60% brightness).
- **Step 1 — Two-Panel Native Skeleton**
  - Build `desktop/layout.js` and `desktop/apply-settings.sh`: slim solid docked top bar (~28px), floating Dodge-Windows bottom dock (Firefox, Konsole, Dolphin, Okular; all desktops), 3 virtual desktops, centred Clock (`Dec 22 16:44`) + Notifications (Do Not Disturb default), and `Meta` tap → Overview.
- **Step 2 — Custom Plasmoid #1 (`org.asier.bioshock.pager`)**
  - Build and install the top-left Xfce-style workspace switcher (max 3 visible + `‹` / `›` overflow indicators, miniature window previews, theme-adaptive darkened active background).
- **Step 3 — Custom Plasmoid #2 (`org.asier.bioshock.quicksettings`)**
  - Build and install the top-right unified Quick Settings pill (Wi-Fi / Volume / Battery directly on the bar → single KDE-native Quick Settings popup) and configure clean reserved space for future Plasmoids.
- **Step 4 — Visual Polish & Theme Switching Check**
  - Refine typography, spacing, Breeze window decorations, icons, and animation feel; test switching Dark ↔ Light modes to verify every panel and custom Plasmoid adapts cleanly.
- **Step 5 — Login Page (`plasmalogin`) & Lock Screen**
  - Match `plasmalogin` and `kscreenlocker` to the desktop and document/script the setup in `login/`.
- **Step 6 — Overall Apps Polish**
  - Configure and codify Konsole, Dolphin, Firefox, and Okular under `apps/`.

---

## 6. Acceptance Checks

- [ ] Top bar is slim (~28px), docked edge-to-edge, solid, and never overlaps or shifts centred clock/notifications when tray or pager changes width.
- [ ] Top-left pager shows max 3 desktops with `‹` / `›` overflow indicators when 4+ desktops exist, uses Xfce-style darkened active background, and previews windows clearly.
- [ ] Top-right pill shows Wi-Fi, Volume, and Battery directly and opens one unified KDE-styled Quick Settings popup with working toggles/sliders.
- [ ] Bottom dock floats, dodges windows cleanly (including maximized/fullscreen), reveals on bottom hover, and shows Firefox, Konsole, Dolphin, Okular + all-desktop running apps.
- [ ] Switching Dark ↔ Light / accent color updates panels, dock, both custom Plasmoids, and apps cleanly.
- [ ] `Meta` tap toggles Overview while `Meta` chords and top-left menu click still work; 3-finger horizontal swipe switches desktops smoothly.
- [ ] Display runs at `2880×1800 @ 155%`, `60 Hz`, `60%` default brightness; Notifications default to Do Not Disturb.
- [ ] Changes persist across logout/login and external monitor connect/disconnect, and `install.sh` is safely re-runnable without duplicating panels/widgets.
