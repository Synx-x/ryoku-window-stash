pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import Ryoku.PluginKit.Singletons

Item {
    id: root
    property var pluginApi
    property var screen
    property bool active: false
    property string density: "glyph"
    property real s: 1
    property real widthBudget: 220
    readonly property var overlayScreen: {
        if (root.screen) return root.screen
        const hostWindow = root.Window.window
        const screenName = hostWindow && hostWindow.screen ? hostWindow.screen.name : ""
        return Quickshell.screens.find(output => output.name === screenName)
            || Quickshell.screens[0] || null
    }

    function screenAt(x, y) {
        return Quickshell.screens.find(output =>
            x >= output.x && x < output.x + output.width
            && y >= output.y && y < output.y + output.height)
            || root.overlayScreen
    }
    readonly property var service: pluginApi ? pluginApi.mainInstance : null
    readonly property bool showCount: !pluginApi || !pluginApi.pluginSettings
        || pluginApi.pluginSettings.showCount !== false
    property bool hovered: false
    property bool modalOpen: false
    property var modalScreen: null
    readonly property bool engaged: root.active || root.hovered || root.modalOpen

    implicitWidth: row.implicitWidth + 8 * root.s
    implicitHeight: 26 * root.s

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 5 * root.s

        Item {
            width: stashRow.implicitWidth + 4 * root.s
            height: 24 * root.s
            Accessible.role: Accessible.Button
            Accessible.name: "Open window stash, " + (root.service ? root.service.count : 0) + " windows"

            Row {
                id: stashRow
                anchors.centerIn: parent
                spacing: 4 * root.s
                Shape {
                    id: stashGlyph
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16 * root.s
                    height: 16 * root.s
                    preferredRendererType: Shape.CurveRenderer
                    property color tone: root.engaged || (root.service && root.service.count > 0) ? Theme.accent : Theme.dim
                    Behavior on tone { ColorAnimation { duration: 150 } }
                    ShapePath {
                        strokeColor: stashGlyph.tone
                        strokeWidth: 1.35 * root.s
                        fillColor: "transparent"
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        startX: 2 * root.s; startY: 1.5 * root.s
                        PathLine { x: 14 * root.s; y: 1.5 * root.s }
                        PathLine { x: 14 * root.s; y: 8 * root.s }
                        PathMove { x: 2 * root.s; y: 1.5 * root.s }
                        PathLine { x: 2 * root.s; y: 8 * root.s }
                        PathLine { x: 5 * root.s; y: 8 * root.s }
                        PathMove { x: 11 * root.s; y: 8 * root.s }
                        PathLine { x: 14 * root.s; y: 8 * root.s }
                        PathMove { x: 2 * root.s; y: 4.5 * root.s }
                        PathLine { x: 14 * root.s; y: 4.5 * root.s }
                        PathMove { x: 8 * root.s; y: 6.5 * root.s }
                        PathLine { x: 8 * root.s; y: 12 * root.s }
                        PathLine { x: 5.8 * root.s; y: 9.8 * root.s }
                        PathMove { x: 8 * root.s; y: 12 * root.s }
                        PathLine { x: 10.2 * root.s; y: 9.8 * root.s }
                        PathMove { x: 3 * root.s; y: 14.5 * root.s }
                        PathLine { x: 13 * root.s; y: 14.5 * root.s }
                    }
                }
                Rectangle {
                    visible: root.showCount
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(15 * root.s, countLabel.implicitWidth + 8 * root.s)
                    height: 15 * root.s
                    radius: 999 * root.s
                    color: root.service && root.service.count > 0 ? Theme.accent : "transparent"
                    border.width: root.service && root.service.count > 0 ? 0 : 1
                    border.color: root.engaged ? Theme.accent : Theme.frameBorder
                    Text {
                        id: countLabel
                        anchors.centerIn: parent
                        text: root.service ? String(root.service.count) : "0"
                        color: root.service && root.service.count > 0 ? Theme.cardBot : Theme.dim
                        font.family: Theme.mono
                        font.pixelSize: 9 * root.s
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    if (root.modalOpen) {
                        root.modalOpen = false
                    } else {
                        const globalPoint = mapToGlobal(mouse.x, mouse.y)
                        root.modalScreen = root.screenAt(globalPoint.x, globalPoint.y)
                        root.modalOpen = true
                    }
                }
            }
        }

        Rectangle {
            width: 1 * root.s
            height: 15 * root.s
            anchors.verticalCenter: parent.verticalCenter
            color: Theme.frameBorder
            opacity: 0.8
        }

        Item {
            width: 18 * root.s
            height: 24 * root.s
            Accessible.role: Accessible.Button
            Accessible.name: "Restore newest stashed window"
            Text {
                anchors.centerIn: parent
                text: "↶"
                color: root.service && root.service.count > 0
                    ? (root.engaged ? Theme.accent : Theme.bright) : Theme.dim
                opacity: root.service && root.service.count > 0 ? 1 : 0.35
                font.pixelSize: 14 * root.s
                Behavior on color { ColorAnimation { duration: 150 } }
            }
            MouseArea {
                anchors.fill: parent
                enabled: root.service && root.service.count > 0
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.service.restoreLatest()
            }
        }
    }

    HoverHandler {
        onHoveredChanged: root.hovered = hovered
    }

    PanelWindow {
        id: modalWindow
        screen: root.modalScreen || root.overlayScreen
        visible: root.modalOpen
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "window-stash-modal"
        // Constant, not bound to modalOpen: a binding flips in the same tick the
        // layer maps, and the compositor can read the old None, so the carousel
        // got no keys until the pointer moved. Hidden means unmapped, so no grab.
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        // No scrim: the carousel floats over the live desktop, like the wallpaper picker.
        FocusScope {
            anchors.fill: parent
            focus: root.modalOpen
            Keys.onEscapePressed: root.modalOpen = false

            MouseArea {
                anchors.fill: parent
                enabled: !modalContent.item
                onClicked: root.modalOpen = false
            }

            Loader {
                id: modalContent
                anchors.fill: parent
                focus: true
                active: root.modalOpen
                source: Qt.resolvedUrl("Panel.qml?v=0.1.8")
                onLoaded: if (item) { item.pluginApi = root.pluginApi; item.s = root.s; item.forceActiveFocus() }
            }

            Connections {
                target: modalContent.item
                function onCloseRequested() { root.modalOpen = false }
            }
        }
    }
}
