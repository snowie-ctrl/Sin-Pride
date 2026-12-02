import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/logbook.mjs" as Log

// What saving a workout shows (spec §6; plan decision 24; facelift spec §3): the gold crown, "New crown" when it
// earned any, else "Logged", with the summary; each crown and each step-up or stall it raised on its own line with the
// exercise's picture; next up with its first five pictures, and Done, which hands back to the page. It scales in from
// 96% with its crown fading in first (facelift spec §2: 200ms or less).
Popup {
    id: card

    signal finished()
    readonly property var result: Workouts.result
    readonly property var crowns: card.result.crowns || []
    readonly property var raised: card.result.suggestions || []
    readonly property var workout: card.result.workout || ({ exercises: [] })
    readonly property int setCount: (card.workout.exercises || []).reduce((n, e) => n + e.sets.length, 0)
    // Next up's first five pictures. The save's answer names the routine only, so they come from Today once it has
    // caught up with this save (saving refreshes it); until then, or for another routine, the strip stays empty.
    readonly property var nextPictures: {
        const next = card.result.nextUp
        const today = Programs.today && Programs.today.nextUp
        if (!next || !today || today.routineId !== next.routineId)
            return []
        return (today.items || []).slice(0, 5).map(item => card.pictureOf(item.exerciseId))
    }

    function exerciseOf(exerciseId) {
        return ExerciseStore.revision >= 0 && Catalog.own !== undefined ? Catalog.exercise(exerciseId) : ({})
    }
    function nameOf(exerciseId) { return card.exerciseOf(exerciseId).name || Words.unknownExercise }
    function pictureOf(exerciseId) {
        const pictures = card.exerciseOf(exerciseId).pictures || []
        return pictures.length ? pictures[0] : ""
    }
    function exerciseOfItem(itemId) {
        const found = (card.workout.exercises || []).find(e => e.itemId === itemId)
        return found ? found.exerciseId : 0
    }
    // The routine item a step-up belongs to, from the draft this workout was filled from, so a ramp's step-up can
    // name its new weights; null for a past workout's edit or an item the draft did not hold.
    function itemOf(itemId) {
        return (Workouts.draft.items || []).find(i => i.id === itemId) || null
    }

    modal: true
    closePolicy: Popup.NoAutoClose
    anchors.centerIn: Overlay.overlay
    width: Math.round(620 * Preferences.sizeScale)
    padding: Math.round(32 * Preferences.sizeScale)
    background: Rectangle {
        radius: Math.round(20 * Preferences.sizeScale)
        color: Preferences.backgroundSecondary
        border.color: Preferences.borderColor
    }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 180; easing.type: Easing.OutCubic }
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 120; easing.type: Easing.OutCubic }
            NumberAnimation { target: crownIcon; property: "opacity"; from: 0; to: 1; duration: 100; easing.type: Easing.OutCubic }
            SequentialAnimation {
                PropertyAction { target: body; property: "opacity"; value: 0 }
                PauseAnimation { duration: 60 }
                NumberAnimation { target: body; property: "opacity"; to: 1; duration: 140; easing.type: Easing.OutCubic }
            }
        }
    }

    // The name sits on the content, not on the Popup, so the page tests (which walk the item tree) can find it.
    Column {
        objectName: "resultCard"
        width: parent.width
        spacing: Preferences.sGapM

        TintedIcon {
            id: crownIcon
            objectName: "resultCrownIcon"
            anchors.horizontalCenter: parent.horizontalCenter
            source: "qrc:/images/crown.svg"
            size: Math.round(64 * Preferences.sizeScale)
            color: Preferences.goldColor
        }

        Column {
            id: body
            width: parent.width
            spacing: Preferences.sGapM

            Column {
                id: header
                width: parent.width
                spacing: Math.round(4 * Preferences.sizeScale)
                Text {
                    objectName: "resultTitle"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: card.crowns.length ? Words.resultCrowned : Words.resultLogged
                    color: Preferences.textPrimary
                    font.family: Preferences.headingFont
                    font.pixelSize: Math.round(40 * Preferences.sizeScale)
                }
                Text {
                    objectName: "resultSummary"
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: Words.loggedSummary(card.workout.title, card.setCount, (card.workout.exercises || []).length)
                    color: Preferences.textSecondary
                    font.family: Preferences.appFont
                    font.pixelSize: Math.round(15 * Preferences.sizeScale)
                }
            }

            // The crown and step-up lines scroll when there are too many for the window, so the Next up row and Done
            // below them always stay in reach (the popup never closes on its own).
            Flickable {
                id: scroller
                visible: card.crowns.length + card.raised.length > 0
                width: parent.width
                clip: true
                contentWidth: width
                contentHeight: lineColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                // What is left of the overlay once the fixed parts and the popup's margin are taken out.
                readonly property real room: (Overlay.overlay ? Overlay.overlay.height : 0) - 2 * Preferences.sGapL
                                             - 2 * card.padding - crownIcon.height - header.implicitHeight - 1
                                             - footer.height - 4 * Preferences.sGapM
                height: Math.max(0, Math.min(lineColumn.implicitHeight, room))
                ScrollBar.vertical: ScrollBar {}
                Column {
                    id: lineColumn
                    width: scroller.width
                    spacing: Preferences.sGapM
                    Repeater {
                        model: card.crowns
                        ResultLine {
                            required property var modelData
                            objectName: "resultCrown"
                            gold: true
                            text: Words.crownLine(card.nameOf(modelData.exerciseId), Log.recordText(modelData))
                            picture: card.pictureOf(modelData.exerciseId)
                        }
                    }
                    Repeater {
                        model: card.raised
                        ResultLine {
                            required property var modelData
                            objectName: "resultSuggestion"
                            // A step-up is a suggestion, so gold; a stall is a quiet note.
                            gold: modelData.kind === "increase"
                            text: modelData.kind === "increase"
                                  ? Words.stepUpLine(card.nameOf(card.exerciseOfItem(modelData.itemId)), Log.proposal(modelData, card.itemOf(modelData.itemId)))
                                  : Words.stallLine(card.nameOf(card.exerciseOfItem(modelData.itemId)))
                            picture: card.pictureOf(card.exerciseOfItem(modelData.itemId))
                        }
                    }

                }
            }

            Rectangle { width: parent.width; height: 1; color: Preferences.borderColor }

            Item {
                id: footer
                width: parent.width
                height: Math.max(nextColumn.implicitHeight, done.height)
                Column {
                    id: nextColumn
                    anchors { left: parent.left; right: done.left; rightMargin: Preferences.sGapM; verticalCenter: parent.verticalCenter }
                    spacing: Math.round(4 * Preferences.sizeScale)
                    visible: !!card.result.nextUp
                    Eyebrow { text: Words.nextUp }
                    Text {
                        objectName: "resultNextUp"
                        width: parent.width
                        elide: Text.ElideRight
                        text: card.result.nextUp ? card.result.nextUp.title : ""
                        color: Preferences.textPrimary
                        font.family: Preferences.headingFont
                        font.pixelSize: Preferences.sCardTitle
                    }
                    Row {
                        spacing: Math.round(4 * Preferences.sizeScale)
                        Repeater {
                            model: card.nextPictures
                            PictureFrame {
                                required property var modelData
                                objectName: "resultNextUpPicture"
                                width: Math.round(54 * Preferences.sizeScale)
                                height: Math.round(36 * Preferences.sizeScale)
                                radius: Math.round(6 * Preferences.sizeScale)
                                name: modelData
                            }
                        }
                    }
                }
                ActionButton {
                    id: done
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

    // One crown, step-up or stall: the exercise's picture beside its words, edged in gold for a crown or a step-up.
    component ResultLine: Rectangle {
        id: line
        property string text: ""
        property string picture: ""
        property bool gold: true
        readonly property color ink: line.gold ? Preferences.goldColor : Preferences.textSecondary
        readonly property int pad: Math.round(12 * Preferences.sizeScale)

        width: parent ? parent.width : 0
        height: Math.max(linePicture.height, lineText.implicitHeight) + 2 * Math.round(10 * Preferences.sizeScale)
        radius: Preferences.sRadius
        color: line.gold ? Qt.rgba(Preferences.goldColor.r, Preferences.goldColor.g, Preferences.goldColor.b, 0.08) : "transparent"
        border.width: 1
        border.color: line.gold ? Qt.rgba(Preferences.goldColor.r, Preferences.goldColor.g, Preferences.goldColor.b, 0.35)
                                : Preferences.borderColor

        PictureFrame {
            id: linePicture
            objectName: "resultLinePicture"
            x: line.pad
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(64 * Preferences.sizeScale)
            height: Math.round(64 * Preferences.sizeScale * 2 / 3)
            radius: Math.round(8 * Preferences.sizeScale)
            name: line.picture
        }
        Text {
            id: lineText
            anchors { left: linePicture.right; leftMargin: line.pad; right: parent.right; rightMargin: line.pad; verticalCenter: parent.verticalCenter }
            text: line.text
            wrapMode: Text.WordWrap
            color: line.ink
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
            font.weight: Font.DemiBold
        }
    }
}
