#!/usr/bin/env bash
set -euo pipefail

# Save a private timestamped rollback snapshot of KDE Plasma/KWin configs
# Stored OUTSIDE ~/bioshock so personal backups never enter Git.

BACKUP_BASE="${HOME}/.local/share/kde-backups"
STAMP="$(date +%Y%m%d-%H%M%S)"
DEST="${BACKUP_BASE}/${STAMP}"

mkdir -p "${DEST}"

FILES=(
  "plasma-org.kde.plasma.desktop-appletsrc"
  "plasmashellrc"
  "kwinrc"
  "kwinoutputconfig.json"
  "kglobalshortcutsrc"
  "kdeglobals"
  "kcminputrc"
  "plasmarc"
  "plasmanotifyrc"
  "plasma-localerc"
  "kscreenlockerrc"
)

MANIFEST="${DEST}/MANIFEST.txt"
{
  echo "KDE Plasma backup created: $(date -Is)"
  echo "Hostname: $(hostname)"
  echo "Plasma: $(plasmashell --version 2>/dev/null || echo unknown)"
  echo "KWin: $(kwin_wayland --version 2>/dev/null || echo unknown)"
  echo ""
  echo "Copied files:"
} > "${MANIFEST}"

for f in "${FILES[@]}"; do
  src="${HOME}/.config/${f}"
  if [ -e "${src}" ]; then
    cp -a "${src}" "${DEST}/"
    echo "  [OK]      ${f}" | tee -a "${MANIFEST}"
  else
    echo "  [ABSENT]  ${f}" | tee -a "${MANIFEST}"
  fi
done

echo ""
echo "Backup saved at: ${DEST}"
echo "To restore later:"
echo "  bash ~/bioshock/desktop/restore.sh ${STAMP}"
