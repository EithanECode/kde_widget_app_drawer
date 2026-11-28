/*
    SPDX-FileCopyrightText: 2026 KDE Community
    SPDX-License-Identifier: LGPL-2.1-or-later
*/

import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts

import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.private.systemtray as PlasmaTray

KCM.SimpleKCM {
    id: configPage

    // Propiedades vinculadas a KConfig (prefijo cfg_)
    property alias cfg_autoCaptureApps: autoCaptureCheckBox.checked
    property alias cfg_gridColumns: columnsSpinBox.value
    property alias cfg_iconSize: iconSizeSpinBox.value
    property alias cfg_showLabels: showLabelsCheckBox.checked
    property var cfg_hiddenApps: (typeof Plasmoid !== "undefined" && Plasmoid.configuration && Plasmoid.configuration.hiddenApps) ? [].concat(Plasmoid.configuration.hiddenApps) : []

    readonly property var systemExcludedIds: ["firewall-applet", "Fcitx", "fcitx", "ibus-ui-gtk3", "org.kde.kded6"]

    // Helper para verificar si una app está oculta
    function isAppHidden(appId) {
        return cfg_hiddenApps.indexOf(appId) !== -1
    }

    // Alternar visibilidad de una app
    function toggleAppVisibility(appId, hide) {
        let list = [].concat(cfg_hiddenApps)
        const idx = list.indexOf(appId)
        if (hide && idx === -1) {
            list.push(appId)
        } else if (!hide && idx !== -1) {
            list.splice(idx, 1)
        }
        cfg_hiddenApps = list
    }

    PlasmaTray.StatusNotifierModel {
        id: detectedAppsModel
    }

    Kirigami.FormLayout {
        id: formLayout

        // =====================================================================
        // OPCIONES DE APARIENCIA Y DISEÑO
        // =====================================================================
        Kirigami.Separator {
            Kirigami.FormData.label: i18n("Diseño y cuadrícula")
            Kirigami.FormData.isSection: true
        }

        QQC2.SpinBox {
            id: columnsSpinBox
            Kirigami.FormData.label: i18n("Columnas en el cajón:")
            from: 2
            to: 8
            stepSize: 1
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: ""
            text: i18n("No hay un límite de aplicaciones: se muestran hasta cinco filas y puedes desplazarte para ver las demás.")
            opacity: 0.7
            font.pointSize: Kirigami.Theme.smallFont.pointSize
        }

        QQC2.SpinBox {
            id: iconSizeSpinBox
            Kirigami.FormData.label: i18n("Tamaño de iconos (px):")
            from: 22
            to: 64
            stepSize: 2
        }

        QQC2.CheckBox {
            id: showLabelsCheckBox
            Kirigami.FormData.label: i18n("Etiquetas de texto:")
            text: i18n("Mostrar nombre de la aplicación bajo el icono")
        }

        // =====================================================================
        // FILTRADO DE APLICACIONES EN SEGUNDO PLANO
        // =====================================================================
        Kirigami.Separator {
            Kirigami.FormData.label: i18n("Visibilidad de aplicaciones")
            Kirigami.FormData.isSection: true
        }

        QQC2.CheckBox {
            id: autoCaptureCheckBox
            Kirigami.FormData.label: i18n("Captura universal:")
            text: i18n("Mover automáticamente cualquier aplicación nueva al cajón (ocultándola de la bandeja nativa)")
        }

        PlasmaComponents.Label {
            Kirigami.FormData.label: ""
            text: i18n("Marca las aplicaciones que deseas guardar dentro del cajón (si desmarcas alguna, volverá a la bandeja normal del panel):")
            opacity: 0.7
            font.pointSize: Kirigami.Theme.smallFont.pointSize
        }

        ColumnLayout {
            Kirigami.FormData.label: i18n("Apps detectadas:")
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing

            Repeater {
                model: detectedAppsModel

                delegate: RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.mediumSpacing

                    // Filtrar entradas de hardware y servicios internos no deseados en la lista de configuración
                    visible: model.Category !== "Hardware"
                        && (!model.Id || configPage.systemExcludedIds.indexOf(model.Id) === -1)
                        && (model.Id || model.Title)

                    Kirigami.Icon {
                        width: Kirigami.Units.iconSizes.smallMedium
                        height: width
                        source: model.Icon || model.IconName || "application-x-executable"
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        PlasmaComponents.Label {
                            text: model.Title || model.ToolTipTitle || model.Id || i18n("Desconocida")
                            font.bold: true
                        }

                        PlasmaComponents.Label {
                            text: "ID: " + (model.Id || i18n("sin identificador"))
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            opacity: 0.6
                        }
                    }

                    QQC2.CheckBox {
                        text: i18n("Mostrar")
                        checked: !configPage.isAppHidden(model.Id)
                        onToggled: {
                            configPage.toggleAppVisibility(model.Id, !checked)
                        }
                    }
                }
            }

            PlasmaComponents.Label {
                visible: detectedAppsModel.rowCount() === 0
                text: i18n("No hay aplicaciones en segundo plano registradas en este momento.")
                opacity: 0.6
                font.italic: true
            }
        }

        // =====================================================================
        // GESTIÓN MANUAL DE IDs OCULTOS
        // =====================================================================
        Kirigami.Separator {
            Kirigami.FormData.label: i18n("Lista negra manual")
            Kirigami.FormData.isSection: true
        }

        RowLayout {
            Kirigami.FormData.label: i18n("Ocultar por ID:")
            Layout.fillWidth: true

            QQC2.TextField {
                id: manualAppIdField
                Layout.fillWidth: true
                placeholderText: i18n("Ejemplo: discord_status_icon_1")
            }

            QQC2.Button {
                text: i18n("Ocultar")
                icon.name: "list-add"
                enabled: manualAppIdField.text.trim().length > 0
                onClicked: {
                    const idToHide = manualAppIdField.text.trim()
                    if (idToHide.length > 0) {
                        configPage.toggleAppVisibility(idToHide, true)
                        manualAppIdField.text = ""
                    }
                }
            }
        }

        ColumnLayout {
            Kirigami.FormData.label: i18n("IDs actualmente ocultos:")
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing / 2

            Repeater {
                model: configPage.cfg_hiddenApps

                delegate: RowLayout {
                    Layout.fillWidth: true

                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: modelData
                        font.family: "monospace"
                    }

                    QQC2.ToolButton {
                        icon.name: "edit-delete"
                        display: QQC2.AbstractButton.IconOnly
                        onClicked: {
                            configPage.toggleAppVisibility(modelData, false)
                        }
                    }
                }
            }

            PlasmaComponents.Label {
                visible: configPage.cfg_hiddenApps.length === 0
                text: i18n("Ninguna aplicación en la lista de ocultas.")
                opacity: 0.5
            }
        }
    }
}
