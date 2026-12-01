import QtQuick
import QtQuick.Shapes

// What an empty place is waiting for, and the next step (facelift spec §2): a dashed card, never a blank page.
Item {
    id: empty
    property string text: ""
    property string actionText: ""
    property url icon: ""
    signal acted()

    implicitWidth: Math.round(480 * Preferences.sizeScale)
    implicitHeight: body.implicitHeight + Preferences.sGapL * 2

    Shape {
        anchors.fill: parent
        ShapePath {
            strokeColor: Preferences.borderColor
            strokeWidth: 1.5
            strokeStyle: ShapePath.DashLine
            dashPattern: [4, 3]
            fillColor: "transparent"
            startX: Preferences.sRadius; startY: 0
            PathLine { x: empty.width - Preferences.sRadius; y: 0 }
            PathArc { x: empty.width; y: Preferences.sRadius; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
            PathLine { x: empty.width; y: empty.height - Preferences.sRadius }
            PathArc { x: empty.width - Preferences.sRadius; y: empty.height; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
            PathLine { x: Preferences.sRadius; y: empty.height }
            PathArc { x: 0; y: empty.height - Preferences.sRadius; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
            PathLine { x: 0; y: Preferences.sRadius }
            PathArc { x: Preferences.sRadius; y: 0; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
        }
    }

    Row {
        id: body
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Preferences.sGapL }
        spacing: Preferences.sGapM

        TintedIcon {
            visible: empty.icon.toString().length > 0
            anchors.verticalCenter: parent.verticalCenter
            source: empty.icon
            size: Math.round(28 * Preferences.sizeScale)
            color: Preferences.textMuted
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: body.width - (action.visible ? action.width + body.spacing : 0)
                   - (empty.icon.toString().length > 0 ? Math.round(28 * Preferences.sizeScale) + body.spacing : 0)
            text: empty.text
            wrapMode: Text.Wrap
            color: Preferences.textSecondary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }
        ActionButton {
            id: action
            objectName: "emptyStateAction"
            anchors.verticalCenter: parent.verticalCenter
            visible: empty.actionText.length > 0
            text: empty.actionText
            onClicked: empty.acted()
        }
    }
}
