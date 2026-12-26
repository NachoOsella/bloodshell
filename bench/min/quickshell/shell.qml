import QtQuick
import Quickshell
import Quickshell.Wayland

// Barra mínima de 25 elementos. BENCH_HZ dice cuántas veces por segundo cambia el contador.
ShellRoot {
    id: root
    property int n: 0
    readonly property int hz: parseInt(Quickshell.env("BENCH_HZ") || "0")

    Timer {
        interval: root.hz > 0 ? Math.round(1000 / root.hz) : 1000
        running: root.hz > 0
        repeat: true
        onTriggered: root.n++
    }

    component Label: Text {
        color: "#d4be98"
        font.family: "JetBrainsMono Nerd Font"
        font.pixelSize: 14
        renderType: Text.NativeRendering
        verticalAlignment: Text.AlignVCenter
    }
    component Chip: Rectangle {
        property alias text: label.text
        property alias tint: label.color
        property int fixed: 0
        anchors.verticalCenter: parent.verticalCenter
        height: 22
        width: fixed > 0 ? fixed : label.implicitWidth + 16
        radius: 3
        color: "#282828"
        Label { id: label; anchors.centerIn: parent }
    }

    Variants {
        model: Quickshell.screens
        delegate: PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; left: true; right: true }
            implicitHeight: 30
            exclusiveZone: 30
            color: "transparent"
            WlrLayershell.namespace: "bench:bar"
            Rectangle {
                anchors.fill: parent
                color: "#1d2021"
                Row {
                    x: 4; height: parent.height; spacing: 2
                    Repeater {
                        model: 9
                        delegate: Chip {
                            required property int index
                            fixed: 24
                            text: String(index + 1)
                            color: index === root.n % 9 ? "#333e34" : "#1d2021"
                            tint: index === root.n % 9 ? "#a9b665" : "#928374"
                        }
                    }
                }
                Label { anchors.centerIn: parent; height: 30; text: "Artist - Song" }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: 4
                    height: parent.height; spacing: 2
                    Repeater {
                        model: 14
                        delegate: Chip {
                            required property int index
                            text: "M" + String(index + 10)
                        }
                    }
                    Chip { fixed: 80; text: String(root.n % 100000).padStart(5, "0") }
                }
            }
        }
    }
}
