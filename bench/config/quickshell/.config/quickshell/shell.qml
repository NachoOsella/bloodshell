import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Notifications
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Wayland
import "config"

// The same desktop as bench/config/bloodshell, with the same things in the same places.
ShellRoot {
    id: root
    readonly property var menus: ["control", "notifications", "power", "calculator", "clipboard", "network", "sound", "bluetooth", "energy", "system", "media", "calendar"]
    property string menu: ""
    property string on: ""
    property var copied: []
    property var notes: []
    property var toasts: []
    property bool osd: false
    property bool region: false
    property bool marking: false
    property string sum: "0"
    // From its events: `activeToplevel` is only filled in by a compositor with hyprland-toplevel-mapping.
    property string title: ""

    function toggle(name, screen) {
        menu = menu === name ? "" : name;
        on = screen ?? Quickshell.screens[0].name;
        if (menu === "clipboard") history.running = true;
    }
    function press(k) {
        if (k === "C") sum = "0";
        else if (k === "=") {
            const m = sum.match(/^(-?[\d.]+)([-+*\/])([\d.]+)$/);
            if (m) { const a = Number(m[1]), b = Number(m[3]); sum = String(m[2] === "+" ? a + b : m[2] === "-" ? a - b : m[2] === "*" ? a * b : a / b); }
        } else if (k === "<") sum = sum.length > 1 ? sum.slice(0, -1) : "0";
        else sum = (sum === "0" ? "" : sum) + k;
    }

    Process { id: history; command: ["cliphist", "list"]; stdout: StdioCollector { onStreamFinished: root.copied = text.trim().split("\n") } }
    Connections { target: Hyprland; function onRawEvent(e) { if (e.name === "activewindow") root.title = e.data.slice(e.data.indexOf(",") + 1); } }
    Process { running: true; command: ["hyprctl", "activewindow", "-j"]; stdout: StdioCollector { onStreamFinished: root.title = JSON.parse(text).title ?? "" } }
    PwObjectTracker { objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource] }
    SystemClock { id: clock; precision: SystemClock.Minutes }
    NotificationServer {
        onNotification: n => {
            n.tracked = true;
            const v = { id: n.id, summary: n.summary, body: n.body };
            root.notes = [v, ...root.notes].slice(0, 300);
            root.toasts = [v, ...root.toasts].slice(0, 5);
        }
    }
    Timer { id: hide; interval: 1400; onTriggered: root.osd = false }
    IpcHandler {
        target: "shell"
        function togglePopup(name: string): void { root.toggle(name); }
        function closePopups(): void { root.menu = ""; root.region = false; root.marking = false; }
        function toggleScreenshotMenu(): void { root.region = !root.region; root.marking = false; }
        function showVolumeOsd(): void { root.osd = true; hide.restart(); }
    }

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: bar
            required property var modelData
            readonly property var p: Mpris.players.values.find(p => p.isPlaying) ?? null
            screen: modelData
            anchors { top: true; left: true; right: true }
            implicitHeight: 30
            color: Theme.bar
            Row {
                x: 10; height: 30; spacing: 10
                Row {
                    spacing: 4; anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: Hyprland.workspaces
                        Chip {
                            required property var modelData
                            readonly property bool now: modelData.id === Hyprland.focusedWorkspace?.id
                            width: 22; text: modelData.id; rest: now ? Theme.accent : Theme.card; ink: now ? Theme.bar : Theme.ink
                            onClicked: Hyprland.dispatch("workspace " + modelData.id)
                        }
                    }
                }
                Label { height: 30; width: Math.min(implicitWidth, 360); text: root.title; color: Theme.weak }
            }
            Label { anchors.centerIn: parent; text: Qt.formatTime(clock.date, "HH:mm"); font.weight: 600 }
            Row {
                anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                spacing: 4
                Label {
                    visible: bar.p !== null; height: 22; width: Math.min(implicitWidth, 220); font.pixelSize: 11; color: Theme.weak
                    text: bar.p ? bar.p.trackTitle + "  " + Math.floor(bar.p.position) + "s" : ""
                    Timer { interval: 1000; repeat: true; running: bar.p !== null; onTriggered: bar.p.positionChanged() }
                }
                Label { height: 22; width: 36; horizontalAlignment: Text.AlignRight; text: Math.round((Pipewire.defaultAudioSink?.audio?.volume ?? 0) * 100) + "%" }
                Label { height: 22; width: 36; horizontalAlignment: Text.AlignRight; text: Math.round(UPower.displayDevice.percentage * 100) + "%" }
                Repeater {
                    model: root.menus
                    Chip { required property string modelData; width: 24; size: 11; text: modelData.slice(0, 2); rest: root.menu === modelData ? Theme.line : "transparent"; onClicked: root.toggle(modelData, bar.modelData.name) }
                }
            }
        }
    }

    Variants {
        model: Quickshell.screens
        LazyLoader {
            id: lazy
            required property var modelData
            readonly property bool open: root.menu !== "" && root.on === modelData.name
            property bool leaving: false
            onOpenChanged: if (!open) leaving = true
            active: open || leaving
            PanelWindow {
                screen: lazy.modelData
                anchors { top: true; right: true }
                margins { top: 8; right: 8 }
                implicitWidth: 360
                implicitHeight: 700
                exclusionMode: ExclusionMode.Normal
                WlrLayershell.layer: WlrLayer.Overlay
                color: "transparent"
                mask: Region { item: panel }
                Rectangle {
                    id: panel
                    property string shown: root.menu !== "" ? root.menu : shown
                    width: 360; height: inside.implicitHeight + 24; radius: 12; color: Theme.panel; border { color: Theme.line; width: 1 }
                    Component.onCompleted: state = "in"
                    opacity: 0; y: -8
                    states: [
                        State { name: "in"; when: lazy.open; PropertyChanges { target: panel; opacity: 1; y: 0 } }
                    ]
                    transitions: Transition { SequentialAnimation { NumberAnimation { properties: "opacity,y"; duration: 150; easing.type: Easing.OutCubic } ScriptAction { script: if (!lazy.open) lazy.leaving = false } } }
                    Menu { id: inside; x: 12; y: 12; width: 336; name: panel.shown; shell: root }
                }
            }
        }
    }

    PanelWindow {
        visible: root.toasts.length > 0
        anchors { top: true; right: true }
        margins { top: 8; right: 8 }
        implicitWidth: 340
        implicitHeight: 480
        exclusionMode: ExclusionMode.Normal
        WlrLayershell.layer: WlrLayer.Overlay
        color: "transparent"
        mask: Region { item: stack }
        ListView {
            id: stack
            width: 340; height: contentHeight; spacing: 8; interactive: false
            model: ScriptModel { values: root.toasts; objectProp: "id" }
            add: Transition { NumberAnimation { properties: "opacity"; from: 0; to: 1; duration: 200 } NumberAnimation { properties: "x"; from: 24; to: 0; duration: 200 } }
            displaced: Transition { NumberAnimation { properties: "y"; duration: 200 } }
            remove: Transition { NumberAnimation { properties: "opacity"; to: 0; duration: 200 } }
            delegate: Rectangle {
                id: toast
                required property var modelData
                width: 340; height: words.implicitHeight + 24; radius: 10; color: Theme.panel; border { color: Theme.line; width: 1 }
                Timer { interval: 5000; running: true; onTriggered: root.toasts = root.toasts.filter(t => t.id !== toast.modelData.id) }
                Column {
                    id: words
                    x: 12; y: 12; width: 316; spacing: 4
                    Label { text: toast.modelData.summary; font.weight: 600 }
                    Label { width: parent.width; text: toast.modelData.body; color: Theme.weak; wrapMode: Text.WordWrap }
                }
            }
        }
    }

    LazyLoader {
        active: root.osd || osd.opacity > 0
        PanelWindow {
            anchors.bottom: true
            margins.bottom: 90
            implicitWidth: 260
            implicitHeight: 44
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            color: "transparent"
            mask: Region {}
            Rectangle {
                id: pill
                anchors.fill: parent
                radius: 22; color: Theme.panel; border { color: Theme.line; width: 1 }
                opacity: osd.opacity
                RowLayout {
                    anchors { fill: parent; leftMargin: 16; rightMargin: 16 }
                    spacing: 12
                    Label { text: "Volume" }
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 6; radius: 3; color: Theme.line
                        Rectangle { height: 6; radius: 3; color: Theme.accent; width: parent.width * Math.min(Pipewire.defaultAudioSink?.audio?.volume ?? 0, 1) }
                    }
                    Label { Layout.preferredWidth: 36; horizontalAlignment: Text.AlignRight; text: Math.round((Pipewire.defaultAudioSink?.audio?.volume ?? 0) * 100) + "%" }
                }
            }
        }
    }
    QtObject {
        id: osd
        property real opacity: root.osd ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }

    LazyLoader {
        active: root.region
        PanelWindow {
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            color: "transparent"
            Item {
                id: page
                property point from: Qt.point(0, 0)
                property point to: Qt.point(0, 0)
                readonly property rect box: Qt.rect(Math.min(from.x, to.x), Math.min(from.y, to.y), Math.abs(to.x - from.x), Math.abs(to.y - from.y))
                anchors.fill: parent
                focus: true
                Keys.onPressed: e => { if (e.key === Qt.Key_R) root.marking = true; else if (e.key === Qt.Key_Escape) root.region = false; }
                Rectangle { color: Theme.dim; width: parent.width; height: page.box.y }
                Rectangle { color: Theme.dim; width: parent.width; y: page.box.bottom; height: parent.height - y }
                Rectangle { color: Theme.dim; y: page.box.y; width: page.box.x; height: page.box.height }
                Rectangle { color: Theme.dim; y: page.box.y; x: page.box.right; width: parent.width - x; height: page.box.height }
                Rectangle { color: "transparent"; border { color: Theme.accent; width: 2 } x: page.box.x; y: page.box.y; width: page.box.width; height: page.box.height }
                MouseArea {
                    anchors.fill: parent
                    onPressed: m => { if (root.marking) { page.from = Qt.point(m.x, m.y); page.to = page.from; } }
                    onPositionChanged: m => { if (root.marking) page.to = Qt.point(m.x, m.y); }
                }
            }
        }
    }
}
