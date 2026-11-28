/*
    SPDX-FileCopyrightText: 2026 KDE Community
    SPDX-License-Identifier: LGPL-2.1-or-later
*/

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtQml.Models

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
    readonly property bool autoCaptureEnabled: (!Plasmoid || !Plasmoid.configuration || Plasmoid.configuration.autoCaptureApps === undefined) ? true : Boolean(Plasmoid.configuration.autoCaptureApps)
    readonly property var hiddenAppsList: (Plasmoid && Plasmoid.configuration && Plasmoid.configuration.hiddenApps) ? Plasmoid.configuration.hiddenApps : []
    readonly property int gridColumnsCount: (Plasmoid && Plasmoid.configuration && Plasmoid.configuration.gridColumns > 0) ? Plasmoid.configuration.gridColumns : 3
    readonly property int iconPixelSize: (Plasmoid && Plasmoid.configuration && Plasmoid.configuration.iconSize > 0) ? Plasmoid.configuration.iconSize : Kirigami.Units.iconSizes.smallMedium
    readonly property bool showLabelsEnabled: (Plasmoid && Plasmoid.configuration && Plasmoid.configuration.showLabels) ? true : false
    readonly property int cellDimension: Math.round(Kirigami.Units.gridUnit * (root.showLabelsEnabled ? 3.4 : 2.66))
    readonly property var savedAppOrder: (Plasmoid && Plasmoid.configuration && Plasmoid.configuration.appOrder) ? Plasmoid.configuration.appOrder : []
    readonly property bool isContextMenuOpen: dynamicContextMenu.visible

    // Servicios/demonios del sistema que no son aplicaciones de usuario
    readonly property var systemExcludedIds: [
        "firewall-applet",
        "Fcitx",
        "fcitx",
        "ibus-ui-gtk3",
        "org.kde.kded6"
    ]

    property string _lastSyncedSignature: ""
    property int _draggedAppFromIndex: -1
    property int _draggedAppToIndex: -1

    onHiddenAppsListChanged: {
        filteredAppsModel.invalidateFilter()
        systraySyncTimer.restart()
    }

    onAutoCaptureEnabledChanged: {
        if (autoCaptureEnabled) {
            _lastSyncedSignature = ""
            systraySyncTimer.restart()
        }
    }

    Component.onCompleted: {
        systraySyncTimer.restart()
    }

    function isSystemExcluded(appId, category) {
        if (category === "Hardware") {
            return true
        }
        if (appId && root.systemExcludedIds.indexOf(appId) !== -1) {
            return true
        }
        return false
    }

    function closeContextMenu() {
        if (dynamicContextMenu.visible) {
            dynamicContextMenu.dismiss()
        }
    }

    function appIdAtVisualIndex(index) {
        if (index < 0 || index >= appsVisualModel.items.count) {
            return ""
        }
        const item = appsVisualModel.items.get(index)
        return item && item.model && item.model.Id ? String(item.model.Id) : ""
    }

    function applySavedAppOrder() {
        if (!appsVisualModel || !appsVisualModel.items) {
            return
        }

        const savedOrder = root.savedAppOrder || []
        const itemCount = appsVisualModel.items.count
        let targetIndex = 0

        for (let savedIndex = 0; savedIndex < savedOrder.length; ++savedIndex) {
            const appId = String(savedOrder[savedIndex] || "")
            if (!appId) {
                continue
            }

            let currentIndex = -1
            for (let index = targetIndex; index < itemCount; ++index) {
                if (root.appIdAtVisualIndex(index) === appId) {
                    currentIndex = index
                    break
                }
            }

            if (currentIndex !== -1) {
                if (currentIndex !== targetIndex) {
                    appsVisualModel.items.move(currentIndex, targetIndex, 1)
                }
                ++targetIndex
            }
        }
    }

    function persistAppOrder() {
        const order = []
        const savedOrder = root.savedAppOrder || []

        for (let index = 0; index < appsVisualModel.items.count; ++index) {
            const appId = root.appIdAtVisualIndex(index)
            if (appId && order.indexOf(appId) === -1) {
                order.push(appId)
            }
        }

        for (let index = 0; index < savedOrder.length; ++index) {
            const appId = String(savedOrder[index] || "")
            if (appId && order.indexOf(appId) === -1) {
                order.push(appId)
            }
        }

        Plasmoid.configuration.appOrder = order
    }

    function moveAppOrder(fromIndex, toIndex) {
        const itemCount = appsVisualModel.items.count
        if (fromIndex < 0 || fromIndex >= itemCount || toIndex < 0 || toIndex >= itemCount || fromIndex === toIndex) {
            return
        }

        appsVisualModel.items.move(fromIndex, toIndex, 1)
        root.persistAppOrder()
    }

    function beginAppDrag(index) {
        root._draggedAppFromIndex = index
        root._draggedAppToIndex = index
    }

    function updateAppDragTarget(index) {
        if (root._draggedAppFromIndex !== -1) {
            root._draggedAppToIndex = index
        }
    }

    function finishAppDrag() {
        if (root._draggedAppFromIndex !== -1 && root._draggedAppToIndex !== -1) {
            root.moveAppOrder(root._draggedAppFromIndex, root._draggedAppToIndex)
        }
        root._draggedAppFromIndex = -1
        root._draggedAppToIndex = -1
    }

    // Modelo nativo interno de KDE Plasma para StatusNotifierItem
    PlasmaTray.StatusNotifierModel {
        id: rawSnModel
    }

    Connections {
        target: rawSnModel
        function onRowsInserted() { systraySyncTimer.restart() }
        function onDataChanged() { systraySyncTimer.restart() }
        function onModelReset() { systraySyncTimer.restart() }
    }

    // Debounce para agrupar ráfagas de registro SNI al iniciar sesión o abrir apps
    Timer {
        id: systraySyncTimer
        interval: 250
        repeat: false
        onTriggered: root.syncNativeSystray()
    }

    // Sincroniza automáticamente disabledStatusNotifiers en org.kde.plasma.systemtray
    // para que cualquier app nueva pase al cajón sin quedar duplicada fuera en el panel.
    function syncNativeSystray() {
        if (!root.autoCaptureEnabled) {
            return
        }

        const toDisable = []
        const toRestore = []
        const hiddenList = root.hiddenAppsList || []

        for (let i = 0; i < hiddenList.length; ++i) {
            const hId = String(hiddenList[i] || "").trim()
            if (hId && toRestore.indexOf(hId) === -1) {
                toRestore.push(hId)
            }
        }

        const totalRows = rawSnModel.rowCount()
        for (let row = 0; row < totalRows; ++row) {
            const idx = rawSnModel.index(row, 0)
            // Rol 258 = Id, Rol 260 = Category
            const rawId = rawSnModel.data(idx, 258)
            const category = rawSnModel.data(idx, 260)
            const appId = rawId ? String(rawId).trim() : ""

            if (!appId || root.isSystemExcluded(appId, category)) {
                continue
            }

            if (hiddenList.indexOf(appId) !== -1) {
                if (toRestore.indexOf(appId) === -1) {
                    toRestore.push(appId)
                }
            } else {
                if (toDisable.indexOf(appId) === -1) {
                    toDisable.push(appId)
                }
            }
        }

        const signature = toDisable.slice().sort().join(",") + "|" + toRestore.slice().sort().join(",")
        if (signature === root._lastSyncedSignature) {
            return
        }
        root._lastSyncedSignature = signature

        const script = [
            "var toDisable = " + JSON.stringify(toDisable) + ";",
            "var toRestore = " + JSON.stringify(toRestore) + ";",
            "var sysExcluded = " + JSON.stringify(root.systemExcludedIds) + ";",
            "var allPanels = panels();",
            "for (var i = 0; i < allPanels.length; i++) {",
            "    var p = allPanels[i];",
            "    var ids = p.widgetIds;",
            "    for (var j = 0; j < ids.length; j++) {",
            "        var w = p.widgetById(ids[j]);",
            "        if (w && w.type === 'org.kde.plasma.systemtray') {",
            "            w.currentConfigGroup = ['General'];",
            "            var cur = w.readConfig('disabledStatusNotifiers', []);",
            "            var list = [];",
            "            for (var k = 0; k < cur.length; k++) {",
            "                var item = String(cur[k] || '').trim();",
            "                if (item && list.indexOf(item) === -1 && toRestore.indexOf(item) === -1 && sysExcluded.indexOf(item) === -1) {",
            "                    list.push(item);",
            "                }",
            "            }",
            "            var same = (cur.length === list.length);",
            "            if (same) {",
            "                for (var m = 0; m < cur.length; m++) {",
            "                    if (String(cur[m] || '').trim() !== list[m]) { same = false; break; }",
            "                }",
            "            }",
            "            var changed = !same;",
            "            for (var d = 0; d < toDisable.length; d++) {",
            "                if (toDisable[d] && list.indexOf(toDisable[d]) === -1) {",
            "                    list.push(toDisable[d]);",
            "                    changed = true;",
            "                }",
            "            }",
            "            if (changed) {",
            "                w.writeConfig('disabledStatusNotifiers', list);",
            "                w.reloadConfig();",
            "            }",
            "        }",
            "    }",
            "}"
        ].join("\n")

        PlasmaDBus.SessionBus.asyncCall({
            service: "org.kde.plasmashell",
            path: "/PlasmaShell",
            iface: "org.kde.PlasmaShell",
            member: "evaluateScript",
            signature: "(s)",
            arguments: [script]
        }, () => {}, () => {
            // Permitir reintento posterior si plasmashell aún estaba iniciando
            root._lastSyncedSignature = ""
        })
    }

    // Filtro proxy universal para aplicaciones en segundo plano y exclusión configurada
    KItemModels.KSortFilterProxyModel {
        id: filteredAppsModel
        sourceModel: rawSnModel
        dynamicSortFilter: true

        filterRowCallback: (sourceRow, sourceParent) => {
            const idx = sourceModel.index(sourceRow, 0, sourceParent)
            // Rol 260 = Category, Rol 258 = Id
            const category = sourceModel.data(idx, 260)
            const appId = sourceModel.data(idx, 258)

            // Excluir hardware y servicios internos del sistema
            if (root.isSystemExcluded(appId, category)) {
                return false
            }

            // Excluir aplicaciones que el usuario desmarcó manualmente del cajón
            const hiddenList = root.hiddenAppsList
            if (appId && hiddenList.indexOf(appId) !== -1) {
                return false
            }

            // Aceptar universalmente cualquier categoría de app SNI (ApplicationStatus, Communications, SystemServices, etc.)
            return true
        }
    }

    DelegateModel {
        id: appsVisualModel
        model: filteredAppsModel

        delegate: TrayAppDelegate {
            width: root.cellDimension
            height: root.cellDimension
            iconPixelSize: root.iconPixelSize
            showLabelText: root.showLabelsEnabled
        }

        Component.onCompleted: Qt.callLater(root.applySavedAppOrder)
    }

    Connections {
        target: filteredAppsModel
        function onRowsInserted() { Qt.callLater(root.applySavedAppOrder) }
        function onRowsRemoved() { Qt.callLater(root.applySavedAppOrder) }
        function onModelReset() { Qt.callLater(root.applySavedAppOrder) }
    }

    onSavedAppOrderChanged: Qt.callLater(root.applySavedAppOrder)

    // Envía evento clic a com.canonical.dbusmenu respetando la firma estándar (isvu) con fallback a (isvi)
    function sendMenuEvent(service, menuPath, itemId) {
        PlasmaDBus.SessionBus.asyncCall({
            service: service,
            path: menuPath,
            iface: "com.canonical.dbusmenu",
            member: "Event",
            signature: "(isvu)",
            arguments: [itemId, "clicked", 0, 0]
        }, () => {}, () => {
            PlasmaDBus.SessionBus.asyncCall({
                service: service,
                path: menuPath,
                iface: "com.canonical.dbusmenu",
                member: "Event",
                signature: "(isvi)",
                arguments: [itemId, "clicked", 0, 0]
            })
        })
    }

    // Activación universal al hacer clic izquierdo sobre una app en el cajón
    function activateApp(dataEngineSource, visualItem, screenX, screenY, appId) {
        if (!dataEngineSource) return

        const slashIdx = dataEngineSource.indexOf('/')
        const service = slashIdx !== -1 ? dataEngineSource.substring(0, slashIdx) : dataEngineSource
        const path = slashIdx !== -1 ? dataEngineSource.substring(slashIdx) : "/StatusNotifierItem"

        // Caso conocido: Spotify utiliza MPRIS Raise y DBusMenu
        if (appId === "spotify-client" || service.indexOf("spotify") !== -1) {
            PlasmaDBus.SessionBus.asyncCall({
                service: "org.mpris.MediaPlayer2.spotify",
                path: "/org/mpris/MediaPlayer2",
                iface: "org.mpris.MediaPlayer2",
                member: "Raise"
            })
            sendMenuEvent(service, "/org/ayatana/NotificationItem/spotify_client/Menu", 3)
            root.expanded = false
            return
        }

        // Caso conocido: Discord expone abrir ventana mediante su DBusMenu además de Activate
        if (appId && appId.toLowerCase().indexOf("discord") !== -1) {
            sendMenuEvent(service, "/com/canonical/dbusmenu", 32)
            sendMenuEvent(service, "/com/canonical/dbusmenu", 31)
        }

        // Llamada estándar org.kde.StatusNotifierItem.Activate(x, y)
        PlasmaDBus.SessionBus.asyncCall({
            service: service,
            path: path,
            iface: "org.kde.StatusNotifierItem",
            member: "Activate",
            signature: "(ii)",
            arguments: [Math.round(screenX), Math.round(screenY)]
        }, () => {
            root.expanded = false
        }, () => {
            // Fallback 1: Activate sin argumentos
            PlasmaDBus.SessionBus.asyncCall({
                service: service,
                path: path,
                iface: "org.kde.StatusNotifierItem",
                member: "Activate"
            }, () => {
                root.expanded = false
            }, () => {
                // Fallback 2: Apps basadas en libappindicator/GTK que no implementan Activate
                // pero exponen menú contextual en su lugar
                root.openAppContextMenu(dataEngineSource, visualItem, screenX, screenY, appId)
            })
        })
    }

    // Funciones auxiliares para llamadas secundarias (SecondaryActivate, ContextMenu nativo)
    function sendDbusMethod(dataEngineSource, member, screenX, screenY, appId) {
        if (!dataEngineSource) return

        const slashIdx = dataEngineSource.indexOf('/')
        const service = slashIdx !== -1 ? dataEngineSource.substring(0, slashIdx) : dataEngineSource
        const path = slashIdx !== -1 ? dataEngineSource.substring(slashIdx) : "/StatusNotifierItem"

        PlasmaDBus.SessionBus.asyncCall({
            service: service,
            path: path,
            iface: "org.kde.StatusNotifierItem",
            member: member,
            signature: "(ii)",
            arguments: [Math.round(screenX), Math.round(screenY)]
        }, () => {}, () => {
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

    Component {
        id: subMenuComponent
        PlasmaComponents.Menu {}
    }

    function isDbusFalsy(prop) {
        if (prop === undefined || prop === null) return false
        if (prop === false || prop === 0 || prop === "0") return true
        if (typeof prop === "object" && prop.value !== undefined) {
            return prop.value === false || prop.value === 0 || prop.value === "0"
        }
        return false
    }

    function getDbusProp(prop, defaultVal) {
        if (prop === undefined || prop === null) return defaultVal
        if (typeof prop === "object" && prop.value !== undefined) return prop.value
        return prop
    }

    function populateMenuItems(targetMenu, children, service, menuPath, depth) {
        if (!children || depth > 3) return 0

        let addedCount = 0
        let lastItemWasSeparator = false

        for (let i = 0; i < children.length; ++i) {
            const child = children[i]
            if (!child || child.length < 2) continue

            const id = (child[0] !== null && typeof child[0] === "object" && child[0].value !== undefined)
                ? child[0].value
                : child[0]
            const props = child[1] || {}
            const subChildren = child[2] || []

            if (isDbusFalsy(props.visible)) {
                continue
            }

            const isSeparator = (getDbusProp(props.type, "") === "separator")
            if (isSeparator) {
                if (addedCount > 0 && !lastItemWasSeparator) {
                    targetMenu.addItem(menuSeparatorComponent.createObject(targetMenu))
                    lastItemWasSeparator = true
                    addedCount++
                }
                continue
            }

            let label = String(getDbusProp(props.label, ""))
            if (!label) continue

            // Eliminar mnemónicos de aceleradores (ej. "_Abrir" -> "Abrir", "__" -> "_")
            label = label.replace(/__/g, "\x00").replace(/_([a-zA-Z0-9])/g, "$1").replace(/\x00/g, "_")

            const isEnabled = !isDbusFalsy(props.enabled)
            const isSubmenu = (getDbusProp(props["children-display"], "") === "submenu") || (subChildren.length > 0)

            if (isSubmenu && subChildren.length > 0) {
                const subMenu = subMenuComponent.createObject(targetMenu, {
                    title: label,
                    enabled: isEnabled
                })
                const subAdded = populateMenuItems(subMenu, subChildren, service, menuPath, depth + 1)
                if (subAdded > 0) {
                    targetMenu.addMenu(subMenu)
                    lastItemWasSeparator = false
                    addedCount++
                    continue
                } else {
                    subMenu.destroy()
                }
            }

            const toggleType = getDbusProp(props["toggle-type"], "")
            const toggleState = getDbusProp(props["toggle-state"], -1)

            const item = menuItemComponent.createObject(targetMenu, {
                text: label,
                enabled: isEnabled,
                checkable: toggleType === "checkmark" || toggleType === "radio",
                checked: toggleState === 1
            })

            item.triggered.connect(() => {
                dynamicContextMenu.dismiss()
                root.sendMenuEvent(service, menuPath, id)
            })

            targetMenu.addItem(item)
            lastItemWasSeparator = false
            addedCount++
        }

        if (targetMenu.count > 0 && lastItemWasSeparator) {
            targetMenu.removeItem(targetMenu.itemAt(targetMenu.count - 1))
            addedCount--
        }

        return addedCount
    }

    function openAppContextMenu(dataEngineSource, visualItem, screenX, screenY, appId) {
        if (!dataEngineSource) return

        if (dynamicContextMenu.visible) {
            dynamicContextMenu.dismiss()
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
                sendDbusMethod(dataEngineSource, "ContextMenu", screenX, screenY, appId)
                return
            }

            // Notificar AboutToShow antes de pedir GetLayout (requerido por varias apps GTK/Qt para poblar menús dinámicos)
            PlasmaDBus.SessionBus.asyncCall({
                service: service,
                path: menuPath,
                iface: "com.canonical.dbusmenu",
                member: "AboutToShow",
                signature: "(i)",
                arguments: [0]
            }, () => {
                fetchAndShowMenuLayout(service, menuPath, dataEngineSource, visualItem, screenX, screenY, appId)
            }, () => {
                fetchAndShowMenuLayout(service, menuPath, dataEngineSource, visualItem, screenX, screenY, appId)
            })
        }, () => {
            sendDbusMethod(dataEngineSource, "ContextMenu", screenX, screenY, appId)
        })
    }

    function fetchAndShowMenuLayout(service, menuPath, dataEngineSource, visualItem, screenX, screenY, appId) {
        PlasmaDBus.SessionBus.asyncCall({
            service: service,
            path: menuPath,
            iface: "com.canonical.dbusmenu",
            member: "GetLayout",
            signature: "(iias)",
            arguments: [0, -1, []]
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
            const added = populateMenuItems(dynamicContextMenu, children, service, menuPath, 0)

            if (added > 0 && dynamicContextMenu.count > 0) {
                if (visualItem) {
                    dynamicContextMenu.popup(visualItem, 0, visualItem.height)
                } else {
                    dynamicContextMenu.popup()
                }
            } else {
                sendDbusMethod(dataEngineSource, "ContextMenu", screenX, screenY, appId)
            }
        }, () => {
            sendDbusMethod(dataEngineSource, "ContextMenu", screenX, screenY, appId)
        })
    }

    function sendDbusScroll(dataEngineSource, delta, orientation) {
        if (!dataEngineSource) return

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

        MouseArea {
            id: compactMouseArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.expanded = !root.expanded
        }
    }

    // =========================================================================
    // REPRESENTACIÓN COMPLETA (Popup cuadrado estilo Windows 11: 3x3 por defecto)
    // =========================================================================
    fullRepresentation: Item {
        id: fullRoot

        readonly property int effectiveColumns: root.gridColumnsCount
        readonly property int itemCount: filteredAppsModel.count
        readonly property int displayRows: Math.max(3, Math.ceil(itemCount / effectiveColumns))
        readonly property int cellDimension: root.cellDimension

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

                model: appsVisualModel

                move: Transition {
                    NumberAnimation {
                        properties: "x,y"
                        duration: 180
                        easing.type: Easing.OutCubic
                    }
                }

                moveDisplaced: Transition {
                    NumberAnimation {
                        properties: "x,y"
                        duration: 180
                        easing.type: Easing.OutCubic
                    }
                }

                // Barra de desplazamiento estilizada si excede la altura máxima (más de 5 filas)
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
