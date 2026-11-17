import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/logbook.mjs" as Log

// What saving a workout shows (spec §6; plan decision 24): "New crown" when it earned any, else "Logged"; the crowns,
// the step-ups and stalls it raised, and next up after it. Done hands back to the page, which leaves.
Popup {
    id: card

    signal finished()
    readonly property var result: Workouts.result
    readonly property var crowns: card.result.crowns || []
    readonly property var raised: card.result.suggestions || []
    readonly property var workout: card.result.workout || ({ exercises: [] })
    readonly property int setCount: (card.workout.exercises || []).reduce((n, e) => n + e.sets.length, 0)

    function nameOf(exerciseId) {
        return (ExerciseStore.revision >= 0 && Catalog.own !== undefined ? Catalog.exercise(exerciseId).name : "")
               || Words.unknownExercise
    }
    function exerciseOfItem(itemId) {
        const found = (card.workout.exercises || []).find(e => e.itemId === itemId)
        return found ? found.exerciseId : 0
    }

    modal: true
    closePolicy: Popup.NoAutoClose
    anchors.centerIn: Overlay.overlay
    width: 560
    padding: 40
    background: Rectangle {
        radius: Preferences.cornerRadius
        color: Preferences.backgroundSecondary
        border.color: Preferences.borderColor
    }

    // The name sits on the content, not on the Popup, so the page tests (which walk the item tree) can find it.
    Column {
        objectName: "resultCard"
        width: parent.width
        spacing: Preferences.spacingMedium

        TintedIcon { objectName: "resultCrownIcon"; visible: card.crowns.length > 0; anchors.horizontalCenter: parent.horizontalCenter; source: "qrc:/images/crown.svg"; size: 56; color: Preferences.goldColor }
        Text {
            objectName: "resultTitle"
            anchors.horizontalCenter: parent.horizontalCenter
            text: card.crowns.length ? Words.resultCrowned : Words.resultLogged
            color: Preferences.textPrimary
            font.family: Preferences.headingFont
            font.pixelSize: 34
        }
        Repeater {
            model: card.crowns
            GoldChip {
                required property var modelData
                objectName: "resultCrown"
                anchors.horizontalCenter: parent.horizontalCenter
                implicitHeight: 36
                text: Words.crownLine(card.nameOf(modelData.exerciseId), Log.recordText(modelData))
            }
        }
        Repeater {
            model: card.raised
            Text {
                required property var modelData
                objectName: "resultSuggestion"
                anchors.horizontalCenter: parent.horizontalCenter
                text: modelData.kind === "increase"
                      ? Words.stepUpLine(card.nameOf(card.exerciseOfItem(modelData.itemId)), Log.proposal(modelData))
                      : Words.stallLine(card.nameOf(card.exerciseOfItem(modelData.itemId)))
                color: modelData.kind === "increase" ? Preferences.goldColor : Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.fontSizeBody
            }
        }
        Text {
            objectName: "resultSummary"
            anchors.horizontalCenter: parent.horizontalCenter
            text: Words.loggedSummary(card.workout.title, card.setCount, (card.workout.exercises || []).length)
            color: Preferences.textSecondary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.fontSizeBody
        }
        Rectangle { width: parent.width; height: 1; color: Preferences.borderColor }
        Item {
            width: parent.width
            height: 44
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                visible: !!card.result.nextUp
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Words.nextUp.toUpperCase()
                    color: Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.fontSizeCaption
                    font.letterSpacing: 12 * 0.12
                }
                Text {
                    objectName: "resultNextUp"
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.result.nextUp ? card.result.nextUp.title : ""
                    color: Preferences.textPrimary
                    font.family: Preferences.headingFont
                    font.pixelSize: Preferences.fontSizeHeading
                }
            }
            ActionButton {
                objectName: "resultDone"
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                primary: true
                text: Words.doneWord
                onClicked: {
                    card.close()
                    card.finished()
                }
            }
        }
    }
}
