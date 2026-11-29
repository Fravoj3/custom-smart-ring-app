#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WIDGET_ROOT="$(cd "$SCRIPT_DIR/../plasma_widgets" && pwd)"

for dir in "$WIDGET_ROOT"/com.example.r11m_health.*; do
  id="$(basename "$dir")"
  if kpackagetool6 --type Plasma/Applet --show "$id" >/dev/null 2>&1; then
    echo "Upgrading $id..."
    kpackagetool6 --type Plasma/Applet --upgrade "$dir"
  else
    echo "Installing $id..."
    kpackagetool6 --type Plasma/Applet --install "$dir"
  fi
done

echo "Done! Right-click your KDE Plasma desktop -> Add Widgets -> search 'R11M'."
