# System Baseline & OS-Level Tweaks

This documents the base OS trimming and system-level configuration applied to a fresh **Fedora Linux 45 (KDE Plasma Desktop Edition)** installation on a **Slimbook Executive 14 (Executive-14-UC2)** before desktop customization.

---

## 1. Slimbook Hardware Driver vs. Bloat Trim

All core hardware (Intel Core Ultra 7 255H / Arc Pro iGPU, Intel Wi-Fi/BT, HD Audio, Motorcomm GbE, SD reader, Thunderbolt, webcam, display backlight, keyboard backlight firmware) runs on **mainline Fedora kernel drivers**.

The only useful Slimbook additions from `home:Slimbook.repo` (openSUSE Build Service) are:
- **`akmod-slimbook-qc71`** (`qc71_laptop` kernel module) — exposes EC fan RPM/temperature sensors (`hwmon`), silent/turbo/custom TDP limits, Fn-lock, Super-key lock, and AC auto-boot with zero background processes.
- **`libslimbook1`** — provides `slimbookctl` CLI and one-shot reboot/suspend setting persistence (`slimbook-settings.service`, `slimbook-sleep`) with zero resident daemons.

Removed:
- **`slimbook-service`** (plus `slimbook-meta-executive`, `slimbook-meta-common`, `python3-slimbook`, and unused Python deps) — eliminated two resident `python3` processes (~200 MB RAM combined) and the GTK4/Libadwaita tray app / RSS feed poller.

Commands used:
```bash
sudo dnf mark user akmod-slimbook-qc71 libslimbook1
sudo dnf remove slimbook-service
```

*(Note: Optional Secure Boot MOK enrollment for `akmod-slimbook-qc71` is supported via `kmodgenca -a`, `akmods --rebuild --force`, and `mokutil --import /etc/pki/akmods/certs/public_key.der`, though Secure Boot is currently left disabled.)*

---

## 2. Hostname & Clean User Account

- Replaced factory user with a clean admin user in `wheel` (`sudo userdel -r slimbook`), verified `/etc/sudoers.d/` empty and `root` account locked (`passwd -S root` → `L`).
- Set static hostname via `sudo hostnamectl set-hostname <hostname>`.

---

## 3. Crisp HiDPI GRUB (2880×1800, Visible Menu)

Stock Fedora GRUB defaults to `GRUB_TERMINAL_OUTPUT="console"`, which looks blocky/stretched on a 14″ `2880×1800` panel. Fixed using graphical `gfxterm` at native resolution with a 32px static monospace `.pf2` font (menu always shown, not auto-hidden):

```bash
FONT=$(fc-match -f '%{file}\n' 'DejaVu Sans Mono,Liberation Mono,Noto Sans Mono,monospace')
sudo grub2-mkfont -s 32 -o /boot/grub2/fonts/hidpi32.pf2 "$FONT"
```

`/etc/default/grub` settings:
```ini
GRUB_TIMEOUT=5
GRUB_DISTRIBUTOR="$(sed 's, release .*$,,g' /etc/system-release)"
GRUB_DEFAULT=saved
GRUB_DISABLE_SUBMENU=true
GRUB_TERMINAL_OUTPUT="gfxterm"
GRUB_GFXMODE=2880x1800,auto
GRUB_GFXPAYLOAD_LINUX=keep
GRUB_FONT="/boot/grub2/fonts/hidpi32.pf2"
GRUB_CMDLINE_LINUX="rhgb quiet"
GRUB_DISABLE_RECOVERY="true"
GRUB_ENABLE_BLSCFG=true
```

Applied with:
```bash
sudo grub2-editenv - unset menu_auto_hide
sudo grub2-mkconfig -o /boot/grub2/grub.cfg
```

---

## 4. US English UI + European Regional Formats

- **UI / CLI / Home folders:** US English (`en_US.UTF-8`, English XDG directories `Desktop`, `Downloads`, `Documents`, `Projects`, etc.).
- **Regional formats:** European — `€` currency, metric units, A4 paper, 24h clock, Monday-first week, English month/day names (`en_IE.UTF-8`), dot decimals (`en_IE.UTF-8`), `Europe/Madrid` timezone, `es` keyboard layout.

System locale:
```bash
sudo localectl set-locale \
  LANG=en_US.UTF-8 \
  LC_TIME=en_IE.UTF-8 \
  LC_MONETARY=es_ES.UTF-8 \
  LC_MEASUREMENT=es_ES.UTF-8 \
  LC_PAPER=es_ES.UTF-8 \
  LC_NUMERIC=en_IE.UTF-8 \
  LC_ADDRESS=es_ES.UTF-8 \
  LC_TELEPHONE=es_ES.UTF-8
```

Matching `~/.config/plasma-localerc`:
```ini
[Formats]
LANG=en_US.UTF-8
LC_ADDRESS=es_ES.UTF-8
LC_MEASUREMENT=es_ES.UTF-8
LC_MONETARY=es_ES.UTF-8
LC_NAME=es_ES.UTF-8
LC_NUMERIC=en_IE.UTF-8
LC_PAPER=es_ES.UTF-8
LC_TELEPHONE=es_ES.UTF-8
LC_TIME=en_IE.UTF-8

[Translations]
LANGUAGE=en_US
```
