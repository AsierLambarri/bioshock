# bioshock

> Reproducible Fedora KDE Plasma 6 desktop setup — two-panel layout, workspaces, custom QML Plasmoids, visual polish, and system tweaks.

*(Named **bioshock** because KDE Plasma widgets are called **Plasmoids**.)*

## Goal

Turn a stock **Fedora KDE Plasma** installation into a crisp, theme-adaptive, fluid laptop desktop combining:

- **KDE Plasma's** native crispness, configurability, and Qt/Wayland performance
- **GNOME / macOS-inspired** fluid navigation (edge-to-edge top bar, floating dodge-windows bottom dock, `Super` Overview, smooth touchpad gestures, unified Quick Settings)
- **Xfce-inspired** at-a-glance workspace previews with subtle darkened active-desktop indicators

Everything is parameterized via central defaults and applied cleanly through scripts and native KDE APIs (`kwriteconfig6`, Plasma JS desktop scripting, custom QML Plasmoids) — no fragile raw `~/.config` dumps and no secrets.

## Documentation

- [`DESIGN.md`](DESIGN.md) — Locked-in desktop specification, component architecture, staged build plan, and acceptance checks.
- [`SYSTEM_NOTES.md`](SYSTEM_NOTES.md) — Base OS setup notes (Fedora 45 KDE, Slimbook Executive 14 driver trim, HiDPI GRUB, US-English + European locale).

## Planned Repository Structure

```text
bioshock/
├── README.md
├── DESIGN.md
├── SYSTEM_NOTES.md
├── bioshock.conf             # Central defaults (sizes, opacity, Hz, scale, favorites, etc.)
├── install.sh                # Staged, idempotent installer (--desktop, --apps, --system)
├── desktop/
│   ├── backup.sh             # Private timestamped rollback snapshot (~/.local/share/kde-backups)
│   ├── restore.sh            # Full clean restore from a snapshot
│   ├── apply-topbar.sh       # Idempotent Top Bar builder (reads bioshock.conf)
│   └── remove-topbar.sh      # Cleanly remove only the Top Bar
├── plasmoids/
│   ├── install-plasmoids.sh               # Install/upgrade custom Plasma 6 Plasmoids
│   ├── org.asier.bioshock.notifications/  # Minimal monochrome Notifications + Configure GUI
│   ├── org.asier.bioshock.quicksettings/  # Unified KDE Breeze / Modern Xfce Quick Settings
│   └── org.asier.bioshock.pager/          # (Upcoming) Max-3 Xfce-style workspace switcher
├── login/
│   └── plasmalogin.md        # Plasma Login & Lock Screen matching recipe
├── apps/
│   ├── konsole/              # Profile & color scheme
│   ├── dolphin/              # View & toolbar settings
│   └── firefox/              # Wayland & KDE portal tweaks
└── system/
    ├── grub-hidpi.sh         # Crisp 2880x1800 HiDPI GRUB configuration
    └── locale-us-eu.sh       # US English UI + European regional formats
```

## Status

- [x] Base Fedora 45 KDE system trimmed & configured ([`SYSTEM_NOTES.md`](SYSTEM_NOTES.md))
- [x] Desktop design blueprint finalized ([`DESIGN.md`](DESIGN.md))
- [x] Repo foundation (`bioshock.conf`, `.gitignore`, `desktop/backup.sh` & `restore.sh`)
- [x] Top Bar shell + Centre (Digital Clock + `org.asier.bioshock.notifications`) + Right (`org.asier.bioshock.quicksettings` with native KDE Configure GUI)
- [ ] Top Bar Left (Fedora menu + custom `org.asier.bioshock.pager`)
- [ ] Bottom Dock (floating, Dodge Windows, Firefox/Konsole/Dolphin/Okular) + `Super` Overview + Display defaults (`60 Hz`, `155%`)
- [ ] Visual polish & Dark/Light theme verification
- [ ] Login screen (`plasmalogin`) & lock screen
- [ ] Applications polish (Konsole, Dolphin, Firefox, Okular)
- [ ] `system/` scripts & top-level `install.sh`
