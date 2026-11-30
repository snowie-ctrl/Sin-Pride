import QtQuick
import QtQuick.Shapes

// A dashed card that makes something new: "+ New program", "+ Add routine" (facelift spec §3 Programs). The outline is
// dashed in the border colour, accent while hovered or focused; the plus and the words are in the accent.
Item {
    id: card

    property string text: ""
    property url icon: "qrc:/images/plus.svg"
    signal clicked()

    readonly property bool lit: mouse.containsMouse || card.activeFocus

    implicitWidth: Math.round(240 * Preferences.sizeScale)
    implicitHeight: Math.round(56 * Preferences.sizeScale)
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: card.text
    Keys.onReturnPressed: card.clicked()
    Keys.onEnterPressed: card.clicked()
    Keys.onSpacePressed: card.clicked()

    Shape {
        anchors.fill: parent
        ShapePath {
            strokeColor: card.lit ? Preferences.accentColor : Preferences.borderColor
            strokeWidth: 1.5
            strokeStyle: ShapePath.DashLine
            dashPattern: [4, 3]
            fillColor: card.lit ? Preferences.accentSubtle : "transparent"
            startX: Preferences.sRadius; startY: 0
            PathLine { x: card.width - Preferences.sRadius; y: 0 }
            PathArc { x: card.width; y: Preferences.sRadius; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
            PathLine { x: card.width; y: card.height - Preferences.sRadius }
            PathArc { x: card.width - Preferences.sRadius; y: card.height; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
            PathLine { x: Preferences.sRadius; y: card.height }
            PathArc { x: 0; y: card.height - Preferences.sRadius; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
            PathLine { x: 0; y: Preferences.sRadius }
            PathArc { x: Preferences.sRadius; y: 0; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
        }
    }

    Row {
        anchors.centerIn: parent
        spacing: Preferences.sGapS
        TintedIcon {
            anchors.verticalCenter: parent.verticalCenter
            source: card.icon
            size: Math.round(18 * Preferences.sizeScale)
            color: Preferences.accentColor
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: card.text
            color: Preferences.accentColor
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
            font.weight: Font.DemiBold
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: card.clicked()
    }
}
