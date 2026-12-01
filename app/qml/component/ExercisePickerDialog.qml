import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words

// The add panel in a dialog, for Log a workout's "+ Add exercise": the same tiles, search, muscles and equipment
// switch as the routine editor's panel. Each opening starts afresh; choosing a tile hands its id over and closes.
Popup {
    id: dialog

    signal chosen(int exerciseId)

    modal: true
    anchors.centerIn: Overlay.overlay
    width: Math.round(640 * Preferences.sizeScale)
    height: Math.round(600 * Preferences.sizeScale)
    padding: 0
    background: null

    onAboutToShow: panel.reset()
    onOpened: panel.focusSearch()

    ExercisePicker {
        id: panel
        anchors.fill: parent
        title: Words.pickerTitle
        active: dialog.opened
        onChosen: exerciseId => {
            // Closing empties the list, which destroys the tile, so the choice is handed over first.
            dialog.chosen(exerciseId)
            dialog.close()
        }
    }
}
