import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/forms.mjs" as Forms
import "../logic/logbook.mjs" as Log
import "../logic/units.mjs" as Units

// Log a workout (spec §6, layout L2 "Cards"): the date and the routine on top, a card per exercise with its sets as
// chips (a click edits one in place, "+" adds one), and Save in a footer that stays put. A new workout starts from
// Workouts.startNew (next up from Today, any routine from the menu, or a free one); a past one from Workouts.open,
// the same page with Delete. Saving shows the result card. What was typed stays on the page when a save is refused or
// Pride can't be reached, and the next Save sends the same clientId, so the workout is stored once (decision 26).
Rectangle {
    id: root
    objectName: "logPage"

    color: Preferences.backgroundPrimary

    readonly property bool past: Workouts.editingId > 0
    readonly property string units: Profile.profile.units || "lb"
    property var cards: []
    property bool filled: false
    property string performedOn: Programs.todayDate
    property string note: ""
    property string clientId: ""
    // The set open in its editor (card and set index), -1 for none, and the editor itself, so Save can commit it.
    property int editCard: -1
    property int editSet: -1
    property var openEditor: null
    property string problem: ""
    property int problemCard: -1
    property int problemSet: -1
    property bool saving: false
    // A past workout that could not be opened (gone elsewhere, or out of reach) is said so, from the service's own error
    // rather than its failed signal, which can arrive before this page exists. Without the workout's data there is no
    // save, so a half-empty edit can never overwrite it.
    readonly property string openProblem: root.past && Workouts.editingError.length ? Words.saveProblem(Workouts.editingError, "") : ""

    function exerciseOf(id) {
        return ExerciseStore.revision >= 0 && Catalog.own !== undefined ? Catalog.exercise(id) : ({})
    }
    function closeEditor() {
        root.editCard = -1
        root.editSet = -1
    }
    function commitEditor() {
        if (root.openEditor)
            root.openEditor.commit()
    }
    function leave() { Nav.navigateTo(root.past ? "progress-page" : "today-page") }

    // The cards, once: from the workout being edited, from the routine's draft once it has come, or none (free).
    function fill() {
        if (root.past) {
            if (Workouts.editing.id !== Workouts.editingId)
                return
            root.cards = Log.fromWorkout(Workouts.editing)
            root.performedOn = Workouts.editing.performedOn
            root.note = Workouts.editing.note || ""
        } else if (Workouts.routineId > 0) {
            if (Workouts.draft.routineId !== Workouts.routineId)
                return
            root.cards = Log.fromDraft(Workouts.draft, root.units)
        } else {
            root.cards = []
        }
        root.filled = true
        root.closeEditor()
        root.problem = ""
        root.problemCard = -1
        root.problemSet = -1
    }

    function routineText() {
        if (root.past)
            return Words.workoutTitle(Workouts.editing.title)
        if (Workouts.routineId <= 0)
            return Words.freeWorkout
        const listed = Workouts.routines.find(r => r.id === Workouts.routineId)
        const title = Workouts.draft.title || (listed ? listed.title : "")
        const nextUp = Programs.today && Programs.today.nextUp
        return nextUp && nextUp.routineId === Workouts.routineId ? Words.nextUpRoutine(title) : title
    }

    function save() {
        root.commitEditor()
        const found = Forms.workoutProblem(root.performedOn, Programs.todayDate, root.note, root.cards)
        root.problem = found.words
        root.problemCard = found.card
        root.problemSet = found.set
        if (found.words.length) {
            if (found.set >= 0) {
                root.editCard = found.card
                root.editSet = found.set
            }
            return
        }
        root.saving = true
        Workouts.save(Log.toBody(root.clientId, root.performedOn,
                                 root.past ? Workouts.editing.routineId : Workouts.routineId, root.note, root.cards))
    }

    Component.onCompleted: {
        root.clientId = Workouts.newClientId()
        Workouts.loadRoutines()
        root.fill()
    }

    Connections {
        target: Workouts
        function onDraftChanged() {
            if (!root.past) {
                root.filled = false
                root.fill()
            }
        }
        function onEditingChanged() {
            if (root.past && !root.filled)
                root.fill()
        }
        function onSaved() {
            root.saving = false
            root.problem = ""
            resultCard.open()
        }
        function onRemoved() { Nav.navigateTo("progress-page") }
        function onFailed(what, code, field) {
            if (what !== "save" && what !== "remove")
                return
            root.saving = false
            root.problem = Words.saveProblem(code, field)
        }
    }

    ExercisePickerDialog {
        id: picker
        onChosen: exerciseId => root.cards = Log.withCard(root.cards, Log.newCard(exerciseId, root.exerciseOf(exerciseId).measure, root.units))
    }

    ConfirmDialog {
        id: confirmDelete
        text: Words.deleteWorkoutQuestion(Words.longDay(root.performedOn))
        yesText: Words.deleteWord
        onAccepted: Workouts.remove(Workouts.editingId)
    }

    ResultCard {
        id: resultCard
        onFinished: {
            Workouts.clearResult()
            root.leave()
        }
    }

    Popup {
        id: routineMenu
        modal: true
        anchors.centerIn: Overlay.overlay
        width: 420
        padding: Preferences.spacingMedium
        background: Rectangle {
            radius: Preferences.cornerRadius
            color: Preferences.backgroundSecondary
            border.color: Preferences.borderColor
        }
        Column {
            objectName: "routineMenu"
            width: parent.width
            spacing: 4
            Repeater {
                model: Workouts.routines
                MenuRow {
                    required property var modelData
                    objectName: "routineOption-" + modelData.id
                    text: Words.routineOption(modelData.title, modelData.programTitle)
                    onPicked: {
                        routineMenu.close()
                        Workouts.startNew(modelData.id)
                    }
                }
            }
            MenuRow {
                objectName: "routineOption-free"
                text: Words.freeWorkout
                onPicked: {
                    routineMenu.close()
                    Workouts.startNew(0)
                }
            }
        }
    }

    Flickable {
        id: flick
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: footer.top; margins: Preferences.spacingLarge }
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        Column {
            id: column
            width: flick.width
            spacing: Preferences.spacingLarge

            Text {
                objectName: "logTitle"
                text: root.past ? Words.editWorkoutTitle : Words.logTitle
                color: Preferences.textPrimary
                font.family: Preferences.headingFont
                font.pixelSize: 26
            }

            Row {
                spacing: Preferences.spacingLarge
                Column {
                    spacing: 6
                    Caption { text: Words.dateLabel }
                    Row {
                        spacing: 4
                        ActionButton {
                            objectName: "logDayBack"
                            text: "‹"
                            onClicked: root.performedOn = Log.shiftDay(root.performedOn, -1)
                        }
                        Rectangle {
                            width: 220
                            height: 38
                            radius: Preferences.controlRadius
                            color: Preferences.backgroundTertiary
                            Text {
                                objectName: "logDate"
                                anchors.centerIn: parent
                                text: Words.logDay(root.performedOn, Programs.todayDate)
                                color: Preferences.textPrimary
                                font.family: Preferences.appFont
                                font.pixelSize: Preferences.fontSizeBody
                            }
                        }
                        ActionButton {
                            objectName: "logDayForward"
                            text: "›"
                            enabled: root.performedOn < Programs.todayDate
                            onClicked: root.performedOn = Log.shiftDay(root.performedOn, 1)
                        }
                    }
                }
                Column {
                    spacing: 6
                    Caption { text: Words.routineLabel }
                    ActionButton {
                        objectName: "logRoutine"
                        width: 280
                        enabled: !root.past
                        text: root.routineText()
                        onClicked: {
                            Workouts.loadRoutines()
                            routineMenu.open()
                        }
                    }
                }
                Text {
                    anchors.bottom: parent.bottom
                    bottomPadding: 10
                    text: root.past ? Words.routineStays : Words.logHint
                    color: Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.fontSizeLabel
                }
            }

            Text {
                objectName: "logLoading"
                visible: !root.past && Workouts.draftLoading
                text: Words.logLoading
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.fontSizeBody
            }
            Row {
                visible: !root.past && Workouts.draftError.length > 0
                spacing: Preferences.spacingMedium
                Text {
                    objectName: "logUnavailable"
                    anchors.verticalCenter: parent.verticalCenter
                    text: Workouts.draftError === "not_found" ? Words.failure("not_found") : Words.logUnavailable
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.fontSizeBody
                }
                ActionButton { text: Words.tryAgain; onClicked: Workouts.startNew(Workouts.routineId) }
            }
            Text {
                objectName: "logLeftOut"
                visible: !root.past && !Workouts.draftLoading && (Workouts.draft.leftOut || 0) > 0
                width: parent.width
                wrapMode: Text.WordWrap
                text: Words.logLeftOut(Workouts.draft.leftOut || 0)
                color: Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.fontSizeBody
            }
            Text {
                objectName: "logEmpty"
                visible: root.filled && !root.past && root.cards.length === 0 && (Workouts.draft.leftOut || 0) === 0
                text: Words.logEmpty
                color: Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.fontSizeBody
            }

            // ---- The cards: three to a row (the mockup's L2) ----
            Flow {
                id: grid
                width: parent.width
                spacing: Preferences.spacingMedium
                readonly property real cardWidth: (width - 2 * spacing) / 3

                Repeater {
                    // By count, not by the cards themselves: replacing root.cards with a changed copy then keeps every
                    // card (and an open editor) instead of making them anew.
                    model: root.cards.length
                    Rectangle {
                        id: cardBox
                        required property int index
                        readonly property var card: root.cards[index] || ({ sets: [] })
                        readonly property var exercise: root.exerciseOf(card.exerciseId)
                        objectName: "logCard"
                        width: grid.cardWidth
                        height: cardColumn.implicitHeight + 40
                        radius: Preferences.cornerRadius
                        color: Preferences.backgroundSecondary
                        border.width: 1
                        border.color: root.problemCard === index && root.problemSet < 0 ? Preferences.dangerColor : Preferences.borderColor

                        Column {
                            id: cardColumn
                            x: 20
                            y: 20
                            width: cardBox.width - 40
                            spacing: Preferences.spacingMedium

                            Item {
                                width: parent.width
                                height: 56
                                PictureFrame {
                                    id: cardPicture
                                    width: 56
                                    height: 56
                                    name: (cardBox.exercise.pictures || []).length ? cardBox.exercise.pictures[0] : ""
                                }
                                Column {
                                    anchors { left: cardPicture.right; leftMargin: 12; right: remove.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    spacing: 2
                                    Text {
                                        objectName: "logCardName"
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: cardBox.exercise.name || Words.unknownExercise
                                        color: Preferences.textPrimary
                                        font.family: Preferences.headingFont
                                        font.pixelSize: Preferences.fontSizeHeading
                                    }
                                    Text {
                                        objectName: "logCardTarget"
                                        visible: !!cardBox.card.item
                                        text: cardBox.card.item ? Units.target(cardBox.card.item, cardBox.card.measure) : ""
                                        color: Preferences.textMuted
                                        font.family: Preferences.appFont
                                        font.pixelSize: Preferences.fontSizeLabel
                                    }
                                }
                                Text {
                                    id: remove
                                    objectName: "logCardRemove"
                                    anchors { right: parent.right; top: parent.top }
                                    text: "×"
                                    color: Preferences.textMuted
                                    font.pixelSize: 20
                                    MouseArea {
                                        anchors.fill: parent
                                        anchors.margins: -8
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.closeEditor()
                                            root.cards = Log.withoutCard(root.cards, cardBox.index)
                                        }
                                    }
                                }
                            }

                            GoldChip {
                                objectName: "logCardSuggestion"
                                visible: !!cardBox.card.suggestion && cardBox.card.suggestion.kind === "increase"
                                text: visible ? Words.suggestedNext(Log.proposal(cardBox.card.suggestion)) : ""
                            }

                            Flow {
                                width: parent.width
                                spacing: Preferences.spacingSmall
                                Repeater {
                                    model: cardBox.card.sets.length
                                    Loader {
                                        id: slot
                                        required property int index
                                        readonly property bool editing: root.editCard === cardBox.index && root.editSet === index
                                        readonly property var setValue: cardBox.card.sets[index] || ({})
                                        sourceComponent: editing ? editorComponent : chipComponent

                                        Component {
                                            id: chipComponent
                                            SetChip {
                                                objectName: "setChip"
                                                set: slot.setValue
                                                measure: cardBox.card.measure
                                                units: root.units
                                                flagged: root.problemCard === cardBox.index && root.problemSet === slot.index
                                                onEdit: {
                                                    root.commitEditor()
                                                    root.editCard = cardBox.index
                                                    root.editSet = slot.index
                                                }
                                            }
                                        }
                                        Component {
                                            id: editorComponent
                                            SetEditor {
                                                id: editorItem
                                                width: Math.min(300, cardColumn.width)
                                                set: slot.setValue
                                                measure: cardBox.card.measure
                                                problem: root.problemCard === cardBox.index && root.problemSet === slot.index ? root.problem : ""
                                                Component.onCompleted: root.openEditor = editorItem
                                                Component.onDestruction: if (root.openEditor === editorItem) root.openEditor = null
                                                onDone: value => {
                                                    if (root.openEditor === editorItem)
                                                        root.openEditor = null
                                                    root.cards = Log.withSet(root.cards, cardBox.index, slot.index, value)
                                                    if (root.problemCard === cardBox.index && root.problemSet === slot.index) {
                                                        root.problem = ""
                                                        root.problemCard = -1
                                                        root.problemSet = -1
                                                    }
                                                    root.closeEditor()
                                                }
                                                onRemoved: {
                                                    if (root.openEditor === editorItem)
                                                        root.openEditor = null
                                                    root.closeEditor()
                                                    root.cards = Log.withoutSet(root.cards, cardBox.index, slot.index)
                                                }
                                            }
                                        }
                                    }
                                }
                                Rectangle {
                                    objectName: "logAddSet"
                                    width: 34
                                    height: 34
                                    radius: 17
                                    color: Preferences.backgroundTertiary
                                    border.width: 1
                                    border.color: Preferences.borderColor
                                    Text {
                                        anchors.centerIn: parent
                                        text: "+"
                                        color: Preferences.accentColor
                                        font.pixelSize: 18
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.commitEditor()
                                            root.cards = Log.addSet(root.cards, cardBox.index, root.units)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            InputField {
                objectName: "logNote"
                width: Math.min(parent.width, 640)
                placeholderText: Words.workoutNote
                text: root.note
                onTextEdited: root.note = text
            }
        }
    }

    // ---- The footer: it stays put while the cards scroll ----
    Rectangle {
        id: footer
        objectName: "logFooter"
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 72
        color: Preferences.backgroundSecondary

        Rectangle { width: parent.width; height: 1; color: Preferences.borderColor }

        Row {
            anchors { left: parent.left; leftMargin: Preferences.spacingLarge; verticalCenter: parent.verticalCenter }
            spacing: Preferences.spacingMedium
            ActionButton {
                objectName: "logAddExercise"
                text: "+ " + Words.addExercise
                onClicked: {
                    root.commitEditor()
                    picker.open()
                }
            }
            ActionButton {
                objectName: "logDelete"
                visible: root.past
                // The confirmation names the workout's date, so it waits for the workout to arrive.
                enabled: Workouts.editing.id === Workouts.editingId
                danger: true
                text: Words.deleteWorkout
                onClicked: confirmDelete.open()
            }
        }

        Row {
            anchors { right: parent.right; rightMargin: Preferences.spacingLarge; verticalCenter: parent.verticalCenter }
            spacing: Preferences.spacingMedium
            Problem {
                objectName: "logProblem"
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 420)
                text: root.problem.length ? root.problem : root.openProblem
            }
            Text {
                objectName: "logSummary"
                anchors.verticalCenter: parent.verticalCenter
                text: Words.logSummary(Log.counts(root.cards).sets, Log.counts(root.cards).exercises)
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.fontSizeLabel
            }
            ActionButton { objectName: "logCancel"; text: Words.cancel; onClicked: root.leave() }
            ActionButton {
                objectName: "logSave"
                primary: true
                enabled: !root.saving && !Workouts.busy && root.openProblem.length === 0
                text: Words.saveWorkout
                onClicked: root.save()
            }
        }
    }

    // A line of the routine menu.
    component MenuRow: Rectangle {
        id: menuRow
        property string text: ""
        signal picked()
        width: parent ? parent.width : 0
        height: 40
        radius: Preferences.controlRadius
        color: rowMouse.containsMouse ? Preferences.backgroundTertiary : "transparent"
        Text {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            text: menuRow.text
            color: Preferences.textPrimary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.fontSizeBody
        }
        MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: menuRow.picked()
        }
    }
}
