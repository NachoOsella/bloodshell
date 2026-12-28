import QtQuick
import "config"

Rectangle {
    id: chip
    property string text
    property color rest: "transparent"
    property color hover: Theme.card
    property color ink: Theme.ink
    property int size: 12
    signal clicked
    implicitHeight: 22
    radius: 6
    color: area.containsMouse ? hover : rest
    Label { anchors.centerIn: parent; text: chip.text; color: chip.ink; font.pixelSize: chip.size }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; onClicked: chip.clicked() }
}
