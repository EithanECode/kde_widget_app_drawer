#!/usr/bin/env python3
"""
Sincronizador universal de aplicaciones SNI para KDE Plasma 6.

Detecta dinámicamente todas las aplicaciones registradas en StatusNotifierWatcher
(excluyendo indicadores de hardware y servicios internos del sistema) y las añade a
`disabledStatusNotifiers` en la bandeja estándar de KDE Plasma en tiempo real,
sin listas fijas ni necesidad de reiniciar plasmashell.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import time

SYSTEM_EXCLUDED_IDS = {
    "firewall-applet",
    "Fcitx",
    "fcitx",
    "ibus-ui-gtk3",
    "org.kde.kded6",
}

CONFIG_FILE = os.path.expanduser("~/.config/plasma-org.kde.plasma.desktop-appletsrc")


def parse_busctl_string(raw: str) -> str:
    """Extrae el valor de texto de una respuesta `s "..."` de busctl."""
    raw = raw.strip()
    match = re.match(r'^s\s+"(.*)"$', raw, re.DOTALL)
    if match:
        return match.group(1).replace('\\"', '"')
    return ""


def get_registered_sni_items() -> list[str]:
    """Obtiene las rutas D-Bus de todos los StatusNotifierItem registrados."""
    try:
        out = subprocess.check_output(
            [
                "busctl",
                "--user",
                "get-property",
                "org.kde.StatusNotifierWatcher",
                "/StatusNotifierWatcher",
                "org.kde.StatusNotifierWatcher",
                "RegisteredStatusNotifierItems",
            ],
            stderr=subprocess.DEVNULL,
            timeout=5,
        ).decode()
        return re.findall(r'"([^"]+)"', out)
    except Exception:
        return []


def inspect_sni_item(raw_item: str) -> dict | None:
    """Consulta Id, Title y Category de un item SNI activo mediante busctl."""
    service, sep, subpath = raw_item.partition("/")
    path = ("/" + subpath) if sep else "/StatusNotifierItem"

    props = {}
    for prop in ("Id", "Category", "Title"):
        try:
            out = subprocess.check_output(
                [
                    "busctl",
                    "--user",
                    "get-property",
                    service,
                    path,
                    "org.kde.StatusNotifierItem",
                    prop,
                ],
                stderr=subprocess.DEVNULL,
                timeout=3,
            ).decode()
            props[prop] = parse_busctl_string(out)
        except Exception:
            props[prop] = ""

    if not props.get("Id"):
        return None
    return {
        "source": raw_item,
        "id": props["Id"].strip(),
        "category": props["Category"].strip(),
        "title": props["Title"].strip(),
    }


def get_drawer_excluded_apps() -> set[str]:
    """Lee `hiddenApps` configuradas en el widget com.custom.backgrounddrawer."""
    if not os.path.exists(CONFIG_FILE):
        return set()
    try:
        with open(CONFIG_FILE, "r", encoding="utf-8", errors="replace") as fh:
            content = fh.read()
    except OSError:
        return set()

    excluded: set[str] = set()
    drawer_matches = re.finditer(
        r"\[Containments\]\[(\d+)\]\[Applets\]\[(\d+)\]\n(?:[^\[]*\n)*?plugin=com\.custom\.backgrounddrawer\b",
        content,
    )
    for match in drawer_matches:
        c_id, a_id = match.group(1), match.group(2)
        sec_pattern = (
            rf"\[Containments\]\[{c_id}\]\[Applets\]\[{a_id}\]\[Configuration\]\[General\]\n"
            r"((?:[^\[]*\n)*)"
        )
        sec_match = re.search(sec_pattern, content)
        if sec_match:
            key_match = re.search(r"^hiddenApps=(.*)$", sec_match.group(1), re.MULTILINE)
            if key_match:
                for item in key_match.group(1).split(","):
                    cleaned = item.strip()
                    if cleaned:
                        excluded.add(cleaned)
    return excluded


def detect_capturable_apps() -> tuple[list[str], list[dict]]:
    """Devuelve (lista de IDs capturables, detalle completo de items detectados)."""
    drawer_excluded = get_drawer_excluded_apps()
    capturable: list[str] = []
    details: list[dict] = []

    for raw_item in get_registered_sni_items():
        info = inspect_sni_item(raw_item)
        if not info:
            continue
        app_id = info["id"]
        category = info["category"]
        is_excluded = (
            category == "Hardware"
            or app_id in SYSTEM_EXCLUDED_IDS
            or app_id in drawer_excluded
        )
        info["capturable"] = not is_excluded
        details.append(info)
        if not is_excluded and app_id not in capturable:
            capturable.append(app_id)

    return capturable, details


def sync_via_plasmashell(to_disable: list[str], to_restore: list[str], list_only: bool = False) -> list[str] | None:
    """Sincroniza en caliente con org.kde.plasmashell sin reiniciar el escritorio."""
    js_script = f"""
