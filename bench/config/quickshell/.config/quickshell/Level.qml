import QtQuick
import "config"

Column {
    id: level
    property string name
    property real value
    signal moved(real v)
    width: parent ? parent.width : 316
    spacing: 6
    Line { name: level.name; value: Math.round(level.value * 100) + "%" }
    Rectangle {
        width: parent.width; height: 14; color: Theme.line
        Rectangle { width: parent.width * Math.min(level.value, 1); height: 14; color: Theme.accent }
        MouseArea {
            anchors.fill: parent
            onPositionChanged: m => level.moved(Math.max(0, Math.min(1, m.x / width)))
            onPressed: m => level.moved(Math.max(0, Math.min(1, m.x / width)))
        }
    }
}
