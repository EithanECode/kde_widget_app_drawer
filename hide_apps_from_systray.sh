#!/usr/bin/env bash
# Script envoltorio para ocultar universalmente las aplicaciones en segundo plano
# de la bandeja estándar de KDE Plasma (sin listas fijas ni reinicio de plasmashell).

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$SCRIPT_DIR/hide_apps_from_systray.py" "$@"
