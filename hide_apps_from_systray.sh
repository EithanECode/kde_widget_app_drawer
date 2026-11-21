#!/usr/bin/env bash
# Script para ocultar las aplicaciones de la bandeja estándar de KDE Plasma
# y que solo aparezcan dentro de nuestro widget de cajón.

set -e

CONFIG_FILE="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"

if [ ! -f "$CONFIG_FILE" ]; then
    echo "No se encontró el archivo de configuración de Plasma ($CONFIG_FILE)."
    exit 1
fi

# Detectar el grupo de la bandeja del sistema
SYSTRAY_GROUP=$(grep -B 10 -A 10 "plugin=org.kde.plasma.systemtray" "$CONFIG_FILE" | grep "^\[Containments\]" | head -n 1 | tr -d '[]')

if [ -z "$SYSTRAY_GROUP" ]; then
    echo "No se encontró el contenedor de la bandeja del sistema."
    exit 1
fi

echo "Contenedor de bandeja detectado: $SYSTRAY_GROUP"

# Convertir formato [Containments][3][Applets][8] a argumentos de kwriteconfig6
# Ejemplo: --group Containments --group 3 --group Applets --group 8 --group General
ARGS=()
IFS='\]\[' read -ra ADDR <<< "$SYSTRAY_GROUP"
for i in "${ADDR[@]}"; do
    cleaned=$(echo "$i" | tr -d '[]')
    if [ -n "$cleaned" ]; then
        ARGS+=(--group "$cleaned")
    fi
done
ARGS+=(--group General)

# Lista de IDs típicos de aplicaciones a ocultar de la bandeja estándar
DEFAULT_APPS=("discord_status_icon_1" "spotify-client" "TelegramDesktop" "com.trazify.app")

# Leer disabledStatusNotifiers actual
CURRENT_DISABLED=$(kreadconfig6 --file plasma-org.kde.plasma.desktop-appletsrc "${ARGS[@]}" --key disabledStatusNotifiers 2>/dev/null || echo "")

NEW_LIST="$CURRENT_DISABLED"
for app in "${DEFAULT_APPS[@]}"; do
    if [[ ! ",$NEW_LIST," =~ ",$app," ]]; then
        if [ -z "$NEW_LIST" ]; then
            NEW_LIST="$app"
        else
            NEW_LIST="$NEW_LIST,$app"
        fi
    fi
done

echo "Actualizando disabledStatusNotifiers en la bandeja estándar con:"
echo "$NEW_LIST"

kwriteconfig6 --file plasma-org.kde.plasma.desktop-appletsrc "${ARGS[@]}" --key disabledStatusNotifiers "$NEW_LIST"

echo "Reiniciando Plasma Shell para aplicar cambios en la bandeja..."
systemctl --user restart plasma-plasmashell

echo "¡Listo! Las aplicaciones ahora están ocultas de la bandeja estándar y solo aparecerán en el cajón desplegable."