var toDisable = {json.dumps(to_disable)};
var toRestore = {json.dumps(to_restore)};
var sysExcluded = {json.dumps(sorted(SYSTEM_EXCLUDED_IDS))};
var listOnly = {json.dumps(list_only)};
var result = [];
var allPanels = panels();
for (var i = 0; i < allPanels.length; i++) {{
    var p = allPanels[i];
    var ids = p.widgetIds;
    for (var j = 0; j < ids.length; j++) {{
        var w = p.widgetById(ids[j]);
        if (w && w.type === 'org.kde.plasma.systemtray') {{
            w.currentConfigGroup = ['General'];
            var cur = w.readConfig('disabledStatusNotifiers', []);
            var list = [];
            for (var k = 0; k < cur.length; k++) {{
                var item = String(cur[k] || '').trim();
                if (item && list.indexOf(item) === -1 && (listOnly || (toRestore.indexOf(item) === -1 && sysExcluded.indexOf(item) === -1))) {{
                    list.push(item);
                }}
            }}
            if (!listOnly) {{
                var same = (cur.length === list.length);
                if (same) {{
                    for (var m = 0; m < cur.length; m++) {{
                        if (String(cur[m] || '').trim() !== list[m]) {{ same = false; break; }}
                    }}
                }}
                var changed = !same;
                for (var d = 0; d < toDisable.length; d++) {{
                    if (toDisable[d] && list.indexOf(toDisable[d]) === -1) {{
                        list.push(toDisable[d]);
                        changed = true;
                    }}
                }}
                if (changed) {{
                    w.writeConfig('disabledStatusNotifiers', list);
                    w.reloadConfig();
                }}
            }}
            result = list;
        }}
    }}
}}
print(JSON.stringify(result));
"""
    try:
        out = subprocess.check_output(
            [
                "busctl",
                "--user",
                "call",
                "org.kde.plasmashell",
                "/PlasmaShell",
                "org.kde.PlasmaShell",
                "evaluateScript",
                "s",
                js_script,
            ],
            stderr=subprocess.DEVNULL,
            timeout=5,
        ).decode()
        raw_str = parse_busctl_string(out).strip()
        return json.loads(raw_str) if raw_str else []
    except Exception:
        return None


def fallback_kwriteconfig(to_disable: list[str], to_restore: list[str], list_only: bool = False) -> list[str]:
    """Respaldo por archivo con kreadconfig6/kwriteconfig6 si plasmashell no está activo."""
    if not os.path.exists(CONFIG_FILE):
        return []

    with open(CONFIG_FILE, "r", encoding="utf-8", errors="replace") as fh:
        content = fh.read()

    groups = re.findall(
        r"(\[Containments\]\[\d+\]\[Applets\]\[\d+\])\n(?:[^\[]*\n)*?plugin=org\.kde\.plasma\.systemtray\b",
        content,
    )
    final_list: list[str] = []

    for group_header in groups:
        parts = [p for p in re.split(r"\]\[|\[|\]", group_header) if p]
        group_args = []
        for part in parts:
            group_args.extend(["--group", part])
        group_args.extend(["--group", "General"])

        try:
            cur_raw = subprocess.check_output(
                [
                    "kreadconfig6",
                    "--file",
                    "plasma-org.kde.plasma.desktop-appletsrc",
                    *group_args,
                    "--key",
                    "disabledStatusNotifiers",
                ],
                stderr=subprocess.DEVNULL,
            ).decode().strip()
        except Exception:
            cur_raw = ""

        items = [x.strip() for x in cur_raw.split(",") if x.strip()]
        if not list_only:
            items = [
                x for x in items if x not in to_restore and x not in SYSTEM_EXCLUDED_IDS
            ]
            for app_id in to_disable:
                if app_id and app_id not in items:
                    items.append(app_id)
            subprocess.check_call(
                [
                    "kwriteconfig6",
                    "--file",
                    "plasma-org.kde.plasma.desktop-appletsrc",
                    *group_args,
                    "--key",
                    "disabledStatusNotifiers",
                    ",".join(items),
                ]
            )
        final_list = items

    return final_list


def apply_sync(extra_add: list[str] | None = None, extra_remove: list[str] | None = None, verbose: bool = True) -> list[str]:
    capturable, details = detect_capturable_apps()
    drawer_excluded = list(get_drawer_excluded_apps())

    to_restore = list(dict.fromkeys([*(extra_remove or []), *drawer_excluded]))
    to_disable = [
        app_id
        for app_id in dict.fromkeys([*capturable, *(extra_add or [])])
        if app_id not in to_restore and app_id not in SYSTEM_EXCLUDED_IDS
    ]

    updated = sync_via_plasmashell(to_disable, to_restore, list_only=False)
    live_mode = updated is not None
    if updated is None:
        updated = fallback_kwriteconfig(to_disable, to_restore, list_only=False)

    if verbose:
        print("Apps SNI activas detectadas:")
        if details:
            for item in details:
                tag = "-> cajón" if item["capturable"] else "-> ignorada (sistema/excluida)"
                title = f" ({item['title']})" if item["title"] and item["title"] != item["id"] else ""
                print(f"  - {item['id']}{title} [{item['category'] or 'sin categoría'}] {tag}")
        else:
            print("  (ninguna activa en este momento)")

        mode_msg = "en vivo vía PlasmaShell (sin reiniciar)" if live_mode else "en archivo KConfig"
        print(f"\nLista actualizada ({mode_msg}) en disabledStatusNotifiers:")
        print("  " + (", ".join(updated) if updated else "(vacía)"))

    return updated


def watch_loop() -> None:
    """Escucha registros SNI en D-Bus y sincroniza nuevas aplicaciones al instante."""
    print("Iniciando vigilancia universal de nuevas aplicaciones SNI (Ctrl+C para salir)...")
    apply_sync(verbose=True)

    proc = subprocess.Popen(
        [
            "dbus-monitor",
            "--session",
            "type='signal',interface='org.kde.StatusNotifierWatcher',member='StatusNotifierItemRegistered'",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    try:
        assert proc.stdout is not None
        for line in proc.stdout:
            if "StatusNotifierItemRegistered" in line:
                time.sleep(0.3)
                apply_sync(verbose=False)
    except KeyboardInterrupt:
        print("\nVigilancia detenida.")
    finally:
        proc.terminate()


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Oculta dinámicamente las apps en segundo plano de la bandeja nativa de KDE Plasma para mostrarlas solo en el cajón."
    )
    parser.add_argument(
        "--list",
        action="store_true",
        help="Muestra las aplicaciones SNI activas y las actualmente ocultas de la bandeja nativa.",
    )
    parser.add_argument(
        "--add",
        nargs="+",
        metavar="APP_ID",
        help="Añade manualmente uno o más IDs SNI (incluso si la app está cerrada, ej. proton.vpn.app.gtk).",
    )
    parser.add_argument(
        "--remove",
        nargs="+",
        metavar="APP_ID",
        help="Restaura uno o más IDs SNI a la bandeja estándar de KDE.",
    )
    parser.add_argument(
        "--watch",
        action="store_true",
        help="Permanece escuchando señales D-Bus para ocultar nuevas apps en segundo plano al abrirse.",
    )
    args = parser.parse_args()

    if args.list:
        _, details = detect_capturable_apps()
        current = sync_via_plasmashell([], [], list_only=True)
        if current is None:
            current = fallback_kwriteconfig([], [], list_only=True)
        print("Items SNI registrados actualmente:")
        for d in details:
            print(f"  - ID: {d['id']} | Categoría: {d['category']} | Título: {d['title']} | Capturable: {d['capturable']}")
        print("\nOcultas actualmente en la bandeja nativa (disabledStatusNotifiers):")
        print("  " + (", ".join(current) if current else "(ninguna)"))
        return 0

    if args.watch:
        watch_loop()
        return 0

    apply_sync(extra_add=args.add, extra_remove=args.remove, verbose=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
