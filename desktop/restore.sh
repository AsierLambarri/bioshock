#!/usr/bin/env bash
set -euo pipefail

# Restore KDE Plasma/KWin configs from a backup created by desktop/backup.sh.
# Usage:
#   bash ~/bioshock/desktop/restore.sh                 # restores latest backup
#   bash ~/bioshock/desktop/restore.sh 20261222-171000 # restores specific backup

BACKUP_BASE="${HOME}/.local/share/kde-backups"

if [ $# -ge 1 ]; then
  SRC="${BACKUP_BASE}/$1"
else
  SRC="$(ls -1dt "${BACKUP_BASE}"/* 2>/dev/null | head -n 1 || true)"
fi

if [ -z "${SRC}" ] || [ ! -d "${SRC}" ]; then
  echo "No backup found in ${BACKUP_BASE}." >&2
  exit 1
fi

echo "Restoring KDE config from: ${SRC}"
systemctl --user stop plasma-plasmashell.service

for f in "${SRC}"/*; do
  base="$(basename "${f}")"
  [ "${base}" = "MANIFEST.txt" ] && continue
  cp -av "${f}" "${HOME}/.config/${base}"
done

systemctl --user start plasma-plasmashell.service

if command -v qdbus6 >/dev/null 2>&1; then
  qdbus6 org.kde.KWin /KWin reconfigure || true
elif command -v qdbus-qt6 >/dev/null 2>&1; then
  qdbus-qt6 org.kde.KWin /KWin reconfigure || true
elif command -v busctl >/dev/null 2>&1; then
  busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure || true
fi

echo "Restored cleanly."
