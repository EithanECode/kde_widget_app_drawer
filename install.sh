#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR="$SCRIPT_DIR/com.custom.backgrounddrawer"

echo "Instalando widget en KDE Plasma 6..."
kpackagetool6 -t Plasma/Applet -i "$PACKAGE_DIR" || kpackagetool6 -t Plasma/Applet -u "$PACKAGE_DIR"
echo "¡Instalación completada con éxito!"

