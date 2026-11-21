#!/usr/bin/env python3
import subprocess
import re
import os

config_file = os.path.expanduser("~/.config/plasma-org.kde.plasma.desktop-appletsrc")
if not os.path.exists(config_file):
    print("No se encontró el archivo de configuración de Plasma.")
    exit(1)

with open(config_file, "r") as f:
    content = f.read()

# Buscar los grupos de la bandeja del sistema
systray_groups = re.findall(r"(\[Containments\]\[\d+\]\[Applets\]\[\d+\])\n(?:[^\n]+\n)*?plugin=org\.kde\.plasma\.systemtray", content)

if not systray_groups:
    print("No se encontró la bandeja del sistema en la configuración.")
    exit(1)

print(f"Bandejas encontradas: {systray_groups}")

# Obtener items SNI activos
try:
    out = subprocess.check_output([
        "busctl", "--user", "call", "org.kde.StatusNotifierWatcher",
        "/StatusNotifierWatcher", "org.freedesktop.DBus.Properties",
        "Get", "ss", "org.kde.StatusNotifierWatcher", "RegisteredStatusNotifierItems"
    ]).decode()
    raw_items = re.findall(r'"([^"]+)"', out)
except Exception as e:
    raw_items = []

print("Items SNI registrados:", raw_items)

app_ids = []
for item in raw_items:
    parts = item.split("/", 1)
    service = parts[0]
    path = "/" + parts[1] if len(parts) > 1 else "/StatusNotifierItem"
    try:
        id_out = subprocess.check_output([
            "qdbus6", service, path, "org.kde.StatusNotifierItem.Id"
        ], stderr=subprocess.DEVNULL).decode().strip()
        cat_out = subprocess.check_output([
            "qdbus6", service, path, "org.kde.StatusNotifierItem.Category"
        ], stderr=subprocess.DEVNULL).decode().strip()
        if id_out and cat_out != "Hardware":
            app_ids.append(id_out)
    except:
        pass

print("IDs de apps detectadas:", app_ids)
