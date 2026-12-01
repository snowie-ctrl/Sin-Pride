import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words

// The add panel (facelift spec §3, layout R1): it stays open beside the routine and lists, as picture tiles, what fits
// the person's equipment ("Mine", plan decision 20) or all of it ("Everything"), narrowed by name and by one muscle.
// Clicking a tile hands its id to the page, which asks the service to add it; a tile whose exercise the routine
// already holds shows a check and "In this routine". ExercisePickerDialog puts the same panel in a dialog for Log a
// workout.
Rectangle {
    id: root
    objectName: "exercisePicker"

    property string title: Words.addExercisesTitle
    // The exercise ids the routine already holds.
    property var chosenIds: []
    // Off while nobody can see the panel (a closed dialog), so the list isn't worked out for nothing.
    property bool active: true
    property bool everything: false
    property string muscle: ""
    // Catalog.pick reads the store and the person's own exercises; the revisions are named so the list is worked out
    // again when either changes, and the profile's equipment when it changes. A chosen muscle narrows what pick gives
    // (over the whole catalog, so the cap of 200 applies after it).
    readonly property var tiles: {
        if (!root.active || ExerciseStore.revision < 0 || Catalog.own === undefined)
            return []
        const picked = Catalog.pick(field.text, Profile.profile.equipment || [], root.everything,
                                    root.muscle.length > 0 ? 100000 : 200)
        if (root.muscle.length === 0)
            return picked
        return picked.filter(t => (t.primary || []).indexOf(root.muscle) >= 0).slice(0, 200)
    }
    readonly property int gap: Math.round(10 * Preferences.sizeScale)
    signal chosen(int exerciseId)

    function reset() {
        field.text = ""
        root.muscle = ""
        root.everything = false
        grid.contentY = 0
    }
    function focusSearch() { field.forceActiveFocus() }

    radius: Preferences.sRadius
    color: Preferences.backgroundSecondary
    border.color: Preferences.borderColor

    FontMetrics {
        id: nameMetrics
        font.family: Preferences.appFont
        font.pixelSize: Preferences.sLabel
        font.weight: Font.DemiBold
    }
    FontMetrics {
        id: lineMetrics
        font.family: Preferences.appFont
        font.pixelSize: Preferences.sCaption
    }

    Column {
        id: controls
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Preferences.sGapM }
        spacing: Preferences.sGapS

        Text {
            objectName: "pickerTitle"
            width: parent.width
            text: root.title
            elide: Text.ElideRight
            color: Preferences.textPrimary
            font.family: Preferences.headingFont
            font.pixelSize: Preferences.sHeading
        }
        InputField {
            id: field
            objectName: "pickerField"
            height: Preferences.sControl
            font.pixelSize: Preferences.sBody
            placeholderText: Words.pickerFilter
        }
        Flow {
            width: parent.width
            spacing: Math.round(6 * Preferences.sizeScale)
            Repeater {
                model: Catalog.options.muscle || []
                Chip {
                    required property var modelData
                    objectName: "pickerMuscle-" + modelData.value
                    text: Words.valueLabel("muscle", modelData.value)
                    chosen: root.muscle === modelData.value
                    onToggled: root.muscle = chosen ? "" : modelData.value
                }
            }
        }
        Row {
            spacing: Preferences.sGapS
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Words.equipmentTitle
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sLabel
            }
            Chip {
                objectName: "pickerMine"
                text: Words.equipmentMine
                chosen: !root.everything
                onToggled: root.everything = false
            }
            Chip {
                objectName: "pickerEverything"
                text: Words.equipmentEverything
                chosen: root.everything
                onToggled: root.everything = true
            }
        }
        Text {
            objectName: "pickerNothing"
            visible: root.active && root.tiles.length === 0
            width: parent.width
            // "Show everything?" is only an offer while everything is not already on.
            text: !root.everything ? Words.pickerNothing
                                   : (root.muscle.length > 0 ? Words.nothingMatches : Words.nothingFound)
            wrapMode: Text.WordWrap
            color: Preferences.textMuted
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
            // The offer is a click: it turns the equipment filter off.
            MouseArea {
                anchors.fill: parent
                enabled: !root.everything
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.everything = true
            }
        }
    }

    // Two columns of tiles. The grid is one gap wider than the panel's inside, so each cell is a tile plus its gap.
    GridView {
        id: grid
        anchors { left: parent.left; right: parent.right; top: controls.bottom; bottom: parent.bottom
                  leftMargin: Preferences.sGapM; rightMargin: Preferences.sGapM - root.gap
                  topMargin: Preferences.sGapM; bottomMargin: Preferences.sGapM }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.tiles
        cellWidth: Math.floor(width / 2)
        readonly property int tileWidth: cellWidth - root.gap
        readonly property int pictureHeight: Math.round((tileWidth - 2) * 2 / 3)
        cellHeight: pictureHeight + 1 + Preferences.sGapS * 2 + Math.ceil(nameMetrics.lineSpacing * 2)
                    + Math.round(4 * Preferences.sizeScale) + Math.ceil(lineMetrics.height) + root.gap
        ScrollBar.vertical: ScrollBar {}

        delegate: Rectangle {
            id: tile
            required property var modelData
            readonly property string exerciseName: modelData.name || ""
            readonly property bool added: root.chosenIds.indexOf(modelData.id) >= 0

            objectName: "pickerRow"
            width: grid.tileWidth
            height: grid.cellHeight - root.gap
            radius: Preferences.sRadius
            color: Preferences.backgroundTertiary
            border.color: hover.containsMouse ? Preferences.accentColor : Preferences.borderColor
            clip: true

            PictureFrame {
                id: tilePicture
                objectName: "pickerPicture"
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                height: grid.pictureHeight
                name: tile.modelData.picture || ""
            }
            // The + becomes ✓ once the routine holds the exercise.
            Rectangle {
                objectName: "pickerTileMark"
                property bool added: tile.added
                anchors { right: tilePicture.right; top: tilePicture.top; margins: Preferences.sGapS }
                width: Math.round(30 * Preferences.sizeScale)
                height: width
                radius: width / 2
                color: tile.added ? Preferences.accentSubtle : Preferences.backgroundPrimary
                border.color: tile.added ? Preferences.borderColor : Preferences.accentColor
                TintedIcon {
                    anchors.centerIn: parent
                    source: tile.added ? "qrc:/images/check.svg" : "qrc:/images/plus.svg"
                    size: Math.round(16 * Preferences.sizeScale)
                    color: tile.added ? Preferences.accentColor : Preferences.textPrimary
                }
            }
            Text {
                id: tileName
                objectName: "pickerTileName"
                anchors { left: parent.left; right: parent.right; top: tilePicture.bottom; margins: Preferences.sGapS }
                height: Math.ceil(nameMetrics.lineSpacing * 2)
                text: tile.exerciseName
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Preferences.textPrimary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sLabel
                font.weight: Font.DemiBold
            }
            Text {
                objectName: "pickerTileLine"
                anchors { left: parent.left; right: parent.right; top: tileName.bottom
                          leftMargin: Preferences.sGapS; rightMargin: Preferences.sGapS
                          topMargin: Math.round(4 * Preferences.sizeScale) }
                text: tile.added ? Words.inThisRoutine : Words.listLabel("equipment", tile.modelData.equipment)
                elide: Text.ElideRight
                color: tile.added ? Preferences.accentColor : Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sCaption
            }
            MouseArea {
                id: hover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.chosen(tile.modelData.id)
            }
        }
    }
}
