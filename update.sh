#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGE_DIR="$SCRIPT_DIR/com.custom.backgrounddrawer"

echo "Actualizando widget en KDE Plasma 6..."
kpackagetool6 -t Plasma/Applet -u "$PACKAGE_DIR"
echo "¡Actualización completada con éxito!"

