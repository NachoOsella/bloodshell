import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import "config"

// What goes inside of the menu that is open.
Loader {
    id: menu
    required property string name
    required property var shell
    readonly property var views: ({
        control: control, notifications: notifications, power: power, calculator: calculator, clipboard: clipboard, network: network, sound: sound,
        bluetooth: bluetooth, energy: energy, system: system, media: media, calendar: calendar
    })
    sourceComponent: views[name] ?? null

    component Sound: Card {
        Level { name: "Speakers"; value: Pipewire.defaultAudioSink?.audio?.volume ?? 0; onMoved: v => Pipewire.defaultAudioSink.audio.volume = v }
        Level { name: "Microphone"; value: Pipewire.defaultAudioSource?.audio?.volume ?? 0; onMoved: v => Pipewire.defaultAudioSource.audio.volume = v }
        Repeater {
            model: Pipewire.nodes.values.filter(n => n.audio && n.isSink && !n.isStream)
            Line { required property var modelData; name: modelData.description; value: modelData === Pipewire.defaultAudioSink ? "in use" : "" }
        }
    }
    Component { id: sound; Sound {} }
    Component {
        id: control
        Column {
            spacing: 8
            Grid {
                columns: 2; spacing: 8
                Repeater {
                    model: ["Wi-Fi", "Bluetooth", "Silence", "Night", "Saving", "Record"]
                    Rectangle {
                        required property string modelData
                        required property int index
                        width: 164; height: 52; radius: 8; color: index < 2 ? Theme.accent : Theme.card
                        Label { x: 10; y: 10; text: parent.modelData; font.weight: 600; color: parent.index < 2 ? Theme.bar : Theme.ink }
                    }
                }
            }
            Sound {}
            Card {
                Level { name: "Brightness"; value: light.value; onMoved: v => { light.value = v; Quickshell.execDetached(["brightnessctl", "set", Math.round(v * 100) + "%"]); } }
            }
            Process {
                id: light
                property real value: 0
                running: true
                command: ["brightnessctl", "-m"]
                stdout: StdioCollector { onStreamFinished: light.value = parseInt(text.split(",")[3]) / 100 || 0 }
            }
        }
    }
    Component {
        id: notifications
        Column {
            spacing: 8
            Repeater {
                model: menu.shell.notes.slice(0, 8)
                Card {
                    required property var modelData
                    Label { text: modelData.summary; font.weight: 600 }
                    Label { width: parent.width; text: modelData.body; color: Theme.weak; wrapMode: Text.WordWrap }
                }
            }
            Card { visible: menu.shell.notes.length === 0; Label { text: "Nothing new" } }
        }
    }
    Component {
        id: power
        Card {
            Repeater {
                model: ["Lock", "Sleep", "Log out", "Restart", "Turn off"]
                Chip { required property string modelData; text: modelData; width: parent.width; implicitHeight: 32; hover: Theme.line }
            }
        }
    }
    Component {
        id: network
        Card {
            Line { name: "Network"; value: air.list.find(n => n.connected)?.name ?? "" }
            Repeater { model: air.list; Line { required property var modelData; name: modelData.name; value: modelData.strength } }
            // Quickshell does not speak with iwd: it is asked with a program, as configs do.
            Process {
                id: air
                property var list: []
                running: true
                command: ["sh", "-c", "gdbus call --system -d net.connman.iwd -o / -m org.freedesktop.DBus.ObjectManager.GetManagedObjects; gdbus call --system -d net.connman.iwd -o /net/connman/iwd/0/3 -m net.connman.iwd.Station.GetOrderedNetworks"]
                stdout: StdioCollector {
                    onStreamFinished: {
                        const [all, order] = text.trim().split("\n");
                        air.list = (order.match(/'[^']+', (int16 )?-?\d+/g) ?? []).slice(0, 10).map(m => {
                            const path = m.split("'")[1], dbm = Number(m.split(" ").pop()) / 100;
                            const own = all.slice(all.indexOf(`'${path}': {'net.connman.iwd.Network'`));
                            return { name: own.match(/'Name': <'([^']+)'/)?.[1] ?? "", connected: /^.*?'Connected': <true>/.test(own.split("}}")[0]), strength: Math.round(Math.max(0, Math.min(1, (dbm + 100) / 50)) * 100) + "%" };
                        });
                    }
                }
            }
        }
    }
    Component {
        id: bluetooth
        Card {
            Line { name: "Bluetooth"; value: Bluetooth.defaultAdapter?.enabled ? "on" : "off" }
            Repeater { model: Bluetooth.devices; Line { required property var modelData; name: modelData.name; value: modelData.connected ? "connected" : "" } }
        }
    }
    Component {
        id: energy
        Card {
            readonly property var b: UPower.displayDevice
            Line { name: "Battery"; value: Math.round(b.percentage * 100) + "%" }
            Line { name: "State"; value: UPowerDeviceState.toString(b.state) }
            Line { name: "Rate"; value: b.changeRate.toFixed(1) + " W" }
            Line { name: "Health"; value: Math.round(b.healthPercentage) + "%" }
            Line { name: "Profile"; value: PowerProfile.toString(PowerProfiles.profile) }
        }
    }
    Component {
        id: system
        Card {
            id: gauges
            property real cpu: 0
            property real memory: 0
            property real disk: 0
            property var last: [0, 0]
            property var history: []
            Line { name: "Processor"; value: Math.floor(gauges.cpu * 100) + "%" }
            Canvas {
                width: parent.width; height: 60
                property var points: gauges.history
                onPointsChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d");
                    c.reset(); c.strokeStyle = Theme.accent; c.beginPath();
                    points.forEach((v, i) => c.lineTo(i * width / 59, height - v * height));
                    c.stroke();
                }
            }
            Line { name: "Memory"; value: Math.round(gauges.memory * 100) + "%" }
            Line { name: "Disk"; value: Math.round(gauges.disk * 100) + "%" }
            FileView { id: stat; path: "/proc/stat"; blockLoading: true }
            FileView { id: mem; path: "/proc/meminfo"; blockLoading: true }
            Process {
                running: true
                command: ["df", "--output=used,size", "-B1", "/"]
                stdout: StdioCollector { onStreamFinished: { const v = text.trim().split("\n")[1].trim().split(/\s+/); gauges.disk = v[0] / v[1]; } }
            }
            Timer {
                interval: 2000; running: true; repeat: true; triggeredOnStart: true
                onTriggered: {
                    stat.reload(); mem.reload();
                    const v = stat.text().split("\n")[0].trim().split(/\s+/).slice(1).map(Number);
                    const all = v.reduce((a, b) => a + b, 0), idle = v[3] + v[4];
                    gauges.cpu = 1 - (idle - gauges.last[1]) / Math.max(all - gauges.last[0], 1);
                    gauges.last = [all, idle];
                    gauges.history = [...gauges.history, gauges.cpu].slice(-60);
                    const m = k => Number(mem.text().match(new RegExp(k + ":\\s+(\\d+)"))[1]);
                    gauges.memory = 1 - m("MemAvailable") / m("MemTotal");
                }
            }
        }
    }
    Component {
        id: media
        Card {
            id: player
            readonly property var p: Mpris.players.values[0] ?? null
            Label { visible: !player.p; text: "Nothing playing" }
            Label { width: parent.width; text: player.p?.trackTitle ?? ""; font.weight: 600; font.pixelSize: 14 }
            Label { width: parent.width; text: player.p?.trackArtist ?? ""; color: Theme.weak }
            Rectangle {
                width: parent.width; height: 4; color: Theme.line
                Rectangle { height: 4; color: Theme.accent; width: player.p?.length > 0 ? parent.width * Math.min(player.p.position / player.p.length, 1) : 0 }
                Timer { interval: 1000; repeat: true; running: player.p?.isPlaying ?? false; onTriggered: player.p.positionChanged() }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                Chip { width: 40; implicitHeight: 28; text: "<"; onClicked: player.p.previous() }
                Chip { width: 70; implicitHeight: 28; rest: Theme.line; text: player.p?.isPlaying ? "Pause" : "Play"; onClicked: player.p.togglePlaying() }
                Chip { width: 40; implicitHeight: 28; text: ">"; onClicked: player.p.next() }
            }
        }
    }
    Component {
        id: calendar
        Card {
            SystemClock { id: day; precision: SystemClock.Hours }
            Label { text: Qt.formatDate(day.date, "dddd d"); font.weight: 600; font.pixelSize: 16 }
            Grid {
                columns: 7
                readonly property int first: (new Date(day.date.getFullYear(), day.date.getMonth(), 1).getDay() + 6) % 7
                readonly property int days: new Date(day.date.getFullYear(), day.date.getMonth() + 1, 0).getDate()
                Repeater {
                    model: 7 + parent.first + parent.days
                    Rectangle {
                        required property int index
                        readonly property int day_: index - 6 - parent.first
                        readonly property bool now: day_ === day.date.getDate()
                        width: 44; height: 44; radius: 22; color: now ? Theme.accent : "transparent"
                        Label { anchors.centerIn: parent; text: parent.index < 7 ? ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"][parent.index] : parent.day_ > 0 ? parent.day_ : ""
                            color: parent.now ? Theme.bar : parent.index < 7 ? Theme.weak : Theme.ink }
                    }
                }
            }
        }
    }
    Component {
        id: calculator
        Column {
            Item { width: 336; height: 116; Label { anchors.fill: parent; horizontalAlignment: Text.AlignRight; font.pixelSize: 28; text: menu.shell.sum } }
            Grid {
                columns: 4
                Repeater {
                    model: ["C", "(", ")", "<", "7", "8", "9", "/", "4", "5", "6", "*", "1", "2", "3", "-", "0", ".", "=", "+"]
                    Item {
                        required property string modelData
                        width: 84; height: 44
                        Chip { x: 2; y: 2; width: 80; implicitHeight: 40; rest: Theme.card; hover: Theme.line; text: parent.modelData; onClicked: menu.shell.press(parent.modelData) }
                    }
                }
            }
        }
    }
    Component {
        id: clipboard
        ListView {
            implicitHeight: Math.min(count * 32, 480)
            clip: true
            model: menu.shell.copied
            delegate: Rectangle {
                required property string modelData
                width: ListView.view.width; height: 32; radius: 6; color: over.containsMouse ? Theme.card : "transparent"
                Label { x: 8; width: parent.width - 16; height: 32; text: parent.modelData.replace(/^\d+\t/, "") }
                MouseArea { id: over; anchors.fill: parent; hoverEnabled: true }
            }
        }
    }
}
