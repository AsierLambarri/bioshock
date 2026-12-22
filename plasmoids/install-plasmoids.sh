#!/usr/bin/env bash
set -euo pipefail

# Install or upgrade all custom Bioshock Plasma 6 Plasmoids from ~/bioshock/plasmoids/.
# Usage:
#   bash ~/bioshock/plasmoids/install-plasmoids.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v kpackagetool6 >/dev/null 2>&1; then
  echo "Error: kpackagetool6 not found." >&2
  exit 1
fi

installed_any=false
for pkg_dir in "${SCRIPT_DIR}"/org.asier.bioshock.*; do
  [ -d "${pkg_dir}" ] || continue
  [ -f "${pkg_dir}/metadata.json" ] || continue

  pkg_id="$(basename "${pkg_dir}")"
  target_dir="${HOME}/.local/share/plasma/plasmoids/${pkg_id}"

  if [ -d "${target_dir}" ]; then
    echo "Upgrading Plasmoid ${pkg_id}..."
    kpackagetool6 --type Plasma/Applet --upgrade "${pkg_dir}"
  else
    echo "Installing Plasmoid ${pkg_id}..."
    kpackagetool6 --type Plasma/Applet --install "${pkg_dir}"
  fi
  installed_any=true
done

if [ "${installed_any}" = false ]; then
  echo "No Bioshock Plasmoids found in ${SCRIPT_DIR}."
else
  echo "Plasmoids installed/updated in ~/.local/share/plasma/plasmoids/."
fi
