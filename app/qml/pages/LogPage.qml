import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import "../logic/words.mjs" as Words
import "../logic/forms.mjs" as Forms
import "../logic/logbook.mjs" as Log
import "../logic/units.mjs" as Units

// Log a workout (spec §6, layout L2 "Cards"; facelift spec §3): the title, then the date and the routine as two
// labelled controls with the hint under them; a card per exercise (2 across on the laptop, 3 on a wide window), each
// with a big picture, its sets as chips (a click edits one in place, "+" adds one) and a quiet × to remove it; a dashed
// "+ Add exercise" card after the last one, and Save in a footer that stays put. A new workout starts from
// Workouts.startNew (next up from Today, any routine from the routine control, or a free one, whose empty page is a
// dashed area that opens the picker); a past one from Workouts.open, the same page with Delete in its ⋯ menu. Saving
// shows the result card. What was typed stays on the page when a save is refused or Pride can't be reached, and the
// next Save sends the same clientId, so the workout is stored once (decision 26).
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
    // Routine planning spec section 2: on a set-days program a new workout's routine follows the chosen date, until the
    // person picks a routine by hand or changes a card (then what they did stays). The cards as filled, to tell.
    property bool routinePicked: false
    property string filledCards: ""
    readonly property bool followsDate: !root.past && !root.routinePicked
                                        && !!Programs.today && Programs.today.schedule === "days"
    // A past workout that could not be opened (gone elsewhere, or out of reach) is said so, from the service's own error
    // rather than its failed signal, which can arrive before this page exists. Without the workout's data there is no
    // save, so a half-empty edit can never overwrite it.
    readonly property string openProblem: root.past && Workouts.editingError.length ? Words.saveProblem(Workouts.editingError, "") : ""
    // The two heading controls share a height and padding.
    readonly property int controlHeight: Math.round(44 * Preferences.sizeScale)
    readonly property int controlPad: Math.round(14 * Preferences.sizeScale)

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
    function openPicker() {
        root.commitEditor()
        picker.open()
    }
    function leave() { Nav.navigateTo(root.past ? "progress-page" : "today-page") }

    // The date moved: on set days, while nothing was changed by hand, that date's routine is asked for.
    function moveDate(days) {
        root.performedOn = Log.shiftDay(root.performedOn, days)
        if (root.followsDate && JSON.stringify(root.cards) === root.filledCards)
            Workouts.startForDate(root.performedOn)
    }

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
        root.filledCards = JSON.stringify(root.cards)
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

    // The routine list opens under the routine control.
    Popup {
        id: routineMenu
        parent: routineControl
        y: routineControl.height + Preferences.sGapS
        width: Math.max(routineControl.width, Math.round(420 * Preferences.sizeScale))
        margins: Preferences.sGapM
        modal: true
        dim: false
        padding: Preferences.sGapS
        background: Rectangle {
            radius: Preferences.sRadius
            color: Preferences.backgroundSecondary
            border.color: Preferences.borderColor
        }
        Column {
            objectName: "routineMenu"
            width: parent.width
            spacing: Math.round(4 * Preferences.sizeScale)
            Repeater {
                model: Workouts.routines
                MenuRow {
                    required property var modelData
                    objectName: "routineOption-" + modelData.id
                    text: Words.routineOption(modelData.title, modelData.programTitle)
                    onPicked: {
                        root.routinePicked = true
                        routineMenu.close()
                        Workouts.startNew(modelData.id)
                    }
                }
            }
            MenuRow {
                objectName: "routineOption-free"
                text: Words.freeWorkout
                onPicked: {
                    root.routinePicked = true
                    routineMenu.close()
                    Workouts.startNew(0)
                }
            }
        }
    }

    PageColumn {
        id: page
        objectName: "logScroll"
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: footer.top }
        ScrollBar.vertical: ScrollBar {}

        // ---- The heading: the title (with ⋯ for a past workout), the two labelled controls, the hint ----
        Item {
            width: page.columnWidth
            height: Math.max(title.implicitHeight, more.height)
            Text {
                id: title
                objectName: "logTitle"
                anchors { left: parent.left; right: more.visible ? more.left : parent.right; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: root.past ? Words.editWorkoutTitle : Words.logTitle
                color: Preferences.textPrimary
                font.family: Preferences.headingFont
                font.pixelSize: Preferences.sTitle
            }
            MoreMenu {
                id: more
                objectName: "logMore"
                anchors { right: parent.right; verticalCenter: title.verticalCenter }
                visible: root.past
                // The confirmation names the workout's date, so it waits for the workout to arrive.
                enabled: Workouts.editing.id === Workouts.editingId
                items: [{ name: "logDelete", text: Words.deleteWorkout, danger: true }]
                onPicked: name => {
                    if (name === "logDelete")
                        confirmDelete.open()
                }
            }
        }

        Column {
            width: page.columnWidth
            spacing: Preferences.sGapS

            Flow {
                width: parent.width
                spacing: Preferences.sGapM

                Rectangle {
                    id: dateControl
                    objectName: "logDateControl"
                    width: dateRow.implicitWidth + 2 * root.controlPad
                    height: root.controlHeight
                    radius: Preferences.sControlRadius
                    color: Preferences.backgroundSecondary
                    border.width: 1
                    border.color: Preferences.borderColor
                    Row {
                        id: dateRow
                        anchors.centerIn: parent
                        spacing: Math.round(10 * Preferences.sizeScale)
                        Eyebrow { anchors.verticalCenter: parent.verticalCenter; text: Words.dateLabel }
                        StepArrow {
                            objectName: "logDayBack"
                            anchors.verticalCenter: parent.verticalCenter
                            glyph: "‹"
                            onClicked: root.moveDate(-1)
                        }
                        Text {
                            objectName: "logDate"
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(implicitWidth, Math.round(170 * Preferences.sizeScale))
                            horizontalAlignment: Text.AlignHCenter
                            text: Words.logDay(root.performedOn, Programs.todayDate)
                            color: Preferences.textPrimary
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.sBody
                        }
                        StepArrow {
                            objectName: "logDayForward"
                            anchors.verticalCenter: parent.verticalCenter
                            glyph: "›"
                            enabled: root.performedOn < Programs.todayDate
                            onClicked: root.moveDate(1)
                        }
                    }
                }

                Rectangle {
                    id: routineControl
                    objectName: "logRoutine"
                    property string label: Words.routineLabel
                    property string text: root.routineText()
                    enabled: !root.past
                    width: routineRow.implicitWidth + 2 * root.controlPad
                    height: root.controlHeight
                    radius: Preferences.sControlRadius
                    color: routineMouse.containsMouse && enabled ? Preferences.backgroundTertiary : Preferences.backgroundSecondary
                    border.width: 1
                    border.color: Preferences.borderColor
                    Accessible.role: Accessible.Button
                    Accessible.name: routineControl.label + ": " + routineControl.text
                    Row {
                        id: routineRow
                        anchors.centerIn: parent
                        spacing: Math.round(10 * Preferences.sizeScale)
                        Eyebrow { anchors.verticalCenter: parent.verticalCenter; text: routineControl.label }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: routineControl.text
                            color: routineControl.enabled ? Preferences.textPrimary : Preferences.textSecondary
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.sBody
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: routineControl.enabled
                            text: "▾"
                            color: Preferences.textMuted
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.sBody
                        }
                    }
                    MouseArea {
                        id: routineMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: routineControl.enabled
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Workouts.loadRoutines()
                            routineMenu.open()
                        }
                    }
                }
            }

            Text {
                objectName: "logHint"
                visible: root.past || Workouts.routineId > 0
                width: parent.width
                wrapMode: Text.WordWrap
                text: root.past ? Words.routineStays : Words.logHint
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sLabel
            }
        }

        // ---- What the routine's draft says while it comes, or when it can't ----
        Text {
            objectName: "logLoading"
            visible: !root.past && Workouts.draftLoading
            text: Words.logLoading
            color: Preferences.textMuted
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }
        Row {
            visible: !root.past && Workouts.draftError.length > 0
            spacing: Preferences.sGapM
            Text {
                objectName: "logUnavailable"
                anchors.verticalCenter: parent.verticalCenter
                text: Workouts.draftError === "not_found" ? Words.failure("not_found") : Words.logUnavailable
                color: Preferences.textPrimary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }
            ActionButton { text: Words.tryAgain; onClicked: Workouts.startNew(Workouts.routineId) }
        }
        Text {
            objectName: "logLeftOut"
            visible: !root.past && !Workouts.draftLoading && (Workouts.draft.leftOut || 0) > 0
            width: page.columnWidth
            wrapMode: Text.WordWrap
            text: Words.logLeftOut(Workouts.draft.leftOut || 0)
            color: Preferences.textSecondary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }

        // ---- A free workout with nothing yet: a large dashed area that opens the picker ----
        DashedArea {
            objectName: "logEmpty"
            visible: root.filled && !root.past && root.cards.length === 0 && (Workouts.draft.leftOut || 0) === 0
            width: page.columnWidth
            height: Math.round(220 * Preferences.sizeScale)
            big: true
            text: Words.logEmpty
            onClicked: root.openPicker()
        }

        // ---- The cards: 2 across on the laptop, 3 on a wide window (facelift spec §3) ----
        Flow {
            id: grid
            objectName: "logGrid"
            readonly property int columns: Preferences.sizeScale > 1 ? 3 : 2
            readonly property real cardWidth: Math.floor((width - (columns - 1) * spacing) / columns)
            visible: root.cards.length > 0
            width: page.columnWidth
            spacing: Preferences.sGapM

            Repeater {
                // By count, not by the cards themselves: replacing root.cards with a changed copy then keeps every
                // card (and an open editor) instead of making them anew.
                model: root.cards.length
                Rectangle {
                    id: cardBox
                    required property int index
                    readonly property var card: root.cards[index] || ({ sets: [] })
                    readonly property var exercise: root.exerciseOf(card.exerciseId)
                    readonly property int pad: Math.round(12 * Preferences.sizeScale)
                    objectName: "logCard"
                    width: grid.cardWidth
                    height: Math.max(cardPicture.height, cardColumn.implicitHeight) + 2 * pad
                    radius: Preferences.sRadius
                    color: Preferences.backgroundSecondary
                    border.width: 1
                    border.color: root.problemCard === index && root.problemSet < 0 ? Preferences.dangerColor
                                  : cardHover.hovered ? Preferences.textMuted : Preferences.borderColor
                    // Hovering lifts the card a little (facelift spec §2).
                    transform: Translate {
                        y: cardHover.hovered ? -Math.round(2 * Preferences.sizeScale) : 0
                        Behavior on y { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                    HoverHandler { id: cardHover }

                    PictureFrame {
                        id: cardPicture
                        objectName: "logCardPicture"
                        x: cardBox.pad
                        y: cardBox.pad
                        width: Math.round(132 * Preferences.sizeScale)
                        height: Math.round(88 * Preferences.sizeScale)
                        radius: Math.round(10 * Preferences.sizeScale)
                        name: (cardBox.exercise.pictures || []).length ? cardBox.exercise.pictures[0] : ""
                    }

                    IconButton {
                        id: remove
                        objectName: "logCardRemove"
                        anchors { right: parent.right; top: parent.top; margins: Math.round(cardBox.pad / 2) }
                        icon: "qrc:/images/close.svg"
                        tip: Words.removeExercise
                        onClicked: {
                            root.closeEditor()
                            root.cards = Log.withoutCard(root.cards, cardBox.index)
                        }
                    }

                    Column {
                        id: cardColumn
                        x: cardPicture.x + cardPicture.width + Math.round(16 * Preferences.sizeScale)
                        y: cardBox.pad
                        width: remove.x - x - Preferences.sGapS
                        spacing: Preferences.sGapS

                        Text {
                            objectName: "logCardName"
                            width: parent.width
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            text: cardBox.exercise.name || Words.unknownExercise
                            color: Preferences.textPrimary
                            font.family: Preferences.headingFont
                            font.pixelSize: Preferences.sHeading
                        }
                        Text {
                            objectName: "logCardTarget"
                            visible: !!cardBox.card.item
                            width: parent.width
                            elide: Text.ElideRight
                            text: cardBox.card.item ? Units.target(cardBox.card.item, cardBox.card.measure) : ""
                            color: Preferences.textSecondary
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.sTarget
                            font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                        }
                        GoldChip {
                            objectName: "logCardSuggestion"
                            visible: !!cardBox.card.suggestion && cardBox.card.suggestion.kind === "increase"
                            text: visible ? Words.suggestedNext(Log.proposal(cardBox.card.suggestion, cardBox.card.item)) : ""
                        }

                        Flow {
                            width: parent.width
                            spacing: Preferences.sGapS
                            Repeater {
                                model: cardBox.card.sets.length
                                Loader {
                                    id: slot
                                    required property int index
                                    readonly property bool editing: root.editCard === cardBox.index && root.editSet === index
                                    readonly property var setValue: cardBox.card.sets[index] || ({})
                                    // The set as its editor opened, so the chip that comes back flashes only when the
                                    // edit changed it (facelift spec §2).
                                    property string editedFrom: ""
                                    sourceComponent: editing ? editorComponent : chipComponent
                                    onLoaded: {
                                        if (slot.editing) {
                                            slot.editedFrom = JSON.stringify(slot.setValue)
                                        } else if (slot.editedFrom.length) {
                                            if (JSON.stringify(slot.setValue) !== slot.editedFrom)
                                                slot.item.flash()
                                            slot.editedFrom = ""
                                        }
                                    }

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
                                            width: Math.min(Math.round(300 * Preferences.sizeScale), cardColumn.width)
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
                                width: Math.round(38 * Preferences.sizeScale)
                                height: width
                                radius: width / 2
                                color: addSetMouse.containsMouse ? Qt.lighter(Preferences.backgroundTertiary, 1.2) : Preferences.backgroundTertiary
                                border.width: 1
                                border.color: Preferences.borderColor
                                Text {
                                    anchors.centerIn: parent
                                    text: "+"
                                    color: Preferences.accentColor
                                    font.family: Preferences.appFont
                                    font.pixelSize: Math.round(18 * Preferences.sizeScale)
                                }
                                MouseArea {
                                    id: addSetMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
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

        // ---- "+ Add exercise" after the last card ----
        DashedArea {
            objectName: "logAddExerciseCard"
            visible: root.cards.length > 0
            width: page.columnWidth
            height: Math.round(64 * Preferences.sizeScale)
            text: Words.addExercisePlus
            onClicked: root.openPicker()
        }

        InputField {
            objectName: "logNote"
            width: Math.min(page.columnWidth, Math.round(640 * Preferences.sizeScale))
            height: Preferences.sControl
            font.pixelSize: Preferences.sBody
            placeholderText: Words.workoutNote
            text: root.note
            onTextEdited: root.note = text
        }
    }

    // ---- The footer: it stays put while the cards scroll, lined up with the page column ----
    Rectangle {
        id: footer
        objectName: "logFooter"
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Math.round(72 * Preferences.sizeScale)
        color: Preferences.backgroundSecondary

        Rectangle { width: parent.width; height: 1; color: Preferences.borderColor }

        Item {
            x: (footer.width - page.columnWidth) / 2
            width: page.columnWidth
            height: parent.height

            ActionButton {
                objectName: "logAddExercise"
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: Words.addExercisePlus
                onClicked: root.openPicker()
            }

            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Preferences.sGapM
                Problem {
                    objectName: "logProblem"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Math.round(420 * Preferences.sizeScale))
                    font.pixelSize: Preferences.sLabel
                    text: root.problem.length ? root.problem : root.openProblem
                }
                Text {
                    objectName: "logSummary"
                    anchors.verticalCenter: parent.verticalCenter
                    text: Words.logSummary(Log.counts(root.cards).sets, Log.counts(root.cards).exercises)
                    color: Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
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
    }

    // A line of the routine list.
    component MenuRow: Rectangle {
        id: menuRow
        property string text: ""
        signal picked()
        width: parent ? parent.width : 0
        height: Math.round(40 * Preferences.sizeScale)
        radius: Preferences.sControlRadius
        color: rowMouse.containsMouse ? Preferences.backgroundTertiary : "transparent"
        Text {
            x: Math.round(12 * Preferences.sizeScale)
            anchors.verticalCenter: parent.verticalCenter
            text: menuRow.text
            color: Preferences.textPrimary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }
        MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: menuRow.picked()
        }
    }

    // ‹ or › beside the date.
    component StepArrow: Rectangle {
        id: arrow
        property string glyph: ""
        signal clicked()
        width: Math.round(28 * Preferences.sizeScale)
        height: width
        radius: Preferences.sControlRadius
        color: arrowMouse.containsMouse && arrow.enabled ? Preferences.backgroundTertiary : "transparent"
        opacity: arrow.enabled ? 1 : 0.35
        Text {
            anchors.centerIn: parent
            text: arrow.glyph
            color: Preferences.textSecondary
            font.family: Preferences.appFont
            font.pixelSize: Math.round(20 * Preferences.sizeScale)
        }
        MouseArea {
            id: arrowMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: arrow.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: arrow.clicked()
        }
    }

    // A dashed place to click: "+ Add exercise" after the cards, and a free workout's empty page.
    component DashedArea: Item {
        id: area
        property string text: ""
        property bool big: false
        signal clicked()

        Shape {
            anchors.fill: parent
            ShapePath {
                strokeColor: areaMouse.containsMouse ? Preferences.accentColor : Preferences.borderColor
                strokeWidth: 1.5
                strokeStyle: ShapePath.DashLine
                dashPattern: [4, 3]
                fillColor: areaMouse.containsMouse ? Preferences.backgroundSecondary : "transparent"
                startX: Preferences.sRadius; startY: 0
                PathLine { x: area.width - Preferences.sRadius; y: 0 }
                PathArc { x: area.width; y: Preferences.sRadius; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
                PathLine { x: area.width; y: area.height - Preferences.sRadius }
                PathArc { x: area.width - Preferences.sRadius; y: area.height; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
                PathLine { x: Preferences.sRadius; y: area.height }
                PathArc { x: 0; y: area.height - Preferences.sRadius; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
                PathLine { x: 0; y: Preferences.sRadius }
                PathArc { x: Preferences.sRadius; y: 0; radiusX: Preferences.sRadius; radiusY: Preferences.sRadius }
            }
        }
        Column {
            anchors.centerIn: parent
            width: parent.width - 2 * Preferences.sGapL
            spacing: Preferences.sGapS
            TintedIcon {
                visible: area.big
                anchors.horizontalCenter: parent.horizontalCenter
                source: "qrc:/images/plus.svg"
                size: Math.round(36 * Preferences.sizeScale)
                color: Preferences.accentColor
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: area.text
                color: Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: area.big ? Math.round(18 * Preferences.sizeScale) : Math.round(15 * Preferences.sizeScale)
            }
        }
        MouseArea {
            id: areaMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: area.clicked()
        }
    }
}
