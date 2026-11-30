import QtQuick
import "../logic/words.mjs" as Words

// One exercise in the catalog's grid (facelift spec §3, Catalog): its first picture at 4:3, its name on up to two
// lines, and what it works and how it is measured. The Catalog sizes it so the tiles fill the row (its tileHeight
// matches this layout: inset + picture + 10 + two name lines + 4 + caption + 10, scaled); on its own it takes the
// minimum tile width. Hovering lifts it slightly, with a stronger border (facelift spec §2, motion).
Rectangle {
    id: tile
    objectName: "exerciseTile"

    // A Catalog tile: {id, name, measure, level, region, primary, equipment, picture}.
    property var exercise: ({})
    signal opened(int id)

    readonly property int inset: Preferences.sGapS
    readonly property int pad: Math.round(10 * Preferences.sizeScale)

    implicitWidth: Preferences.sTile
    implicitHeight: inset + Math.round((implicitWidth - 2 * inset) * 0.75) + Math.round(76 * Preferences.sizeScale)
    radius: Preferences.sRadius
    color: mouse.containsMouse ? Preferences.backgroundTertiary : Preferences.backgroundSecondary
    border.color: mouse.containsMouse ? Qt.lighter(Preferences.borderColor, 1.6) : Preferences.borderColor
    Behavior on border.color { ColorAnimation { duration: 150; easing.type: Easing.OutCubic } }
    transform: Translate {
        y: mouse.containsMouse ? -Math.round(2 * Preferences.sizeScale) : 0
        Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    }

    PictureFrame {
        id: frame
        objectName: "exerciseTilePicture"
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: tile.inset }
        height: Math.round(width * 0.75)
        radius: Preferences.sControlRadius
        name: tile.exercise.picture || ""
    }

    Text {
        id: title
        objectName: "exerciseTileName"
        anchors {
            left: parent.left
            right: parent.right
            top: frame.bottom
            leftMargin: tile.pad
            rightMargin: tile.pad
            topMargin: tile.pad
        }
        text: tile.exercise.name || ""
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        color: Preferences.textPrimary
        font.family: Preferences.appFont
        font.pixelSize: Preferences.sName
        font.weight: Font.DemiBold
    }

    Text {
        objectName: "exerciseTileCaption"
        anchors {
            left: parent.left
            right: parent.right
            top: title.bottom
            leftMargin: tile.pad
            rightMargin: tile.pad
            topMargin: Math.round(4 * Preferences.sizeScale)
        }
        text: Words.tileCaption(tile.exercise.primary, tile.exercise.measure)
        elide: Text.ElideRight
        color: Preferences.textMuted
        font.family: Preferences.appFont
        font.pixelSize: Preferences.sCaption
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tile.opened(tile.exercise.id)
    }
}
