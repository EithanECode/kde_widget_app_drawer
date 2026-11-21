/*
    SPDX-FileCopyrightText: 2026 KDE Community
    SPDX-License-Identifier: LGPL-2.1-or-later
*/

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.kitemmodels as KItemModels
import org.kde.plasma.private.systemtray as PlasmaTray
import org.kde.plasma.workspace.dbus as PlasmaDBus

PlasmoidItem {
    id: root

    // Configuración inicial de tamaño y preferencias
    preferredRepresentation: compactRepresentation

    // Propiedades de configuración seguras accesibles para vistas hijas
    readonly property var hiddenAppsList: (Plasmoid && Plasmoid.configuration && Plasmoid.configuration.hiddenApps) ? Plasmoid.configuration.hiddenApps : []
    readonly property int gridColumnsCount: (Plasmoid && Plasmoid.configuration && Plasmoid.configuration.gridColumns > 0) ? Plasmoid.configuration.gridColumns : 3
    readonly property int iconPixelSize: (Plasmoid && Plasmoid.configuration && Plasmoid.configuration.iconSize > 0) ? Plasmoid.configuration.iconSize : Kirigami.Units.iconSizes.smallMedium
    readonly property bool showLabelsEnabled: (Plasmoid && Plasmoid.configuration && Plasmoid.configuration.showLabels) ? true : false
    readonly property bool isContextMenuOpen: dynamicContextMenu.visible

    function closeContextMenu() {
        if (dynamicContextMenu.visible) {
            dynamicContextMenu.dismiss()
        }
    }

    // Modelo nativo interno de KDE Plasma para StatusNotifierItem
    PlasmaTray.StatusNotifierModel {
        id: rawSnModel
    }

    // Filtro proxy para aplicaciones en segundo plano y exclusión configurada
    KItemModels.KSortFilterProxyModel {
        id: filteredAppsModel
        sourceModel: rawSnModel
        dynamicSortFilter: true

        filterRowCallback: (sourceRow, sourceParent) => {
            const idx = sourceModel.index(sourceRow, 0, sourceParent)
            // Rol 260 = Category, Rol 258 = Id
            const category = sourceModel.data(idx, 260)
            const appId = sourceModel.data(idx, 258)

            // Excluir indicadores de hardware (batería, volumen, red, etc.)
            if (category === "Hardware") {
                return false
            }

            // Excluir servicios/demonios de sistema conocidos que no son aplicaciones de usuario
            if (appId === "firewall-applet") {
                return false
            }

            // Excluir aplicaciones en la lista de ocultas
            const hiddenList = root.hiddenAppsList
            if (appId && hiddenList.indexOf(appId) !== -1) {
                return false
            }

            // Aceptar ApplicationStatus, Communications, o elementos durante carga inicial
            return category === "ApplicationStatus" || category === "Communications" || !category
        }
    }

    // Funciones auxiliares para interactuar con las apps mediante D-Bus
    function sendDbusMethod(dataEngineSource, member, screenX, screenY, appId) {
        if (!dataEngineSource) return;

        const slashIdx = dataEngineSource.indexOf('/')
        const service = slashIdx !== -1 ? dataEngineSource.substring(0, slashIdx) : dataEngineSource
        const path = slashIdx !== -1 ? dataEngineSource.substring(slashIdx) : "/StatusNotifierItem"

        // Caso especial para Spotify: utiliza protocolo MPRIS Raise y DBusMenu para restaurar ventana
        if (appId === "spotify-client" || service.indexOf("spotify") !== -1) {
            PlasmaDBus.SessionBus.asyncCall({
                service: "org.mpris.MediaPlayer2.spotify",
                path: "/org/mpris/MediaPlayer2",
                iface: "org.mpris.MediaPlayer2",
                member: "Raise"
            })
            PlasmaDBus.SessionBus.asyncCall({
                service: service,
                path: "/org/ayatana/NotificationItem/spotify_client/Menu",
                iface: "com.canonical.dbusmenu",
                member: "Event",
                signature: "(isvi)",
                arguments: [3, "clicked", 0, 0]
            })
            return
        }

        // Caso para Discord al activar: invocar evento 'Abrir Discord' en DBusMenu
        if (appId && appId.indexOf("discord") !== -1 && member === "Activate") {
            PlasmaDBus.SessionBus.asyncCall({
                service: service,
                path: "/com/canonical/dbusmenu",
                iface: "com.canonical.dbusmenu",
                member: "Event",
                signature: "(isvi)",
                arguments: [32, "clicked", 0, 0]
            })
            PlasmaDBus.SessionBus.asyncCall({
                service: service,
                path: "/com/canonical/dbusmenu",
                iface: "com.canonical.dbusmenu",
                member: "Event",
                signature: "(isvi)",
                arguments: [31, "clicked", 0, 0]
            })
        }

        // Llamada general a org.kde.StatusNotifierItem usando firma (ii) para enviar enteros de 32 bits válidos
        PlasmaDBus.SessionBus.asyncCall({
            service: service,
            path: path,
            iface: "org.kde.StatusNotifierItem",
            member: member,
            signature: "(ii)",
            arguments: [Math.round(screenX), Math.round(screenY)]
        }, (reply) => {
            // Llamada exitosa con firma (ii)
        }, (error) => {
            // Fallback si la aplicación no requiere argumentos
            PlasmaDBus.SessionBus.asyncCall({
                service: service,
                path: path,
                iface: "org.kde.StatusNotifierItem",
                member: member
            })
        })
    }

    // Componentes para el menú contextual nativo estilo Plasma/Wayland
    PlasmaComponents.Menu {
        id: dynamicContextMenu
        modal: true
        dim: false
        closePolicy: QQC2.Popup.CloseOnEscape | QQC2.Popup.CloseOnPressOutside | QQC2.Popup.CloseOnPressOutsideParent

        onClosed: {
            while (dynamicContextMenu.count > 0) {
                dynamicContextMenu.removeItem(dynamicContextMenu.itemAt(0))
            }
        }
    }

    Component {
        id: menuItemComponent
        PlasmaComponents.MenuItem {}
    }

    Component {
        id: menuSeparatorComponent
        PlasmaComponents.MenuSeparator {}
    }

    function isDbusFalsy(prop) {
        if (prop === undefined || prop === null) return false;
        if (prop === false || prop === 0 || prop === "0") return true;
        if (typeof prop === "object" && prop.value !== undefined) {
            return prop.value === false || prop.value === 0 || prop.value === "0";
        }
        return false;
    }

    function getDbusProp(prop, defaultVal) {
        if (prop === undefined || prop === null) return defaultVal;
        if (typeof prop === "object" && prop.value !== undefined) return prop.value;
        return prop;
    }

    function openAppContextMenu(dataEngineSource, visualItem, screenX, screenY, appId) {
        if (!dataEngineSource) return;

        // Si ya hay un menú abierto, cerrarlo primero
        if (dynamicContextMenu.visible) {
            dynamicContextMenu.dismiss();
        }

        const slashIdx = dataEngineSource.indexOf('/')
        const service = slashIdx !== -1 ? dataEngineSource.substring(0, slashIdx) : dataEngineSource
        const path = slashIdx !== -1 ? dataEngineSource.substring(slashIdx) : "/StatusNotifierItem"

        // Consultar la ruta del menú D-Bus expuesto por la app
        PlasmaDBus.SessionBus.asyncCall({
            service: service,
            path: path,
            iface: "org.freedesktop.DBus.Properties",
            member: "Get",
            signature: "(ss)",
            arguments: ["org.kde.StatusNotifierItem", "Menu"]
        }, (reply) => {
            let menuPath = ""
            if (reply.value && reply.value.value) {
                menuPath = reply.value.value
            } else if (reply.values && reply.values.length > 0) {
                menuPath = reply.values[0].value || reply.values[0]
            }

            if (!menuPath || menuPath === "/NO_DBUSMENU") {
                // Si no expone DBusMenu, recurrir al método estándar ContextMenu
                sendDbusMethod(dataEngineSource, "ContextMenu", screenX, screenY, appId)
                return
            }

            // Obtener la jerarquía del menú mediante GetLayout
            PlasmaDBus.SessionBus.asyncCall({
                service: service,
                path: menuPath,
                iface: "com.canonical.dbusmenu",
                member: "GetLayout",
                signature: "(iias)",
                arguments: [0, 2, []]
            }, (layoutReply) => {
                while (dynamicContextMenu.count > 0) {
                    dynamicContextMenu.removeItem(dynamicContextMenu.itemAt(0))
                }

                const values = layoutReply.values
                if (!values || values.length < 2) {
                    sendDbusMethod(dataEngineSource, "ContextMenu", screenX, screenY, appId)
                    return
                }

                const rootNode = values[1]
                const children = rootNode[2] || []
                let lastItemWasSeparator = false

                for (let i = 0; i < children.length; ++i) {
                    const child = children[i]
                    const id = child[0].value !== undefined ? child[0].value : child[0]
                    const props = child[1] || {}

                    // Omitir elementos marcados como no visibles (visible: 0 o false)
                    if (isDbusFalsy(props.visible)) {
                        continue
                    }

                    const isSeparator = (getDbusProp(props.type, "") === "separator")
                    if (isSeparator) {
                        // Evitar separadores al inicio o duplicados
                        if (dynamicContextMenu.count > 0 && !lastItemWasSeparator) {
                            dynamicContextMenu.addItem(menuSeparatorComponent.createObject(dynamicContextMenu))
                            lastItemWasSeparator = true
                        }
                        continue
                    }

                    let label = getDbusProp(props.label, "")
                    if (!label) continue

                    // Eliminar mnemónicos de aceleradores (ej. "_Abrir" -> "Abrir")
                    label = label.replace(/_([a-zA-Z0-9])/g, "$1")

                    const isEnabled = !isDbusFalsy(props.enabled)

                    const item = menuItemComponent.createObject(dynamicContextMenu, {
                        text: label,
                        enabled: isEnabled
                    })

                    item.triggered.connect(() => {
                        dynamicContextMenu.dismiss()
                        PlasmaDBus.SessionBus.asyncCall({
                            service: service,
                            path: menuPath,
                            iface: "com.canonical.dbusmenu",
                            member: "Event",
                            signature: "(isvi)",
                            arguments: [id, "clicked", 0, 0]
                        })
                    })

                    dynamicContextMenu.addItem(item)
                    lastItemWasSeparator = false
                }

                // Evitar separador residual al final
                if (dynamicContextMenu.count > 0 && lastItemWasSeparator) {
                    dynamicContextMenu.removeItem(dynamicContextMenu.itemAt(dynamicContextMenu.count - 1))
                }

                if (dynamicContextMenu.count > 0) {
                    if (visualItem) {
                        dynamicContextMenu.popup(visualItem, 0, visualItem.height)
                    } else {
                        dynamicContextMenu.popup()
                    }
                } else {
                    sendDbusMethod(dataEngineSource, "ContextMenu", screenX, screenY, appId)
                }
            }, (layoutErr) => {
                sendDbusMethod(dataEngineSource, "ContextMenu", screenX, screenY, appId)
            })
        }, (err) => {
            sendDbusMethod(dataEngineSource, "ContextMenu", screenX, screenY, appId)
        })
    }

    function sendDbusScroll(dataEngineSource, delta, orientation) {
        if (!dataEngineSource) return;

        const slashIdx = dataEngineSource.indexOf('/')
        const service = slashIdx !== -1 ? dataEngineSource.substring(0, slashIdx) : dataEngineSource
        const path = slashIdx !== -1 ? dataEngineSource.substring(slashIdx) : "/StatusNotifierItem"

        PlasmaDBus.SessionBus.asyncCall({
            service: service,
            path: path,
            iface: "org.kde.StatusNotifierItem",
            member: "Scroll",
            signature: "(is)",
            arguments: [Math.round(delta), orientation]
        })
    }

    // =========================================================================
    // REPRESENTACIÓN COMPACTA (En el panel de Plasma)
    // =========================================================================
    compactRepresentation: Item {
        id: compactRoot

        Layout.preferredWidth: Plasmoid.formFactor === PlasmaCore.Types.Vertical ? -1 : Layout.preferredHeight
        Layout.preferredHeight: Plasmoid.formFactor === PlasmaCore.Types.Vertical ? Layout.preferredWidth : -1
        Layout.minimumWidth: Kirigami.Units.iconSizes.smallMedium
        Layout.minimumHeight: Kirigami.Units.iconSizes.smallMedium
        implicitWidth: Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 2
        implicitHeight: Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 2

        // Fondo con efecto hover sutil estilo Plasma
        Rectangle {
            id: compactBg
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing / 2
            radius: Kirigami.Units.cornerRadius

            color: {
                if (compactMouseArea.containsPress || root.expanded) {
                    return Qt.rgba(Kirigami.Theme.highlightColor.r,
                                   Kirigami.Theme.highlightColor.g,
                                   Kirigami.Theme.highlightColor.b, 0.3)
                }
                if (compactMouseArea.containsMouse) {
                    return Qt.rgba(Kirigami.Theme.textColor.r,
                                   Kirigami.Theme.textColor.g,
                                   Kirigami.Theme.textColor.b, 0.12)
                }
                return "transparent"
            }

            border.color: (compactMouseArea.containsMouse || root.expanded)
                ? Qt.rgba(Kirigami.Theme.highlightColor.r,
                          Kirigami.Theme.highlightColor.g,
                          Kirigami.Theme.highlightColor.b, 0.4)
                : "transparent"
            border.width: 1

            Behavior on color {
                ColorAnimation { duration: Kirigami.Units.shortDuration }
            }
            Behavior on border.color {
                ColorAnimation { duration: Kirigami.Units.shortDuration }
            }
        }

        // Icono go-up centrado con animación suave de rotación de 180°
        Kirigami.Icon {
            id: expanderIcon
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.smallMedium
            height: Kirigami.Units.iconSizes.smallMedium
            source: "go-up"
            active: compactMouseArea.containsMouse || root.expanded
            transformOrigin: Item.Center

            RotationAnimator {
                id: expandAnimator
                target: expanderIcon
                duration: Kirigami.Units.shortDuration
                easing.type: Easing.OutCubic
            }
        }

        // Monitoreo de cambio de estado para ejecutar RotationAnimator
        Connections {
            target: root
            function onExpandedChanged() {
                if (!root.expanded) {
                    root.closeContextMenu()
                }
                expandAnimator.stop()
                expandAnimator.from = expanderIcon.rotation
                expandAnimator.to = root.expanded ? 180 : 0
                expandAnimator.start()
            }
        }

        // ToolTip y control de clic
        PlasmaComponents.ToolTip.visible: compactMouseArea.containsMouse
        PlasmaComponents.ToolTip.text: root.expanded
            ? i18n("Ocultar aplicaciones en segundo plano")
            : i18n("Mostrar aplicaciones en segundo plano (%1)", filteredAppsModel.count)
        PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay

        MouseArea {
            id: compactMouseArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.expanded = !root.expanded
        }
    }

    // =========================================================================
    // REPRESENTACIÓN COMPLETA (Popup cuadrado estilo Windows 11: 3x3)
    // =========================================================================
    fullRepresentation: Item {
        id: fullRoot

        // Dimensiones cuadradas estilo Windows 11 (rejilla 3x3 que se expande verticalmente si > 9 apps)
        readonly property int effectiveColumns: 3
        readonly property int itemCount: filteredAppsModel.count
        readonly property int displayRows: Math.max(3, Math.ceil(itemCount / effectiveColumns))
        readonly property int cellDimension: Math.round(Kirigami.Units.gridUnit * 2.66) // ~48px

        implicitWidth: (cellDimension * effectiveColumns) + (Kirigami.Units.largeSpacing * 2)
        implicitHeight: (cellDimension * Math.min(displayRows, 5)) + (Kirigami.Units.largeSpacing * 2)
        width: implicitWidth
        height: implicitHeight

        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight
        Layout.minimumWidth: implicitWidth
        Layout.minimumHeight: implicitHeight
        Layout.maximumWidth: implicitWidth
        Layout.maximumHeight: (cellDimension * 5) + (Kirigami.Units.largeSpacing * 2)

        // Cierre del menú al pulsar en áreas vacías del contenedor
        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: root.closeContextMenu()
        }

        Item {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing

            // Cuadrícula compacta de aplicaciones
            GridView {
                id: appsGrid
                anchors.fill: parent
                clip: true
                interactive: fullRoot.displayRows > 5
                visible: filteredAppsModel.count > 0

                cellWidth: fullRoot.cellDimension
                cellHeight: fullRoot.cellDimension

                model: filteredAppsModel
                delegate: TrayAppDelegate {
                    width: appsGrid.cellWidth
                    height: appsGrid.cellHeight
                    iconPixelSize: root.iconPixelSize
                    showLabelText: false
                }

                // Barra de desplazamiento estilizada si excede la altura máxima (más de 5 filas / 15 apps)
                PlasmaComponents.ScrollBar.vertical: PlasmaComponents.ScrollBar {
                    active: appsGrid.moving || appsGrid.flicking
                }
            }

            // Estado vacío cuando no hay aplicaciones en segundo plano
            ColumnLayout {
                anchors.centerIn: parent
                visible: filteredAppsModel.count === 0
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Icon {
                    Layout.alignment: Qt.AlignHCenter
                    width: Kirigami.Units.iconSizes.medium
                    height: Kirigami.Units.iconSizes.medium
                    source: "application-x-executable"
                    opacity: 0.35
                }

                PlasmaComponents.Label {
                    Layout.alignment: Qt.AlignHCenter
                    text: i18n("Sin apps")
                    opacity: 0.6
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                }
            }
        }
    }
}
