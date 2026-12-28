import QtQuick
import "config"

Rectangle {
    default property alias content: inside.data
    width: parent ? parent.width : 336
    implicitHeight: inside.implicitHeight + 20
    radius: 8
    color: Theme.card
    Column { id: inside; x: 10; y: 10; width: parent.width - 20; spacing: 6 }
}
