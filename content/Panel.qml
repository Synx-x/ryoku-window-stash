pragma ComponentBehavior: Bound

import QtQuick
import Ryoku.PluginKit.Singletons

Item {
    id: root
    property var pluginApi
    property string density: "full"
    property real s: 1
    property real widthBudget: 320
    property bool active: false
    readonly property var service: pluginApi ? pluginApi.mainInstance : null
    readonly property var entries: service ? service.entries : []
    readonly property int count: entries.length
    readonly property color seal: Theme.accent
    readonly property color ink: Theme.bright
    readonly property color sumiHi: Theme.dim
    readonly property color sep: Theme.frameBorder
    readonly property color fillIdle: Qt.rgba(0, 0, 0, 0.12)
    readonly property color fillHover: Qt.rgba(seal.r, seal.g, seal.b, 0.10)
    readonly property color fillActive: Qt.rgba(seal.r, seal.g, seal.b, 0.18)
    readonly property real buttonRadius: 6 * root.s

    property string query: ""
    property string selectedAddress: ""

    readonly property var filteredEntries: {
        const q = root.query.trim().toLowerCase()
        if (!q) return root.entries
        return root.entries.filter(entry =>
            String(entry.title || "").toLowerCase().includes(q)
            || String(entry.class || "").toLowerCase().includes(q)
            || String(entry.from_workspace || "").toLowerCase().includes(q))
    }

    readonly property int workspaceCount: {
        const seen = ({})
        for (let i = 0; i < root.entries.length; i++)
            seen[String(root.entries[i].from_workspace || "?")] = true
        return Object.keys(seen).length
    }

    implicitWidth: root.widthBudget
    implicitHeight: column.implicitHeight

    HoverHandler {
        onHoveredChanged: if (root.service) root.service.hoverChanged("panel", hovered)
    }

    component Label: Text {
        color: root.sumiHi
        font.family: Theme.mono
        font.pixelSize: 10 * root.s
        font.letterSpacing: 1
    }

    component ActionButton: Rectangle {
        id: action
        property string label: ""
        property bool primary: false
        property bool danger: false
        signal activated()
        implicitWidth: actionText.implicitWidth + 18 * root.s
        height: 27 * root.s
        radius: root.buttonRadius
        color: action.primary ? root.seal : actionMouse.containsMouse
            ? (action.danger ? Qt.rgba(0.78, 0.18, 0.15, 0.22) : root.fillHover)
            : root.fillIdle
        border.color: action.primary ? root.seal : actionMouse.containsMouse
            ? (action.danger ? Theme.verm : root.seal) : root.sep
        border.width: 1
        Behavior on color { ColorAnimation { duration: 120 } }
        Text {
            id: actionText
            anchors.centerIn: parent
            text: action.label
            color: action.primary ? Theme.cardBot : action.danger && actionMouse.containsMouse ? Theme.verm : root.ink
            font.family: Theme.mono
            font.pixelSize: 10 * root.s
        }
        MouseArea {
            id: actionMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: action.activated()
        }
    }

    Column {
        id: column
        width: parent.width
        spacing: 8 * root.s

        Item {
            width: parent.width
            height: 22 * root.s
            Text {
                id: panelTitle
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "WINDOW STASH"
                color: root.ink
                font.family: Theme.mono
                font.pixelSize: 13 * root.s
                font.letterSpacing: 1.5
                font.weight: Font.Medium
            }
            Rectangle {
                id: countBadge
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: countText.implicitWidth + 12 * root.s
                height: 18 * root.s
                radius: 9 * root.s
                color: root.count > 0 ? root.fillActive : root.fillIdle
                border.color: root.count > 0 ? root.seal : root.sep
                border.width: 1
                Text {
                    id: countText
                    anchors.centerIn: parent
                    text: String(root.count).padStart(2, "0")
                    color: root.count > 0 ? root.seal : root.sumiHi
                    font.family: Theme.mono
                    font.pixelSize: 10 * root.s
                }
            }
        }

        Rectangle { width: parent.width; height: 1; color: root.sep }

        Row {
            width: parent.width
            height: 27 * root.s
            Label {
                id: summaryLabel
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - restoreLatestButton.width - 8 * root.s
                text: root.count > 0
                    ? root.count + (root.count === 1 ? " WINDOW" : " WINDOWS") + "  ·  " + root.workspaceCount + " WORKSPACES"
                    : "NO WINDOWS STASHED"
            }
            ActionButton {
                id: restoreLatestButton
                anchors.verticalCenter: parent.verticalCenter
                visible: root.count > 0
                label: "Restore latest  ↶"
                primary: true
                onActivated: if (root.service) root.service.restoreLatest()
            }
        }

        Rectangle { width: parent.width; height: 30 * root.s; radius: root.buttonRadius; color: root.fillIdle; border.color: root.sep; border.width: 1
            TextInput {
                id: searchInput
                anchors.fill: parent
                anchors.leftMargin: 9 * root.s
                anchors.rightMargin: 26 * root.s
                verticalAlignment: TextInput.AlignVCenter
                color: root.ink
                selectionColor: root.seal
                selectedTextColor: Theme.cardBot
                font.family: Theme.mono
                font.pixelSize: 10 * root.s
                text: root.query
                onTextChanged: root.query = text
                Accessible.name: "Search stashed windows"
                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    text: "⌕  SEARCH WINDOWS"
                    color: root.sumiHi
                    font.family: Theme.mono
                    font.pixelSize: 10 * root.s
                    visible: !searchInput.text && !searchInput.activeFocus
                }
            }
            Text {
                anchors.right: parent.right
                anchors.rightMargin: 9 * root.s
                anchors.verticalCenter: parent.verticalCenter
                text: root.query ? "×" : "⌕"
                color: root.sumiHi
                font.family: Theme.mono
                font.pixelSize: 13 * root.s
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -5 * root.s
                    enabled: !!root.query
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.query = ""; searchInput.text = "" }
                }
            }
        }

        Item {
            width: parent.width
            height: 16 * root.s
            Label { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "STASHED WINDOWS" }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                text: root.query ? root.filteredEntries.length + " MATCHES" : "NEWEST FIRST"
                color: root.seal
                font.family: Theme.mono
                font.pixelSize: 9 * root.s
                font.letterSpacing: 0.5
            }
        }

        Flickable {
            id: listFlick
            width: parent.width
            height: Math.min(windowList.implicitHeight, 250 * root.s)
            contentHeight: windowList.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            visible: root.filteredEntries.length > 0

            Column {
                id: windowList
                width: listFlick.width
                spacing: 4 * root.s

                Repeater {
                    model: root.filteredEntries
                    delegate: Column {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property bool expanded: root.selectedAddress === String(modelData.address)
                        width: windowList.width
                        spacing: 4 * root.s

                        Rectangle {
                            width: parent.width
                            height: 36 * root.s
                            radius: root.buttonRadius
                            readonly property bool hot: tileMouse.containsMouse || tile.expanded
                            color: tile.expanded ? root.fillActive : hot ? root.fillHover : root.fillIdle
                            border.color: tile.expanded || hot ? root.seal : root.sep
                            border.width: 1
                            Behavior on color { ColorAnimation { duration: 120 } }

                            Rectangle {
                                anchors.left: parent.left
                                anchors.leftMargin: 7 * root.s
                                anchors.verticalCenter: parent.verticalCenter
                                width: 23 * root.s
                                height: 23 * root.s
                                radius: 5 * root.s
                                color: Qt.rgba(root.seal.r, root.seal.g, root.seal.b, 0.12)
                                border.color: root.sep
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: String(tile.modelData.class || "?").slice(0, 1).toUpperCase()
                                    color: root.seal
                                    font.family: Theme.mono
                                    font.pixelSize: 11 * root.s
                                    font.weight: Font.Medium
                                }
                            }
                            Column {
                                anchors.left: parent.left
                                anchors.leftMargin: 38 * root.s
                                anchors.right: chevron.left
                                anchors.rightMargin: 8 * root.s
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2 * root.s
                                Text {
                                    width: parent.width
                                    text: tile.modelData.title || tile.modelData.class || "Window"
                                    color: tile.expanded || tileMouse.containsMouse ? root.seal : root.ink
                                    elide: Text.ElideRight
                                    font.family: Theme.mono
                                    font.pixelSize: 10 * root.s
                                }
                                Text {
                                    width: parent.width
                                    text: (tile.modelData.class || "APP") + "  ·  WS " + (tile.modelData.from_workspace || "?")
                                    color: root.sumiHi
                                    elide: Text.ElideRight
                                    font.family: Theme.mono
                                    font.pixelSize: 9 * root.s
                                }
                            }
                            Text {
                                id: chevron
                                anchors.right: parent.right
                                anchors.rightMargin: 9 * root.s
                                anchors.verticalCenter: parent.verticalCenter
                                text: tile.expanded ? "−" : "+"
                                color: tile.expanded ? root.seal : root.sumiHi
                                font.family: Theme.mono
                                font.pixelSize: 13 * root.s
                            }
                            MouseArea {
                                id: tileMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.selectedAddress = tile.expanded ? "" : String(tile.modelData.address)
                                Accessible.name: "" + (tile.modelData.title || tile.modelData.class || "Window") + ", workspace " + tile.modelData.from_workspace
                                Accessible.role: Accessible.Button
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: tile.expanded ? detailColumn.implicitHeight + 14 * root.s : 0
                            visible: height > 0
                            clip: true
                            radius: root.buttonRadius
                            color: root.fillIdle
                            border.color: root.sep
                            border.width: 1
                            Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                            Column {
                                id: detailColumn
                                x: 8 * root.s
                                y: 7 * root.s
                                width: parent.width - 16 * root.s
                                spacing: 5 * root.s
                                Text {
                                    width: parent.width
                                    text: tile.modelData.title || "Untitled window"
                                    color: root.sumiHi
                                    wrapMode: Text.WrapAnywhere
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    font.family: Theme.mono
                                    font.pixelSize: 9 * root.s
                                }
                                Row {
                                    spacing: 6 * root.s
                                    ActionButton {
                                        label: "RESTORE"
                                        primary: true
                                        onActivated: if (root.service) root.service.restore(String(tile.modelData.address))
                                    }
                                    ActionButton {
                                        label: "CLOSE"
                                        danger: true
                                        onActivated: if (root.service) root.service.closeWindow(String(tile.modelData.address))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        Item {
            width: parent.width
            height: 56 * root.s
            visible: root.filteredEntries.length === 0
            Column {
                anchors.centerIn: parent
                spacing: 4 * root.s
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.count === 0 ? "STASH IS EMPTY" : "NO WINDOWS MATCH"
                    color: root.ink
                    font.family: Theme.mono
                    font.pixelSize: 10 * root.s
                    font.letterSpacing: 1
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.count === 0 ? "Super+C stashes the focused window" : "Try a different title or app name"
                    color: root.sumiHi
                    font.family: Theme.mono
                    font.pixelSize: 9 * root.s
                }
            }
        }

        Text {
            width: parent.width
            visible: !!(root.service && root.service.error)
            text: root.service ? root.service.error : ""
            color: Theme.verm
            wrapMode: Text.WordWrap
            font.family: Theme.mono
            font.pixelSize: 9 * root.s
        }
    }
}
