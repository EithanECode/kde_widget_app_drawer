# Scaffolding C++: Plugin de Detección SNI para KDE Plasma 6

Este módulo en C++ proporciona una alternativa avanzada para exponer aplicaciones en segundo plano (*StatusNotifierItem*) a QML en KDE Plasma 6.

## Características
- Implementa `QAbstractListModel` (`SNIModel`) exportado a QML como `import org.custom.backgrounddrawer.sni`.
- Se conecta mediante `QDBusConnection::sessionBus()` a `org.kde.StatusNotifierWatcher` para escuchar en tiempo real el registro y desregistro de aplicaciones (`StatusNotifierItemRegistered`, `StatusNotifierItemUnregistered`).
- Consulta `RegisteredStatusNotifierItems` y lee las propiedades D-Bus de cada item: `Id`, `Title`, `Category`, `Status`, `IconName`, `IconPixmap` e `ItemIsMenu`.
- **Deserialización de `IconPixmap`:** Convierte automáticamente datos binarios `a(iiay)` (orden de red big-endian ARGB32) a objetos `QImage` y `QIcon`, permitiendo compatibilidad total con aplicaciones Electron (Discord, Spotify, Slack, etc.) que no proveen nombre de icono de tema del sistema.
- Métodos invocables directamente desde QML:
  - `activate(int row, int x, int y)`: Ejecuta la acción de activación / restauración de la ventana.
  - `contextMenu(int row, int x, int y)`: Despliega el menú contextual de la aplicación en las coordenadas especificadas.
  - `secondaryActivate(int row, int x, int y)`: Activación secundaria (clic central).
  - `refresh()`: Fuerza una recarga completa del modelo.

## Compilación e Instalación

```bash
cd cpp_scaffolding
cmake -B build -S . -DCMAKE_INSTALL_PREFIX=/usr
cmake --build build
sudo cmake --install build
```

Una vez instalado en el sistema de módulos QML de Qt 6, puede importarse en cualquier archivo QML:

```qml
import QtQuick
import org.custom.backgrounddrawer.sni

Item {
    SNIModel {
        id: sniModel
    }

    ListView {
        model: sniModel
        delegate: Item {
            // Acceso a model.Id, model.Title, model.Icon, model.Category, etc.
        }
    }
}
```

