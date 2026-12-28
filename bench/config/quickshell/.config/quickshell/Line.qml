import QtQuick
import "config"

Item {
    property string name
    property string value
    width: parent ? parent.width : 316
    implicitHeight: 20
    Label { anchors.left: parent.left; anchors.right: end.left; height: 20; text: parent.name }
    Label { id: end; anchors.right: parent.right; height: 20; text: parent.value; color: Theme.weak }
}
