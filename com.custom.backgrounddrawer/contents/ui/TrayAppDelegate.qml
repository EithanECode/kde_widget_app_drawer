/*
    SPDX-FileCopyrightText: 2026 KDE Community
    SPDX-License-Identifier: LGPL-2.1-or-later
*/

import QtQuick
import QtQuick.Layouts
import QtQml.Models

import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

Item {
    id: delegateRoot

    z: mouseArea.drag.active ? 1 : 0

    property int iconPixelSize: Kirigami.Units.iconSizes.smallMedium
    property bool showLabelText: false
    readonly property int delegateIndex: DelegateModel.itemsIndex

    readonly property string appId: (model && model.Id) ? model.Id : ""
    readonly property string appTitle: (model && (model.Title || model.ToolTipTitle || model.Id)) ? (model.Title || model.ToolTipTitle || model.Id) : i18n("Aplicación")
    readonly property string appSubTitle: (model && model.ToolTipSubTitle) ? model.ToolTipSubTitle : ""
    readonly property var appIcon: (model && (model.Icon || model.IconName)) ? (model.Icon || model.IconName) : "application-x-executable"
    readonly property string appSource: (model && model.DataEngineSource) ? model.DataEngineSource : ""
    readonly property bool isMenuOnly: (model && model.ItemIsMenu) ? true : false

    // Contenedor visual con bordes redondeados y efecto hover/press estilo Windows 11
    Rectangle {
        id: bgHighlight
        anchors.fill: parent
        anchors.margins: 2
        radius: Math.round(Kirigami.Units.cornerRadius * 1.6)
        color: {
            if (mouseArea.containsPress) {
                return Qt.rgba(Kirigami.Theme.highlightColor.r,
                               Kirigami.Theme.highlightColor.g,
                               Kirigami.Theme.highlightColor.b, 0.28)
            }
            if (mouseArea.containsMouse) {
                return Qt.rgba(Kirigami.Theme.textColor.r,
                               Kirigami.Theme.textColor.g,
                               Kirigami.Theme.textColor.b, 0.12)
            }
            return "transparent"
        }

        border.color: mouseArea.containsMouse
            ? Qt.rgba(Kirigami.Theme.textColor.r,
                      Kirigami.Theme.textColor.g,
                      Kirigami.Theme.textColor.b, 0.15)
            : "transparent"
        border.width: 1

        Behavior on color {
            ColorAnimation { duration: Kirigami.Units.shortDuration }
        }
        Behavior on border.color {
            ColorAnimation { duration: Kirigami.Units.shortDuration }
        }

        ColumnLayout {
            anchors.centerIn: parent
            width: parent.width - 6
            spacing: 2

            Kirigami.Icon {
                id: iconItem
                Layout.alignment: Qt.AlignHCenter
                width: delegateRoot.iconPixelSize > 0
                    ? delegateRoot.iconPixelSize
                    : Kirigami.Units.iconSizes.smallMedium
                height: width
                source: delegateRoot.appIcon
                active: mouseArea.containsMouse
            }

            PlasmaComponents.Label {
                visible: delegateRoot.showLabelText
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                maximumLineCount: 1
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                text: delegateRoot.appTitle
            }
        }
    }

    // ToolTip al pasar el cursor (oculto inmediatamente cuando el menú contextual está activo)
    PlasmaComponents.ToolTip.visible: mouseArea.containsMouse && !root.isContextMenuOpen
    PlasmaComponents.ToolTip.text: delegateRoot.appSubTitle.length > 0
        ? (delegateRoot.appTitle + "\n" + delegateRoot.appSubTitle)
        : delegateRoot.appTitle
    PlasmaComponents.ToolTip.delay: Kirigami.Units.toolTipDelay

    Drag.active: mouseArea.drag.active
    Drag.source: delegateRoot
    Drag.hotSpot.x: width / 2
    Drag.hotSpot.y: height / 2

    // Gestión de interacción con ratón (clic izquierdo, clic derecho, rueda)
    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        drag.target: delegateRoot

        onPressed: root.beginAppDrag(delegateRoot.delegateIndex)
        onReleased: root.finishAppDrag()
        onCanceled: root.finishAppDrag()

        onClicked: mouse => {
            const globalPos = delegateRoot.mapToGlobal(mouse.x, mouse.y)

            if (mouse.button === Qt.LeftButton) {
                if (root.isContextMenuOpen) {
                    root.closeContextMenu()
                    return
                }
                if (delegateRoot.isMenuOnly) {
                    root.openAppContextMenu(delegateRoot.appSource, delegateRoot, globalPos.x, globalPos.y, delegateRoot.appId)
                } else {
                    root.activateApp(delegateRoot.appSource, delegateRoot, globalPos.x, globalPos.y, delegateRoot.appId)
                }
            } else if (mouse.button === Qt.RightButton) {
                root.openAppContextMenu(delegateRoot.appSource, delegateRoot, globalPos.x, globalPos.y, delegateRoot.appId)
            } else if (mouse.button === Qt.MiddleButton) {
                root.sendDbusMethod(delegateRoot.appSource, "SecondaryActivate", globalPos.x, globalPos.y, delegateRoot.appId)
            }
        }

        onWheel: wheel => {
            if (wheel.angleDelta.y !== 0) {
                root.sendDbusScroll(delegateRoot.appSource, wheel.angleDelta.y, "vertical")
            } else if (wheel.angleDelta.x !== 0) {
                root.sendDbusScroll(delegateRoot.appSource, wheel.angleDelta.x, "horizontal")
            }
        }

    }

    DropArea {
        anchors.fill: parent
        z: 1

        onEntered: root.updateAppDragTarget(delegateRoot.delegateIndex)
    }
}
