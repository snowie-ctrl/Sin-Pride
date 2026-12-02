import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/forms.mjs" as Forms
import "../logic/units.mjs" as Units

// The Routine editor, layout R1 (facelift spec §3): the routine on the left, one card per exercise, and the add panel
// always open on the right. A card saves when a field is finished (Enter or leaving it): the whole row is checked with
// forms.mjs first, a refusal is worded under the card and nothing is sent, and the fields keep what was typed, because
// cards are rebuilt only when the service brings a new program, which a refusal never does.
Rectangle {
    id: root
    objectName: "routinePage"

    color: Preferences.backgroundPrimary

    // Every target the server's full replace takes (server/prideChecks.py itemTargets), the ramp included (routine
    // planning spec §1): a plain item sends ramp null.
    readonly property var targetFields: ["sets", "repsMin", "repsMax", "targetWeight", "targetUnit", "targetSeconds",
                                         "targetDistance", "distanceUnit", "restSeconds", "note", "ramp"]

    readonly property bool hasRoutine: Programs.currentRoutineId > 0
    readonly property var routine: Programs.currentRoutine
    readonly property var items: hasRoutine && routine.items !== undefined ? routine.items : []
    readonly property string programTitle: Programs.current.title !== undefined ? Programs.current.title : ""
    readonly property int setCount: root.items.reduce((n, item) => n + (item.sets || 0), 0)

    // The frame (facelift spec §1, §3): side margins, the panel (400 on the laptop, 460 base on the 27"; the size step
    // scales both), the room between the columns, a card's picture (168 base, 3:2) and a card's padding.
    readonly property int margin: Preferences.sGapL * 2
    readonly property int panelWidth: Math.round((Preferences.sizeScale > 1 ? 460 : 400) * Preferences.sizeScale)
    readonly property int columnGap: Preferences.sGapL
    readonly property int pictureWidth: Math.round(168 * Preferences.sizeScale)
    readonly property int cardPad: Math.round(12 * Preferences.sizeScale)

    property string problem: ""
    // The routine's title last sent as a rename; Enter and then leaving the field both finish editing, and must send once.
    property string sentTitle: ""
    // The item a card last sent, so a refusal is worded under that card and under no other.
    property int editingItem: 0
    // The item whose card gets the focus back after a move rebuilt the cards, so Alt+arrows can be pressed again.
    property int refocusId: 0
    // The drag of a grip: which card, how far the pointer has moved, the place it would land in, and the room it needs.
    property int dragFrom: -1
    property real dragDelta: 0
    property int dragTarget: -1
    property real dragStep: 0
    // An exercise was just added from the panel: when the program comes back with one more item, the list shows it.
    property bool showAdded: false
    property int countBeforeAdd: 0

    // The catalog can arrive after the page does, and an own exercise can change, so the lookup reads their revisions.
    function exerciseOf(item) {
        return ExerciseStore.revision >= 0 && Catalog.own !== undefined ? Catalog.exercise(item.exerciseId) : ({})
    }

    function renameRoutine(text) {
        if (!root.hasRoutine)
            return
        const title = text.trim()
        if (title === root.routine.title || (root.sentTitle.length > 0 && title === root.sentTitle))
            return
        const bad = Forms.titleProblem(title)
        if (bad.length > 0) {
            root.problem = bad
            nameField.text = root.routine.title
            return
        }
        root.problem = ""
        root.sentTitle = title
        Programs.renameRoutine(Programs.currentRoutineId, title)
    }

    // Sends the whole new order, or nothing when the card stays where it was.
    function moveItem(from, to) {
        const ids = root.items.map(i => i.id)
        const place = Math.max(0, Math.min(ids.length - 1, to))
        if (from < 0 || from >= ids.length || place === from)
            return
        root.refocusId = ids[from]
        ids.splice(place, 0, ids.splice(from, 1)[0])
        Programs.reorderItems(Programs.currentRoutineId, ids)
    }

    function endDrag() {
        root.dragFrom = -1
        root.dragDelta = 0
        root.dragTarget = -1
    }

    // The card under the pointer is where the dragged one would land (cards differ in height when one shows a refusal).
    function rowAt(y) {
        let found = root.items.length - 1
        for (let i = 0; i < root.items.length; ++i) {
            const r = itemRepeater.itemAt(i)
            if (r && y < r.y + r.height) {
                found = i
                break
            }
        }
        return Math.max(0, found)
    }

    // A tile in the panel was clicked: the exercise goes to the end of the routine (the server appends it).
    function addExercise(exerciseId) {
        if (root.showAdded)
            return
        root.countBeforeAdd = root.items.length
        root.showAdded = true
        Programs.addItem(Programs.currentRoutineId, exerciseId)
    }

    // Scrolls the list to its foot, where the new card is.
    function showLast() {
        itemList.forceLayout()
        body.forceLayout()
        flick.contentY = Math.max(0, flick.contentHeight - flick.height)
    }

    function askToDelete() {
        confirmRoutine.routineId = Programs.currentRoutineId
        confirmRoutine.text = Words.deleteRoutineQuestion(root.routine.title)
        confirmRoutine.open()
    }

    onItemsChanged: {
        if (root.showAdded && root.items.length > root.countBeforeAdd) {
            root.showAdded = false
            Qt.callLater(root.showLast)
        }
    }

    Connections {
        target: Programs
        function onSaved(what) {
            root.problem = ""
            root.sentTitle = ""
            root.editingItem = 0
        }
        function onFailed(what, code, field) {
            root.sentTitle = ""
            root.refocusId = 0
            root.showAdded = false
            // A refused card save is worded under its card; the rest, here. The cards' own handlers run in the same
            // emission, so the marker is cleared only after them.
            if (!(what === "item" && root.editingItem > 0))
                root.problem = Words.saveProblem(code, field)
            // The typed name is put back only when the server refused that name; for anything else (the server out
            // of reach, another field) the form keeps what was typed (spec §8).
            if (what === "routine" && code === "invalid" && field === "title" && root.hasRoutine)
                nameField.text = root.routine.title
            Qt.callLater(() => { root.editingItem = 0 })
        }
        function onGone() {
            root.editingItem = 0
            root.refocusId = 0
            Nav.navigateTo("programs-page")
        }
    }

    // Delete moved here from Programs (facelift spec §3); it still asks first. Programs shows a refusal, if one comes,
    // through its own failed() handler once the editor has gone back to it.
    ConfirmDialog {
        id: confirmRoutine
        property int routineId: 0
        yesText: Words.deleteWord
        onAccepted: {
            Programs.removeRoutine(confirmRoutine.routineId)
            Nav.navigateTo("programs-page")
        }
    }

    // The two columns, centred and capped at sMaxContent (facelift spec §1).
    Item {
        id: content
        x: Math.round((root.width - width) / 2)
        y: Math.round(Preferences.sGapL * 1.5)
        width: Math.min(root.width - 2 * root.margin, Preferences.sMaxContent)
        height: root.height - y - Preferences.sGapL

        // ---- No routine open (after a reload) ----
        Column {
            anchors { left: parent.left; top: parent.top }
            visible: !root.hasRoutine
            spacing: Preferences.sGapM
            Text {
                objectName: "routineMissing"
                text: Words.routineMissing
                color: Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }
            ActionButton {
                objectName: "routineMissingBack"
                text: Words.backToPrograms
                onClicked: Nav.navigateTo("programs-page")
            }
        }

        // ---- The routine ----
        Item {
            id: listColumn
            objectName: "routineColumn"
            visible: root.hasRoutine
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
            width: content.width - root.panelWidth - root.columnGap

            Column {
                id: heading
                width: parent.width
                spacing: Preferences.sGapS

                Text {
                    objectName: "routineBack"
                    width: Math.min(implicitWidth, parent.width)
                    text: Words.backCrumb(root.programTitle)
                    elide: Text.ElideRight
                    color: backMouse.containsMouse ? Preferences.textPrimary : Preferences.textSecondary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sBody
                    Accessible.role: Accessible.Link
                    Accessible.name: Words.backTo(root.programTitle)
                    MouseArea {
                        id: backMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Nav.navigateTo("programs-page")
                    }
                }

                // The name at page-title size, edited in place; the pencil puts it into editing.
                Item {
                    width: parent.width
                    height: Math.max(nameField.height, more.height)

                    TextField {
                        id: nameField
                        objectName: "routineNameField"
                        anchors.verticalCenter: parent.verticalCenter
                        x: -leftPadding
                        width: Math.max(Math.round(120 * Preferences.sizeScale),
                                        Math.min(parent.width - rename.width - more.width - 2 * Preferences.sGapS,
                                                 contentWidth + leftPadding + rightPadding
                                                 + Math.round(4 * Preferences.sizeScale)))
                        leftPadding: Math.round(6 * Preferences.sizeScale)
                        rightPadding: leftPadding
                        topPadding: Math.round(2 * Preferences.sizeScale)
                        bottomPadding: topPadding
                        maximumLength: 120
                        selectByMouse: true
                        color: Preferences.textPrimary
                        font.family: Preferences.headingFont
                        font.pixelSize: Preferences.sTitle
                        background: Rectangle {
                            radius: Preferences.sControlRadius
                            color: nameField.activeFocus ? Preferences.backgroundTertiary : "transparent"
                            border.width: nameField.activeFocus ? 1 : 0
                            border.color: Preferences.accentColor
                        }
                        onAccepted: root.renameRoutine(text)
                        onEditingFinished: root.renameRoutine(text)
                    }
                    // A Binding, not a `text:` binding: putting the saved title back by assignment (a refused rename)
                    // would destroy a plain binding, and the field would then stop following the open routine.
                    Binding {
                        target: nameField
                        property: "text"
                        value: root.hasRoutine ? (root.routine.title || "") : ""
                    }
                    IconButton {
                        id: rename
                        objectName: "routineRename"
                        anchors { left: nameField.right; leftMargin: Preferences.sGapS; verticalCenter: parent.verticalCenter }
                        icon: "qrc:/images/pencil.svg"
                        tip: Words.rename
                        onClicked: {
                            nameField.forceActiveFocus()
                            nameField.selectAll()
                        }
                    }
                    MoreMenu {
                        id: more
                        objectName: "routineMore"
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        tip: Words.more
                        items: [{ name: "routineDelete", text: Words.deleteWord, danger: true }]
                        onPicked: name => {
                            if (name === "routineDelete")
                                root.askToDelete()
                        }
                    }
                }

                Text {
                    objectName: "routineSummary"
                    width: parent.width
                    text: Words.routineSummary(root.items.length, root.setCount)
                    elide: Text.ElideRight
                    color: Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
                }

                Problem { objectName: "routineError"; text: root.problem }
            }

            Flickable {
                id: flick
                objectName: "routineList"
                anchors { left: parent.left; right: parent.right; top: heading.bottom; topMargin: Preferences.sGapL
                          bottom: parent.bottom }
                contentWidth: width
                contentHeight: body.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}

                Column {
                    id: body
                    // Room on the right for the scroll bar, so it never covers a card's ×.
                    width: flick.width - Math.round(14 * Preferences.sizeScale)
                    spacing: Preferences.sGapM

                    EmptyState {
                        objectName: "routineEmpty"
                        width: parent.width
                        visible: root.items.length === 0
                        text: Words.routineEmpty
                    }

                    Column {
                        id: itemList
                        width: parent.width
                        spacing: Preferences.sGapM

                        Repeater {
                            id: itemRepeater
                            model: root.items

                            Rectangle {
                                id: row
                                required property var modelData
                                required property int index

                                readonly property var exercise: root.exerciseOf(modelData)
                                readonly property bool known: exercise.id !== undefined
                                readonly property bool gone: !known || exercise.removed === true
                                readonly property string measure: known ? exercise.measure : ""
                                readonly property bool hasReps: measure === "weight_reps" || measure === "reps"
                                // The units a card starts from: its own, else the person's. Picking one assigns it;
                                // nothing else depends on the initial binding, which the assignment may therefore end.
                                property string weightUnit: modelData.targetUnit || (Profile.profile.units === "kg" ? "kg" : "lb")
                                property string distUnit: modelData.distanceUnit || (Profile.profile.units === "kg" ? "km" : "mi")
                                property string error: ""
                                // The targets last sent (as JSON), so Enter and then leaving a field send once.
                                property string sent: ""
                                // "+ Add a note" was clicked; a saved note shows its field anyway.
                                property bool noteOpen: false

                                // Set by set (routine planning spec §1): starts as the item is saved; the toggle
                                // assigns it and saves at once. Cards are rebuilt with each new program, so the
                                // assignment never outlives the answer it asked for.
                                property bool rampMode: Units.hasRamp(row.modelData)
                                // The set line a ramp's missing weight is pointed out at (-1: none), with its words.
                                property int lineProblemSet: -1
                                property string lineProblem: ""
                                // The lines a ramp shows: the saved ramp, or (turning it on) the row copied into
                                // every set.
                                readonly property var rampRows: Units.hasRamp(row.modelData)
                                    ? row.modelData.ramp
                                    : Array.from({ length: Math.max(1, row.modelData.sets || 1) },
                                                 () => ({ repsMin: row.modelData.repsMin, repsMax: row.modelData.repsMax,
                                                          targetWeight: row.modelData.targetWeight }))

                                // The ramp as the lines show it now, fitted to the Sets field: more sets copy the last
                                // line, fewer drop the last ones.
                                function rampFromLines(count) {
                                    const lines = []
                                    for (let i = 0; i < rampRepeater.count; ++i) {
                                        const line = rampRepeater.itemAt(i)
                                        lines.push({ repsMin: Forms.parseNumber(line.minText),
                                                     repsMax: Forms.parseNumber(line.maxText),
                                                     targetWeight: row.optional(line.weightText, Forms.parseNumber) })
                                    }
                                    if (lines.length === 0)
                                        return []
                                    const n = Number.isInteger(count) && count > 0 ? count : lines.length
                                    while (lines.length < n)
                                        lines.push(Object.assign({}, lines[lines.length - 1]))
                                    return lines.slice(0, n)
                                }

                                // The toggle: turning Set by set on copies the row into every set (rampRows does
                                // that); turning it off keeps the top set's values for every set.
                                function setRampMode(on) {
                                    if (on === row.rampMode)
                                        return
                                    if (!on) {
                                        const top = row.rampFromLines(rampRepeater.count).pop()
                                        repsMinField.text = row.number(top.repsMin)
                                        repsMaxField.text = row.number(top.repsMax)
                                        weightField.text = row.number(top.targetWeight)
                                    }
                                    row.rampMode = on
                                    row.commit()
                                }
                                readonly property bool hasNote: noteOpen || (modelData.note || "").length > 0
                                readonly property bool dragging: root.dragFrom === row.index
                                // While another card is dragged, the cards it passes make room for it.
                                readonly property real shift: {
                                    if (root.dragFrom < 0 || row.dragging)
                                        return 0
                                    if (root.dragFrom < row.index && row.index <= root.dragTarget)
                                        return -root.dragStep
                                    if (root.dragTarget <= row.index && row.index < root.dragFrom)
                                        return root.dragStep
                                    return 0
                                }

                                // Two ramps are the same when every set has the same reps and weight (a ramp read through
                                // QML may come back with its keys in another order, so it is not compared as text).
                                function sameRamp(a, b) {
                                    const x = a || [], y = b || []
                                    if (x.length !== y.length)
                                        return false
                                    for (let i = 0; i < x.length; ++i)
                                        for (const k of ["repsMin", "repsMax", "targetWeight"])
                                            if (x[i][k] !== y[i][k])
                                                return false
                                    return true
                                }

                                function number(value) { return value === null || value === undefined ? "" : Units.number(value) }
                                function seconds(value) { return value === null || value === undefined ? "" : Units.duration(value) }
                                function optional(text, parse) { return text.trim().length === 0 ? null : parse(text) }

                                // Reads every field of the card, checks it, and sends it when it differs from what is
                                // saved. A field that does not parse becomes NaN, which Forms.itemProblem refuses in words.
                                function commit() {
                                    if (!row.known)
                                        return
                                    const targets = { sets: Forms.parseNumber(setsField.text), repsMin: null, repsMax: null,
                                                      targetWeight: null, targetUnit: null, targetSeconds: null,
                                                      targetDistance: null, distanceUnit: null,
                                                      restSeconds: row.optional(restField.text, Units.parseDuration),
                                                      note: noteField.text.length > 0 ? noteField.text : null,
                                                      ramp: null }
                                    if (row.hasReps && row.rampMode) {
                                        targets.ramp = row.rampFromLines(targets.sets)
                                        if (Number.isInteger(targets.sets) && targets.sets > 0)
                                            targets.sets = targets.ramp.length
                                        targets.targetUnit = targets.ramp.some(s => s.targetWeight !== null) ? row.weightUnit : null
                                    } else if (row.hasReps) {
                                        targets.repsMin = Forms.parseNumber(repsMinField.text)
                                        targets.repsMax = Forms.parseNumber(repsMaxField.text)
                                        targets.targetWeight = row.optional(weightField.text, Forms.parseNumber)
                                        targets.targetUnit = targets.targetWeight === null ? null : row.weightUnit
                                    } else if (row.measure === "time") {
                                        targets.targetSeconds = Units.parseDuration(secondsField.text)
                                    } else {
                                        targets.targetDistance = row.optional(distanceField.text, Forms.parseNumber)
                                        targets.distanceUnit = targets.targetDistance === null ? null : row.distUnit
                                        targets.targetSeconds = row.optional(distanceSecondsField.text, Units.parseDuration)
                                    }
                                    const bad = Forms.itemProblem(row.measure, targets)
                                    row.lineProblemSet = -1
                                    row.lineProblem = ""
                                    if (bad.field.length > 0) {
                                        // A set with no weight is pointed out at its own line, not under the card.
                                        if (bad.words === Words.rampNeedsWeight) {
                                            row.lineProblemSet = bad.set
                                            row.lineProblem = bad.words
                                            row.error = ""
                                        } else {
                                            row.error = bad.words
                                        }
                                        return
                                    }
                                    row.error = ""
                                    const saved = k => row.modelData[k] === undefined ? null : row.modelData[k]
                                    const changed = root.targetFields.some(k => k === "ramp"
                                        ? !row.sameRamp(targets.ramp, saved("ramp"))
                                        : targets[k] !== saved(k))
                                    const json = JSON.stringify(targets)
                                    if (!changed || json === row.sent)
                                        return
                                    row.sent = json
                                    root.editingItem = row.modelData.id
                                    Programs.updateItem(row.modelData.id, targets)
                                }

                                objectName: "itemRow"
                                width: itemList.width
                                height: Math.max(pic.height, rowBody.implicitHeight) + 2 * root.cardPad
                                z: dragging ? 10 : 0
                                radius: Preferences.sRadius
                                color: Preferences.backgroundSecondary
                                border.width: 1
                                border.color: row.activeFocus || row.dragging ? Preferences.accentColor : Preferences.borderColor
                                transform: Translate { y: row.dragging ? root.dragDelta : row.shift }

                                Component.onCompleted: {
                                    if (root.refocusId === row.modelData.id) {
                                        root.refocusId = 0
                                        row.forceActiveFocus()
                                    }
                                }

                                Keys.onPressed: event => {
                                    if (!(event.modifiers & Qt.AltModifier))
                                        return
                                    if (event.key === Qt.Key_Up) {
                                        root.moveItem(row.index, row.index - 1)
                                        event.accepted = true
                                    } else if (event.key === Qt.Key_Down) {
                                        root.moveItem(row.index, row.index + 1)
                                        event.accepted = true
                                    }
                                }

                                Connections {
                                    target: Programs
                                    function onFailed(what, code, field) {
                                        if (what === "item" && root.editingItem === row.modelData.id) {
                                            row.sent = ""
                                            row.error = Words.saveProblem(code, field)
                                        }
                                    }
                                }

                                // A click anywhere on the card gives it the focus, which Alt+Up and Alt+Down act on.
                                MouseArea {
                                    anchors.fill: parent
                                    onPressed: mouse => { row.forceActiveFocus(); mouse.accepted = true }
                                }

                                MouseArea {
                                    id: grip
                                    objectName: "itemGrip"
                                    x: Math.round(6 * Preferences.sizeScale)
                                    anchors.verticalCenter: pic.verticalCenter
                                    width: Math.round(24 * Preferences.sizeScale)
                                    height: Math.round(40 * Preferences.sizeScale)
                                    cursorShape: Qt.SizeVerCursor
                                    preventStealing: true
                                    property real startY: 0

                                    function pointerY(mouse) { return grip.mapToItem(itemList, mouse.x, mouse.y).y }

                                    onPressed: mouse => {
                                        row.forceActiveFocus()
                                        grip.startY = grip.pointerY(mouse)
                                        root.dragStep = row.height + itemList.spacing
                                        root.dragDelta = 0
                                        root.dragTarget = row.index
                                        root.dragFrom = row.index
                                    }
                                    onPositionChanged: mouse => {
                                        if (!grip.pressed)
                                            return
                                        root.dragDelta = grip.pointerY(mouse) - grip.startY
                                        // Cards keep their layout places while dragged, so the dragged card's middle finds its place.
                                        root.dragTarget = root.rowAt(row.y + row.height / 2 + root.dragDelta)
                                    }
                                    onReleased: {
                                        const from = root.dragFrom
                                        const to = root.dragTarget
                                        root.endDrag()
                                        root.moveItem(from, to)
                                    }
                                    onCanceled: root.endDrag()

                                    TintedIcon {
                                        anchors.centerIn: parent
                                        source: "qrc:/images/grip.svg"
                                        size: Math.round(18 * Preferences.sizeScale)
                                        color: Preferences.textMuted
                                    }
                                }

                                PictureFrame {
                                    id: pic
                                    objectName: "itemPicture"
                                    anchors { left: grip.right; leftMargin: Math.round(6 * Preferences.sizeScale)
                                              top: parent.top; topMargin: root.cardPad }
                                    width: root.pictureWidth
                                    height: Math.round(root.pictureWidth * 2 / 3)
                                    name: row.exercise.pictures && row.exercise.pictures.length > 0 ? row.exercise.pictures[0] : ""
                                }

                                // Destroying things is quiet (facelift spec §2): a muted × at the top right.
                                IconButton {
                                    id: removeButton
                                    objectName: "itemDelete"
                                    anchors { right: parent.right; rightMargin: Preferences.sGapS
                                              top: parent.top; topMargin: Preferences.sGapS }
                                    icon: "qrc:/images/close.svg"
                                    tip: Words.remove
                                    danger: true
                                    onClicked: Programs.removeItem(row.modelData.id)
                                }

                                Column {
                                    id: rowBody
                                    anchors { left: pic.right; leftMargin: Preferences.sGapM
                                              right: removeButton.left; rightMargin: Preferences.sGapS
                                              top: parent.top; topMargin: root.cardPad }
                                    spacing: Preferences.sGapS

                                    Text {
                                        objectName: "itemName"
                                        width: parent.width
                                        text: row.exercise.name || Words.unknownExercise
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        color: Preferences.textPrimary
                                        font.family: Preferences.appFont
                                        font.pixelSize: Preferences.sName
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        visible: row.known
                                        width: parent.width
                                        text: row.known ? Words.valueLabel("measure", row.measure) : ""
                                        elide: Text.ElideRight
                                        color: Preferences.textMuted
                                        font.family: Preferences.appFont
                                        font.pixelSize: Preferences.sCaption
                                    }
                                    Text {
                                        objectName: "itemGone"
                                        visible: row.gone
                                        text: Words.leftCatalog
                                        color: Preferences.textMuted
                                        font.family: Preferences.appFont
                                        font.pixelSize: Preferences.sCaption
                                    }

                                    // One row of labelled fields, by the exercise's measure; it wraps only when the
                                    // column is too narrow for it.
                                    Flow {
                                        visible: row.known
                                        width: parent.width
                                        spacing: Math.round(12 * Preferences.sizeScale)

                                        Labeled {
                                            label: Words.setsLabel
                                            Box {
                                                id: setsField
                                                objectName: "itemSets"
                                                text: row.number(row.modelData.sets)
                                                onEditingFinished: row.commit()
                                            }
                                        }
                                        Labeled {
                                            visible: row.hasReps && !row.rampMode
                                            label: Words.repsLabel
                                            Row {
                                                spacing: Math.round(6 * Preferences.sizeScale)
                                                Box {
                                                    id: repsMinField
                                                    objectName: "itemRepsMin"
                                                    text: row.number(row.modelData.repsMin)
                                                    onEditingFinished: row.commit()
                                                }
                                                Text {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "–"
                                                    color: Preferences.textMuted
                                                    font.family: Preferences.appFont
                                                    font.pixelSize: Preferences.sBody
                                                }
                                                Box {
                                                    id: repsMaxField
                                                    objectName: "itemRepsMax"
                                                    text: row.number(row.modelData.repsMax)
                                                    onEditingFinished: row.commit()
                                                }
                                            }
                                        }
                                        Labeled {
                                            visible: row.hasReps && !row.rampMode
                                            label: Words.weightLabel
                                            Row {
                                                spacing: Math.round(6 * Preferences.sizeScale)
                                                Box {
                                                    id: weightField
                                                    objectName: "itemWeight"
                                                    text: row.number(row.modelData.targetWeight)
                                                    onEditingFinished: row.commit()
                                                }
                                                // One small unit label; a click switches lb and kg (the same targetUnit).
                                                Text {
                                                    objectName: "itemUnit"
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: Words.unitLabel(row.weightUnit)
                                                    color: unitMouse.containsMouse ? Preferences.textPrimary : Preferences.accentColor
                                                    font.family: Preferences.appFont
                                                    font.pixelSize: Preferences.sLabel
                                                    font.underline: unitMouse.containsMouse
                                                    Accessible.role: Accessible.Button
                                                    Accessible.name: Words.unitLabel(row.weightUnit)
                                                    MouseArea {
                                                        id: unitMouse
                                                        anchors.fill: parent
                                                        anchors.margins: -Math.round(6 * Preferences.sizeScale)
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            row.weightUnit = row.weightUnit === "kg" ? "lb" : "kg"
                                                            row.commit()
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        Labeled {
                                            visible: row.measure === "time"
                                            label: Words.timeLabel
                                            Box {
                                                id: secondsField
                                                objectName: "itemSeconds"
                                                text: row.seconds(row.modelData.targetSeconds)
                                                onEditingFinished: row.commit()
                                            }
                                        }
                                        Labeled {
                                            visible: row.measure === "distance_time"
                                            label: Words.distanceLabel
                                            Row {
                                                spacing: Math.round(6 * Preferences.sizeScale)
                                                Box {
                                                    id: distanceField
                                                    objectName: "itemDistance"
                                                    text: row.number(row.modelData.targetDistance)
                                                    onEditingFinished: row.commit()
                                                }
                                                Segmented {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    prefix: "itemDistanceUnit"
                                                    options: [{ value: "km", label: Words.unitLabel("km") }, { value: "mi", label: Words.unitLabel("mi") }, { value: "m", label: Words.unitLabel("m") }]
                                                    current: row.distUnit
                                                    onPicked: value => { row.distUnit = value; row.commit() }
                                                }
                                            }
                                        }
                                        // A time card's seconds are its target (above); a distance + time card's are optional.
                                        Labeled {
                                            visible: row.measure === "distance_time"
                                            label: Words.timeLabel
                                            Box {
                                                id: distanceSecondsField
                                                objectName: "itemDistanceSeconds"
                                                text: row.seconds(row.modelData.targetSeconds)
                                                onEditingFinished: row.commit()
                                            }
                                        }
                                        Labeled {
                                            label: Words.restLabel
                                            Box {
                                                id: restField
                                                objectName: "itemRest"
                                                text: row.seconds(row.modelData.restSeconds)
                                                onEditingFinished: row.commit()
                                            }
                                        }
                                    }

                                    // Same every set | Set by set (routine planning spec §1), for weight × reps and
                                    // reps exercises only.
                                    Segmented {
                                        visible: row.known && row.hasReps
                                        prefix: "itemRampMode"
                                        options: [{ value: "same", label: Words.sameEverySet },
                                                  { value: "ramp", label: Words.setBySet }]
                                        current: row.rampMode ? "ramp" : "same"
                                        onPicked: value => row.setRampMode(value === "ramp")
                                    }

                                    // One compact line per set: "Set 2   8 – 10  ×  155 lb". The unit is the item's;
                                    // a click on any line's unit switches the whole ramp.
                                    Column {
                                        visible: row.known && row.hasReps && row.rampMode
                                        width: parent.width
                                        spacing: Math.round(6 * Preferences.sizeScale)
                                        Repeater {
                                            id: rampRepeater
                                            model: row.rampMode ? row.rampRows : []
                                            Column {
                                                id: line
                                                required property var modelData
                                                required property int index
                                                property alias minText: rMin.text
                                                property alias maxText: rMax.text
                                                property alias weightText: rWeight.text
                                                objectName: "rampLine"
                                                spacing: Math.round(2 * Preferences.sizeScale)
                                                Row {
                                                    spacing: Math.round(6 * Preferences.sizeScale)
                                                    Text {
                                                        objectName: "rampSetLabel"
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: Math.round(52 * Preferences.sizeScale)
                                                        text: Words.setNumber(line.index + 1)
                                                        color: Preferences.textMuted
                                                        font.family: Preferences.appFont
                                                        font.pixelSize: Preferences.sLabel
                                                    }
                                                    Box {
                                                        id: rMin
                                                        objectName: "rampRepsMin"
                                                        text: row.number(line.modelData.repsMin)
                                                        onEditingFinished: row.commit()
                                                    }
                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "–"
                                                        color: Preferences.textMuted
                                                        font.family: Preferences.appFont
                                                        font.pixelSize: Preferences.sBody
                                                    }
                                                    Box {
                                                        id: rMax
                                                        objectName: "rampRepsMax"
                                                        text: row.number(line.modelData.repsMax)
                                                        onEditingFinished: row.commit()
                                                    }
                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "×"
                                                        color: Preferences.textMuted
                                                        font.family: Preferences.appFont
                                                        font.pixelSize: Preferences.sBody
                                                    }
                                                    Box {
                                                        id: rWeight
                                                        objectName: "rampWeight"
                                                        text: row.number(line.modelData.targetWeight)
                                                        onEditingFinished: row.commit()
                                                    }
                                                    Text {
                                                        objectName: "rampUnit"
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: Words.unitLabel(row.weightUnit)
                                                        color: rampUnitMouse.containsMouse ? Preferences.textPrimary : Preferences.accentColor
                                                        font.family: Preferences.appFont
                                                        font.pixelSize: Preferences.sLabel
                                                        font.underline: rampUnitMouse.containsMouse
                                                        Accessible.role: Accessible.Button
                                                        Accessible.name: Words.unitLabel(row.weightUnit)
                                                        MouseArea {
                                                            id: rampUnitMouse
                                                            anchors.fill: parent
                                                            anchors.margins: -Math.round(6 * Preferences.sizeScale)
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                row.weightUnit = row.weightUnit === "kg" ? "lb" : "kg"
                                                                row.commit()
                                                            }
                                                        }
                                                    }
                                                }
                                                Problem {
                                                    objectName: "rampLineError"
                                                    visible: row.lineProblemSet === line.index
                                                    text: row.lineProblem
                                                    font.pixelSize: Preferences.sLabel
                                                }
                                            }
                                        }
                                    }

                                    // "+ Add a note" until there is one; then the note, in its field.
                                    Text {
                                        objectName: "itemAddNote"
                                        visible: row.known && !row.hasNote
                                        text: Words.addANote
                                        color: noteMouse.containsMouse ? Preferences.textPrimary : Preferences.accentColor
                                        font.family: Preferences.appFont
                                        font.pixelSize: Preferences.sLabel
                                        Accessible.role: Accessible.Button
                                        Accessible.name: Words.addANote
                                        MouseArea {
                                            id: noteMouse
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                row.noteOpen = true
                                                noteField.forceActiveFocus()
                                            }
                                        }
                                    }
                                    InputField {
                                        id: noteField
                                        objectName: "itemNote"
                                        visible: row.known && row.hasNote
                                        width: parent.width
                                        height: Preferences.sControl
                                        font.pixelSize: Preferences.sBody
                                        maximumLength: 1100
                                        placeholderText: Words.noteLabel
                                        text: row.modelData.note || ""
                                        onEditingFinished: row.commit()
                                        // Left empty, it goes back to the link.
                                        onActiveFocusChanged: if (!activeFocus && text.length === 0) row.noteOpen = false
                                    }

                                    Problem { objectName: "itemError"; text: row.error }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- The add panel, always open ----
        ExercisePicker {
            id: picker
            visible: root.hasRoutine
            active: root.hasRoutine
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: root.panelWidth
            chosenIds: root.items.map(i => i.exerciseId)
            onChosen: exerciseId => root.addExercise(exerciseId)
        }
    }

    // A labelled field: the label as an eyebrow above it.
    component Labeled: Column {
        id: labeled
        property string label: ""
        spacing: Math.round(4 * Preferences.sizeScale)
        Eyebrow { text: labeled.label }
    }

    // A card's number or time box, at the size step.
    component Box: NumberField {
        width: Math.round(54 * Preferences.sizeScale)
        height: Preferences.sControl
        leftPadding: Math.round(6 * Preferences.sizeScale)
        rightPadding: leftPadding
        font.pixelSize: Preferences.sBody
    }
}
