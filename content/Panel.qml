pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Ryoku.PluginKit.Singletons

// Window Stash carousel. A 1:1 port of the Ryoku wallpaper carousel
// (qsbar/panels/ImageCarouselCarousel.qml): skewed slices, the selected one
// expands in the centre, no scrim. Colours map seal -> accent, ink -> bright,
// paper -> cardBot.
Item {
    id: panel
    property var pluginApi
    property real s: 1
    signal closeRequested()

    readonly property var service: pluginApi ? pluginApi.mainInstance : null
    readonly property var imageArray: service && service.entries ? service.entries : []
    property int selectedIndex: 0
    property string filterText: ""
    readonly property bool ready: true

    // ── Carousel geometry (same values as the wallpaper carousel) ──
    readonly property int expandedW: 768
    readonly property int expandedH: 432
    readonly property int sliceW:    108
    readonly property int sliceH:    390
    readonly property int sliceGap:  -30
    readonly property int skew:       28

    // ── colours ──
    readonly property color selBorder:   Theme.accent
    readonly property color unselBorder: Qt.rgba(Theme.bright.r, Theme.bright.g, Theme.bright.b, 0.22)
    readonly property color dimColor:    Theme.cardBot
    readonly property color footerText:  panel.readableAccent(Theme.accent)
    readonly property color footerDim:   Qt.rgba(footerText.r, footerText.g, footerText.b, 0.68)

    function luma(c) { return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b }
    function readableAccent(c) {
        var y = luma(c)
        if (y < 0.30) return Qt.lighter(c, 2.05)
        if (y < 0.42) return Qt.lighter(c, 1.55)
        if (y > 0.82) return Qt.darker(c, 1.45)
        return c
    }

    // ── filtering (mirrors ImagePickerModel matchCount / filteredPos) ──
    function haystack(e) {
        return (String(e.title || "") + " " + String(e.class || "") + " ws "
                + String(e.from_workspace || "")).toLowerCase()
    }
    function itemMatches(i) {
        var q = panel.filterText.trim().toLowerCase()
        if (!q) return true
        var e = panel.imageArray[i]
        if (!e) return false
        var h = panel.haystack(e)
        return q.split(/\s+/).every(function(t) { return h.indexOf(t) >= 0 })
    }
    function matchCount() {
        var n = 0
        for (var i = 0; i < panel.imageArray.length; i++) if (panel.itemMatches(i)) n++
        return n
    }
    function filteredPos(i) {
        var p = 0
        for (var j = 0; j < i; j++) if (panel.itemMatches(j)) p++
        return p
    }
    function selectedFiltPos() { return panel.filteredPos(panel.selectedIndex) }
    function selectAdjacent(dir) {
        var n = panel.imageArray.length
        if (n === 0) return
        var i = panel.selectedIndex
        for (var k = 0; k < n; k++) {
            i += dir
            if (i < 0 || i >= n) return
            if (panel.itemMatches(i)) { panel.selectedIndex = i; return }
        }
    }
    function snapToMatch() {
        if (panel.itemMatches(panel.selectedIndex)) return
        for (var i = 0; i < panel.imageArray.length; i++)
            if (panel.itemMatches(i)) { panel.selectedIndex = i; return }
    }
    onFilterTextChanged: panel.snapToMatch()
    onImageArrayChanged: {
        if (panel.selectedIndex >= panel.imageArray.length)
            panel.selectedIndex = Math.max(0, panel.imageArray.length - 1)
        panel.snapToMatch()
    }

    function selectedEntry() {
        return panel.itemMatches(panel.selectedIndex) ? panel.imageArray[panel.selectedIndex] || null : null
    }
    function applySelected() {
        var e = panel.selectedEntry()
        if (!e || !panel.service) return
        panel.service.restore(String(e.address))
        panel.closeRequested()
    }
    function closeSelected() {
        var e = panel.selectedEntry()
        if (e && panel.service) panel.service.closeWindow(String(e.address))
    }
    function currentLabel() {
        var e = panel.selectedEntry()
        if (!e) return ""
        return String(e.title || e.class || "Untitled window")
    }
    function currentMeta() {
        var e = panel.selectedEntry()
        if (!e) return ""
        var mib = Number(e.rss_kib || 0) / 1024
        var ram = mib >= 1024 ? (mib / 1024).toFixed(1) + " GiB" : Math.round(mib) + " MiB"
        return String(e.class || "Unknown app") + "  ·  WS " + String(e.from_workspace || "?") + "  ·  " + ram
    }
    function previewUrl(e) {
        var p = e ? String(e.preview || "") : ""
        if (!p) return ""
        return p.indexOf("/") === 0 ? "file://" + p : p
    }

    function handleKey(event) {
        if (event.key === Qt.Key_Escape) {
            if (panel.filterText) panel.filterText = ""
            else panel.closeRequested()
            event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            panel.applySelected(); event.accepted = true
        } else if (event.key === Qt.Key_Delete) {
            panel.closeSelected(); event.accepted = true
        } else if (event.key === Qt.Key_Backspace) {
            if (panel.filterText.length > 0) panel.filterText = panel.filterText.slice(0, -1)
            event.accepted = true
        } else if (event.key === Qt.Key_Left || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier)) || event.key === Qt.Key_Backtab) {
            panel.selectAdjacent(-1); event.accepted = true
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
            panel.selectAdjacent(1); event.accepted = true
        } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32
                   && event.text.charCodeAt(0) !== 127
                   && (event.modifiers === Qt.NoModifier || event.modifiers === Qt.ShiftModifier)) {
            if (event.text !== " " || (panel.filterText.length > 0 && !panel.filterText.endsWith(" ")))
                panel.filterText += event.text
            event.accepted = true
        }
    }

    focus: true
    Keys.priority: Keys.BeforeItem
    Keys.onPressed: function(event) { panel.handleKey(event) }

    // NO scrim - the carousel floats over the live desktop.
    MouseArea {
        anchors.fill: parent
        onClicked: panel.closeRequested()
        onWheel: function(wheel) { panel.selectAdjacent(wheel.angleDelta.y < 0 ? 1 : -1) }
    }

    Text {
        visible: panel.imageArray.length > 0 && panel.matchCount() === 0
        anchors.centerIn: parent
        horizontalAlignment: Text.AlignHCenter
        text: "No matches: " + panel.filterText + "\n\nBackspace to edit, or Esc to clear"
        color: Theme.bright
        style: Text.Outline; styleColor: Qt.rgba(0, 0, 0, 0.6)
        font.family: Theme.mono; font.pixelSize: 16; font.letterSpacing: 1
    }
    Text {
        visible: panel.imageArray.length === 0
        anchors.centerIn: parent
        horizontalAlignment: Text.AlignHCenter
        text: "Stash is empty\n\nSuper+C stashes the focused window\nEsc or click to close"
        color: Theme.bright
        style: Text.Outline; styleColor: Qt.rgba(0, 0, 0, 0.6)
        font.family: Theme.mono; font.pixelSize: 18
    }

    // ── Carousel ──
    Item {
        id: carousel
        visible: panel.imageArray.length > 0
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -40
        width: panel.expandedW + 13 * (panel.sliceW + panel.sliceGap)
        height: panel.expandedH

        readonly property real itemStep: panel.sliceW + panel.sliceGap
        readonly property real previewX: (width - panel.expandedW) / 2

        Repeater {
            model: panel.imageArray.length

            delegate: Item {
                id: slice
                required property int index

                readonly property var  imgData:  panel.imageArray[index]
                readonly property bool matched:  panel.itemMatches(index)
                readonly property int  relIdx:   panel.filteredPos(index) - panel.selectedFiltPos()
                readonly property bool selected: matched && index === panel.selectedIndex
                readonly property bool nearby:   matched && Math.abs(relIdx) <= 14
                readonly property string thumbPath: panel.previewUrl(imgData)

                visible: nearby
                x: selected ? carousel.previewX
                             : (relIdx < 0 ? carousel.previewX + relIdx * carousel.itemStep
                                           : carousel.previewX + panel.expandedW + panel.sliceGap + (relIdx - 1) * carousel.itemStep)
                y: selected ? 0 : (panel.expandedH - panel.sliceH) / 2
                width:  selected ? panel.expandedW : panel.sliceW
                height: selected ? panel.expandedH : panel.sliceH
                z: selected ? 100 : 50 - Math.min(Math.abs(relIdx), 40)

                Behavior on x     { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on y     { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                Behavior on width { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

                readonly property real skAbs:    Math.abs(panel.skew)
                readonly property real topLeft:  panel.skew >= 0 ? skAbs : 0
                readonly property real topRight: panel.skew >= 0 ? width : width - skAbs
                readonly property real botRight: panel.skew >= 0 ? width - skAbs : width
                readonly property real botLeft:  panel.skew >= 0 ? 0 : skAbs

                Loader {
                    anchors.fill: parent
                    active: slice.nearby
                    sourceComponent: sliceVisualComponent
                }

                Component {
                    id: sliceVisualComponent

                    Item {
                        anchors.fill: parent

                        Item {
                            id: maskShape; anchors.fill: parent
                            visible: false; layer.enabled: true
                            Shape {
                                anchors.fill: parent; antialiasing: true
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    fillColor: "white"; strokeColor: "transparent"
                                    startX: slice.topLeft; startY: 0
                                    PathLine { x: slice.topRight; y: 0 }
                                    PathLine { x: slice.botRight; y: slice.height }
                                    PathLine { x: slice.botLeft;  y: slice.height }
                                    PathLine { x: slice.topLeft;  y: 0 }
                                }
                            }
                        }

                        Item {
                            anchors.fill: parent; layer.enabled: true; layer.smooth: true
                            layer.effect: MultiEffect {
                                maskEnabled: true; maskSource: maskShape
                                maskThresholdMin: 0.3; maskSpreadAtMin: 0.3
                            }
                            Rectangle {
                                anchors.fill: parent
                                color: Theme.tileBg
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: thumbImage.status !== Image.Ready
                                text: slice.selected ? String(slice.imgData ? slice.imgData.class || "" : "") : ""
                                color: Theme.dim
                                font.family: Theme.mono; font.pixelSize: 18
                            }
                            Image {
                                id: thumbImage
                                anchors.fill: parent
                                source: slice.thumbPath
                                retainWhileLoading: true
                                fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false; smooth: true
                                sourceSize.width:  slice.selected ? panel.expandedW : panel.sliceW
                                sourceSize.height: slice.selected ? panel.expandedH : panel.sliceH
                            }
                            Rectangle {
                                anchors.fill: parent
                                color: Qt.rgba(panel.dimColor.r, panel.dimColor.g, panel.dimColor.b, slice.selected ? 0 : 0.42)
                                Behavior on color { ColorAnimation { duration: 200 } }
                            }
                        }

                        Shape {
                            anchors.fill: parent; antialiasing: true
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                fillColor: "transparent"
                                strokeColor: slice.selected ? panel.selBorder : panel.unselBorder
                                strokeWidth: slice.selected ? 3 : 1
                                Behavior on strokeColor { ColorAnimation { duration: 150 } }
                                startX: slice.topLeft; startY: 0
                                PathLine { x: slice.topRight; y: 0 }
                                PathLine { x: slice.botRight; y: slice.height }
                                PathLine { x: slice.botLeft;  y: slice.height }
                                PathLine { x: slice.topLeft;  y: 0 }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: slice.selected ? panel.applySelected() : (panel.selectedIndex = slice.index)
                        }
                    }
                }
            }
        }
    }

    // ── Label + hint (contrast-stable over any wallpaper) ──
    Column {
        visible: panel.imageArray.length > 0
        z: 500
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: carousel.bottom; anchors.topMargin: 18
        width: Math.round(Math.min(panel.expandedW + 96, Math.max(320, parent.width - 48)))
        spacing: 5

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            text: panel.currentLabel()
            color: panel.footerText
            renderType: Text.NativeRendering
            font.family: Theme.mono; font.pixelSize: 30; font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            text: panel.currentMeta()
            color: panel.footerDim
            renderType: Text.NativeRendering
            font.family: Theme.mono; font.pixelSize: 13
            horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
        }
        Text {
            visible: panel.filterText.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            text: panel.filterText
            color: panel.footerText; opacity: 0.95
            renderType: Text.NativeRendering
            font.family: Theme.mono; font.pixelSize: 15
            horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width
            text: "← → navigate   Enter restore   Del close window   Esc cancel   type to filter"
            color: panel.footerDim
            renderType: Text.NativeRendering
            font.family: Theme.mono; font.pixelSize: 11
            horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
        }
    }
}
