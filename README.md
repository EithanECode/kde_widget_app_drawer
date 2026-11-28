# Widget de Cajón de Apps en Segundo Plano para KDE Plasma 6

Widget (`Plasma/Applet`) para el panel de **KDE Plasma 6** que funciona como un cajón desplegable (*overflow tray*):
- **Estado colapsado (en el panel):** Muestra un botón compacto con el icono `go-up` que rota 180° de forma suave (`RotationAnimator`) al expandirse.
- **Estado expandido (al hacer clic):** Despliega un popup cuadrado limpio con una cuadrícula (`GridView`) de **todas** las aplicaciones activas en segundo plano (Discord, Spotify, Telegram, ProtonVPN, Steam, OBS, Nextcloud, etc.), con bordes redondeados, tooltips informativos y respuesta completa a clics y submenús. Los iconos se pueden arrastrar para cambiar su orden con transición animada; la preferencia se conserva entre sesiones.
- **Overflow sin límite fijo de apps:** El cajón muestra hasta cinco filas a la vez y permite desplazarse cuando hay más. Con tres columnas por defecto, 15 apps caben sin scroll y a partir de la 16.ª aparece el desplazamiento; no se descartan ni se ocultan apps por cantidad.
- **Captura universal automática:** El propio widget detecta en tiempo real cualquier aplicación nueva que se abra y sincroniza `disabledStatusNotifiers` en vivo con la bandeja estándar de KDE Plasma (sin listas fijas pre-escritas ni necesidad de reiniciar `plasmashell`).

---

## Estructura del Proyecto

```text
kde_widget/
├── com.custom.backgrounddrawer/
│   ├── metadata.json               # Metadatos KPlugin / Plasma 6
│   └── contents/
│       ├── config/
│       │   ├── main.xml            # Esquema KConfig (autoCaptureApps, hiddenApps, gridColumns, iconSize, showLabels, appOrder)
│       │   └── config.qml          # Definición de categoría de configuración
│       └── ui/
│           ├── main.qml            # PlasmoidItem principal + sincronización universal con bandeja KDE
│           ├── TrayAppDelegate.qml # Celda individual de app en el grid
│           └── configGeneral.qml   # Interfaz de configuración del widget
├── cpp_scaffolding/                # Scaffolding C++ alternativo (CMakeLists.txt + SNIModel)
│   ├── CMakeLists.txt
│   ├── snimodel.h
│   ├── snimodel.cpp
│   ├── sniplugin.h
│   ├── sniplugin.cpp
│   └── README.md
├── hide_apps_from_systray.py       # Sincronizador CLI universal D-Bus / PlasmaShell
├── hide_apps_from_systray.sh       # Envoltorio rápido para hide_apps_from_systray.py
├── install.sh                      # Script para instalar el widget
├── update.sh                       # Script para actualizar tras cambios
├── package.sh                      # Genera un ZIP limpio para distribuir el applet
├── dist/                           # Paquetes generados (ignorado por Git)
├── test.sh                         # Script para probar en plasmawindowed
└── README.md                       # Documentación
```

Los enlaces simbólicos `contents` y `metadata.json` en la raíz apuntan al paquete
de `com.custom.backgrounddrawer/` y se mantienen para permitir instalarlo desde
la raíz del repositorio. Para KDE Store, el ZIP generado incluye únicamente
`metadata.json` y `contents/`; no incluye los scripts auxiliares ni el scaffolding.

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

## Arquitectura Universal de Detección, Captura e Interacción (SNI)

1. **Detección universal en QML:**
   Utiliza `org.kde.plasma.private.systemtray.StatusNotifierModel` combinado con un `KSortFilterProxyModel`.
   - Acepta universalmente cualquier categoría de aplicación SNI (`ApplicationStatus`, `Communications`, `SystemServices`, etc.).
   - Excluye únicamente componentes de hardware (`Category === "Hardware"`) y demonios internos del sistema (`firewall-applet`, métodos de entrada).
   - Sincronización bidireccional con `org.kde.plasma.systemtray`: cuando `autoCaptureApps` está activo (por defecto), cualquier aplicación nueva se oculta automáticamente en vivo de la bandeja nativa de KDE para que solo aparezca dentro del cajón. Si desmarcas una app en las preferencias del widget, regresa automáticamente a la bandeja normal del panel.

2. **Interacción D-Bus universal sin dependencias C++ adicionales:**
   A través de `org.kde.plasma.workspace.dbus` (`PlasmaDBus.SessionBus.asyncCall`):
   - **Clic izquierdo:** Intenta `Activate(screenX, screenY)` en `org.kde.StatusNotifierItem` (con soporte MPRIS/DBusMenu y fallback automático al menú contextual para apps basadas en `libappindicator`/GTK4 como ProtonVPN que solo exponen menú).
   - **Clic derecho / Menús DBusMenu:** Invoca `AboutToShow` + `GetLayout` recursivo (con soporte para submenús y casillas de verificación) y emite `Event` con firma oficial `(isvu)` y respaldo `(isvi)`.
   - **Clic central y rueda:** Ejecuta `SecondaryActivate(screenX, screenY)` y `Scroll(delta, orientation)`.

3. **Herramienta CLI opcional (`hide_apps_from_systray.py`):**
   Aunque el widget ya captura aplicaciones automáticamente mientras está en el panel, puedes inspeccionar o gestionar manualmente la lista desde terminal sin reiniciar Plasma:
   ```bash
   ./hide_apps_from_systray.py                 # Detecta y oculta en vivo todas las apps SNI abiertas
   ./hide_apps_from_systray.py --list          # Lista las apps activas y las ocultas en la bandeja nativa
   ./hide_apps_from_systray.py --add APP_ID    # Pre-registra un ID aunque la app esté cerrada
   ./hide_apps_from_systray.py --remove APP_ID # Restaura una app a la bandeja estándar
   ./hide_apps_from_systray.py --watch         # Modo vigilancia continua por señales D-Bus
   ```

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

### 4. Recargar el shell de Plasma (tras actualizar QML de un widget ya cargado en el panel)
```bash
systemctl --user restart plasma-plasmashell
```

### 5. Añadir al panel
1. Haz clic derecho sobre la barra de tareas o panel de KDE Plasma.
2. Selecciona **"Añadir elementos gráficos..."** (Add Widgets).
3. Busca **"Cajón de Apps en Segundo Plano"** (o "Background Apps Drawer") y arrástralo al panel.

### 6. Preparar un paquete para KDE Store
```bash
./package.sh
```
El archivo se genera en `dist/` con la versión indicada en `metadata.json`.
Los metadatos de autor y proyecto deben mantenerse actualizados con los datos
públicos elegidos para KDE Store. Conserva el identificador
`com.custom.backgrounddrawer` si quieres que las instalaciones existentes
mantengan su configuración.

El proyecto ya tiene una base funcional para publicar, pero conviene probar el
ZIP recién generado en una instalación limpia de Plasma 6 y completar la ficha
de tienda con capturas, descripción, compatibilidad probada y atribuciones.
El widget usa interfaces internas de Plasma para detectar y sincronizar la
bandeja, por lo que es importante probarlo también en las versiones de Plasma
que se declaren compatibles.
