# Widget de Cajón de Apps en Segundo Plano para KDE Plasma 6

Widget (`Plasma/Applet`) para el panel de **KDE Plasma 6** que funciona como un cajón desplegable (*overflow tray*):
- **Estado colapsado (en el panel):** Muestra un botón compacto con el icono `go-up` que rota 180° de forma suave (`RotationAnimator`) al expandirse.
- **Estado expandido (al hacer clic):** Despliega un popup cuadrado limpio (~`Kirigami.Units.gridUnit * 14`) con una cuadrícula (`GridView`) de las aplicaciones activas en segundo plano (Discord, Spotify, Telegram, Steam, etc.), con bordes redondeados, tooltips informativos y respuesta completa a clics (izquierdo para restaurar/activar y cerrar el cajón, derecho para menú contextual, y central para activación secundaria).

---

## Estructura del Proyecto

```text
kde_widget/
├── com.custom.backgrounddrawer/
│   ├── metadata.json               # Metadatos KPlugin / Plasma 6
│   └── contents/
│       ├── config/
│       │   ├── main.xml            # Esquema KConfig (hiddenApps, gridColumns, iconSize, showLabels)
│       │   └── config.qml          # Definición de categoría de configuración
│       └── ui/
│           ├── main.qml            # PlasmoidItem principal (compact + full representation)
│           ├── TrayAppDelegate.qml # Celda individual de app en el grid
│           └── configGeneral.qml   # Interfaz de configuración del widget
├── cpp_scaffolding/                # Scaffolding C++ alternativo (CMakeLists.txt + SNIModel)
│   ├── CMakeLists.txt
│   ├── snimodel.h
│   ├── snimodel.cpp
│   ├── sniplugin.h
│   ├── sniplugin.cpp
│   └── README.md
├── install.sh                      # Script para instalar el widget
├── update.sh                       # Script para actualizar tras cambios
├── test.sh                         # Script para probar en plasmawindowed
└── README.md                       # Documentación
```

---

## Requisitos y Compatibilidad

- **KDE Plasma 6** (Qt 6, Kirigami, KF6)
- Compatible con sesiones **Wayland** y **X11**
- **Sintaxis QML moderna:**
  - Sin versiones en los imports de Qt/KDE (`import QtQuick`, `import org.kde.kirigami as Kirigami`, etc.).
  - Sin `PlasmaCore.DataSource` (eliminado en Plasma 6).
  - Componente raíz basado en `PlasmoidItem` (`compactRepresentation` y `fullRepresentation`).
  - Colores, espaciados y transparencias respetando `Kirigami.Theme` y `Kirigami.Units`.

---

## Arquitectura de Detección e Interacción (SNI)

1. **Detección nativa en QML:**
   Utiliza `org.kde.plasma.private.systemtray.StatusNotifierModel` combinado con un `KSortFilterProxyModel`.
   - Filtra exclusivamente entradas de tipo aplicación (`Category === "ApplicationStatus"` o `Category === "Communications"`).
   - Excluye componentes de hardware (`Category === "Hardware"`, como batería, red, volumen).
   - Excluye identificadores configurados en la lista negra del usuario (`hiddenApps`).

2. **Interacción D-Bus sin dependencias C++ adicionales:**
   A través de `org.kde.plasma.workspace.dbus` (`PlasmaDBus.SessionBus.asyncCall`):
   - **Clic izquierdo:** Ejecuta `Activate(screenX, screenY)` en la interfaz `org.kde.StatusNotifierItem` y cierra el cajón (`root.expanded = false`).
   - **Clic derecho:** Ejecuta `ContextMenu(screenX, screenY)` en la interfaz `org.kde.StatusNotifierItem` para desplegar el menú contextual de la aplicación.
   - **Clic central:** Ejecuta `SecondaryActivate(screenX, screenY)`.
   - **Rueda del ratón:** Emite `Scroll(delta, orientation)` para apps que admiten desplazamiento.

3. **Scaffolding C++ (Opcional):**
   Incluido en la carpeta `cpp_scaffolding/` para compilación como plugin QML (`org.custom.backgrounddrawer.sni`), con soporte completo para deserialización directa de `IconPixmap` (`a(iiay)` en orden de red ARGB32) si se requiere control de bajo nivel.

---

## Comandos de Instalación y Pruebas

### 1. Instalar localmente
```bash
kpackagetool6 -t Plasma/Applet -i com.custom.backgrounddrawer
```
*(O ejecutar directamente `./install.sh`)*

### 2. Probar aislado en ventana (sin reiniciar el escritorio)
```bash
plasmawindowed com.custom.backgrounddrawer
```
*(O ejecutar `./test.sh`)*

### 3. Actualizar tras modificar el código
```bash
kpackagetool6 -t Plasma/Applet -u com.custom.backgrounddrawer
```
*(O ejecutar `./update.sh`)*

### 4. Recargar el shell de Plasma (si ya está colocado en un panel)
```bash
systemctl --user restart plasma-plasmashell
```

### 5. Añadir al panel
1. Haz clic derecho sobre la barra de tareas o panel de KDE Plasma.
2. Selecciona **"Añadir elementos gráficos..."** (Add Widgets).
3. Busca **"Cajón de Apps en Segundo Plano"** (o "Background Apps Drawer") y arrástralo al panel.

