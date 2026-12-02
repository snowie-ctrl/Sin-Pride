import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/forms.mjs" as Forms

// Programs (facelift spec §3): the list of program cards on the left (300px, base), the followed one with the accent
// border and an Active pill, and "+ New program" as a dashed card that asks for the name once clicked. On the right
// the open program: its name at page-title size, renamed in place (the pencil, or a click on the name), its size and
// what's next up, Duplicate, and a ⋯ menu with Follow this one and Delete; the planned days; then its routines as a
// grid of cards, each with a mosaic of its first six pictures, its name, its size and a grip to drag it. Every change
// is the service's call; the page only words what it is told (Words.saveProblem) and never opens a program again by
// itself once the service has closed one. Deleting a routine happens in its editor.
Rectangle {
    id: root
    objectName: "programsPage"

    color: Preferences.backgroundPrimary

    readonly property var current: Programs.current
    readonly property bool hasCurrent: Programs.currentId > 0
    readonly property var routines: hasCurrent && current.routines !== undefined ? current.routines : []
    readonly property string weekStart: Profile.profile.weekStart === "sun" ? "sun" : "mon"
    readonly property var weekOrder: root.weekStart === "sun" ? [6, 0, 1, 2, 3, 4, 5] : [0, 1, 2, 3, 4, 5, 6]
    // Next up is the server's to say, for the followed program only, and only GET /today carries it.
    readonly property var nextUp: {
        const t = Programs.today
        return t && t.program && t.nextUp && t.program.id === Programs.currentId ? t.nextUp : null
    }
    readonly property int nextUpId: root.nextUp ? root.nextUp.routineId : 0
    // Routine planning spec §2: a program is In rotation or On set days. Days are [{weekday, routineId}]; in
    // rotation only the weekdays count.
    readonly property bool onSetDays: root.hasCurrent && root.current.schedule === "days"
    readonly property var currentDays: root.hasCurrent && root.current.days !== undefined ? root.current.days : []
    // Today's answer for the followed program, when it is this one: its own routine today, or the next day's.
    readonly property var todayOfThis: {
        const t = Programs.today
        return t && t.program && t.program.id === Programs.currentId ? t : null
    }

    property string problem: ""
    property string notice: ""
    // Set while a write this page asked for is out, so only its answer clears the matching field.
    property bool creatingProgram: false
    property bool addingRoutine: false
    // True while a dashed card has turned into its name field.
    property bool namingProgram: false
    property bool namingRoutine: false
    // Opening another program closes a half-typed routine name, which belongs to the program it was started in.
    readonly property int openId: Programs.currentId
    onOpenIdChanged: root.stopNamingRoutine()
    // The title last sent as a rename; Enter and then leaving the field both finish editing, and must send once.
    property string sentTitle: ""
    // True until the page has opened a program on its own, which it does once, when first shown.
    property bool autoOpen: true
    // The routine whose card gets the focus back after a move rebuilt the cards, so Alt+arrows can be pressed again.
    property int refocusId: 0

    // The drag of a grip: which card, how far the pointer has moved, and the place it would land in.
    property int dragFrom: -1
    property real dragDX: 0
    property real dragDY: 0
    property int dragTarget: -1

    // ---- The layout (facelift spec §1, §3) ----
    readonly property real margin: Preferences.sGapL * 2
    readonly property int padTop: Math.round(Preferences.sGapL * 1.5)
    readonly property real contentWidth: Math.min(width - 2 * margin, Preferences.sMaxContent)
    readonly property int listWidth: Math.round(300 * Preferences.sizeScale)
    readonly property int columnGap: Math.round(40 * Preferences.sizeScale)
    readonly property real detailWidth: contentWidth - listWidth - columnGap
    // Two routine cards across on the laptop, three on the 27" (the size step is on there).
    readonly property int routineColumns: Preferences.sizeScale > 1 ? 3 : 2
    readonly property real routineCardWidth: (detailWidth - (routineColumns - 1) * Preferences.sGapM) / routineColumns
    readonly property int mosaicGap: Math.max(1, Math.round(2 * Preferences.sizeScale))
    readonly property real mosaicCell: (routineCardWidth - 2 - 2 * mosaicGap) / 3
    readonly property int mosaicCellHeight: Math.round(mosaicCell * 2 / 3)
    readonly property int cardPad: Math.round(14 * Preferences.sizeScale)

    // The weekdays of a days list ([{weekday, routineId}]), in the person's week order: "Mon, Tue, Thu, Fri".
    function daysText(days) {
        const weekdays = days.map(d => d.weekday)
        return root.weekOrder.filter(d => weekdays.indexOf(d) >= 0).map(Words.weekdayShort).join(", ")
    }

    function rowSubtitle(row) {
        const days = daysText(row.days || [])
        return Words.routineCount(row.routineCount) + (days.length > 0 ? " · " + days : "")
    }

    // A routine's days on set days, in week order: "Mon · Thu".
    function routineDaysText(routineId) {
        return root.weekOrder.filter(d => root.currentDays.some(x => x.weekday === d && x.routineId === routineId))
                             .map(Words.weekdayShort).join(" · ")
    }

    // The weekday (0 = Monday) of a YYYY-MM-DD date.
    function weekdayOf(iso) {
        const [y, m, d] = String(iso).split("-").map(Number)
        return (new Date(Date.UTC(y, m - 1, d)).getUTCDay() + 6) % 7
    }

    // The heading's line: its routines and next up in rotation; on set days, today's routine or the next day's.
    function summaryText() {
        if (!root.onSetDays)
            return Words.routinesInRotation(root.routines.length)
                   + (root.nextUp ? " · " + Words.nextUpRoutine(root.nextUp.title) : "")
        const t = root.todayOfThis
        let tail = ""
        if (t && t.today)
            tail = " · " + Words.todayRoutine(t.today.title)
        else if (t && t.nextUp && t.plannedDay)
            tail = " · " + Words.dayRoutine(root.weekdayOf(t.plannedDay), t.nextUp.title)
        return Words.routinesOnSetDays(root.routines.length) + tail
    }

    function setTotal(routine) {
        return (routine.items || []).reduce((n, item) => n + (item.sets || 0), 0)
    }

    // An item's first picture, once the catalog knows it; the revisions make the binding ask again when it does.
    function pictureOf(item) {
        if (!item || ExerciseStore.revision < 0 || Catalog.own === undefined)
            return ""
        const pictures = Catalog.exercise(item.exerciseId).pictures
        return pictures && pictures.length > 0 ? pictures[0] : ""
    }

    function tryAutoOpen() {
        if (!root.autoOpen)
            return
        if (root.hasCurrent) {
            root.autoOpen = false
            return
        }
        const list = Programs.programs
        if (list.length === 0)
            return
        root.autoOpen = false
        const active = list.find(p => p.active)
        Programs.open((active || list[0]).id)
    }

    function renameProgram(text) {
        if (!root.hasCurrent)
            return
        const title = text.trim()
        if (title === root.current.title || (root.sentTitle.length > 0 && title === root.sentTitle))
            return
        const bad = Forms.titleProblem(title)
        if (bad.length > 0) {
            root.problem = bad
            titleField.text = root.current.title
            return
        }
        root.problem = ""
        root.sentTitle = title
        Programs.rename(Programs.currentId, title)
    }

    function startNamingProgram() {
        root.namingProgram = true
        newProgramField.forceActiveFocus()
    }

    function stopNamingProgram() {
        root.namingProgram = false
        newProgramField.text = ""
        root.problem = ""
    }

    function createProgram() {
        const bad = Forms.titleProblem(newProgramField.text)
        root.problem = bad
        if (bad.length > 0)
            return
        root.creatingProgram = true
        Programs.create(newProgramField.text.trim())
    }

    function startNamingRoutine() {
        root.namingRoutine = true
        newRoutineField.forceActiveFocus()
    }

    function stopNamingRoutine() {
        root.namingRoutine = false
        newRoutineField.text = ""
        root.problem = ""
    }

    function createRoutine() {
        const bad = Forms.titleProblem(newRoutineField.text)
        root.problem = bad
        if (bad.length > 0)
            return
        root.addingRoutine = true
        Programs.addRoutine(Programs.currentId, newRoutineField.text.trim())
    }

    function openRoutine(id) {
        Programs.openRoutine(id)
        Nav.navigateTo("routine-page")
    }

    // Sends the whole new order, or nothing when the routine stays where it was.
    function moveRoutine(from, to) {
        const ids = root.routines.map(r => r.id)
        const place = Math.max(0, Math.min(ids.length - 1, to))
        if (from < 0 || from >= ids.length || place === from)
            return
        root.refocusId = ids[from]
        ids.splice(place, 0, ids.splice(from, 1)[0])
        Programs.reorderRoutines(Programs.currentId, ids)
    }

    // A loss on another device may have been met in the editor, whose Back brought this page into being after the
    // signal was gone; the service keeps it until a page has said so.
    function takeGoneNotice() {
        if (Programs.goneNotice.length === 0)
            return
        root.notice = Words.goneElsewhere
        Programs.clearGoneNotice()
    }

    Component.onCompleted: {
        root.takeGoneNotice()
        Programs.loadList()
        root.tryAutoOpen()
    }

    Connections {
        target: Programs
        function onProgramsChanged() { root.tryAutoOpen() }
        function onGoneNoticeChanged() { root.takeGoneNotice() }
        function onSaved(what) {
            root.problem = ""
            root.notice = ""
            root.sentTitle = ""
            if (what === "program" && root.creatingProgram) {
                newProgramField.text = ""
                root.namingProgram = false
            }
            if (what === "routine" && root.addingRoutine) {
                newRoutineField.text = ""
                root.namingRoutine = false
            }
            root.creatingProgram = false
            root.addingRoutine = false
        }
        function onFailed(what, code, field) {
            root.problem = Words.saveProblem(code, field)
            root.sentTitle = ""
            root.refocusId = 0
            root.creatingProgram = false
            root.addingRoutine = false
            // The typed title is put back only when the server refused that title; for anything else (the server out
            // of reach, another field) the form keeps what was typed (spec §8).
            if (what === "program" && code === "invalid" && field === "title" && root.hasCurrent)
                titleField.text = root.current.title
        }
        function onGone() {
            root.notice = Words.goneElsewhere
            root.problem = ""
            root.sentTitle = ""
            root.refocusId = 0
            root.creatingProgram = false
            root.addingRoutine = false
            root.namingRoutine = false
        }
    }

    ConfirmDialog {
        id: confirmProgram
        property int programId: 0
        yesText: Words.deleteWord
        onAccepted: Programs.remove(programId)
    }

    // ---- The program list ----
    Flickable {
        id: listFlick
        objectName: "programsList"
        x: (root.width - root.contentWidth) / 2
        width: root.listWidth
        height: root.height
        contentWidth: width
        contentHeight: listColumn.implicitHeight + 2 * root.padTop
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: listColumn
            y: root.padTop
            width: listFlick.width
            spacing: Preferences.sGapS

            Eyebrow {
                text: Words.programsTitle
                bottomPadding: Preferences.sGapS
            }

            Text {
                objectName: "programsEmpty"
                // A list that could not be fetched is not an empty one (spec §8): it gets its own note below.
                visible: Programs.programs.length === 0 && !Programs.listLoading && Programs.listError.length === 0
                width: parent.width
                text: Words.programsEmpty
                wrapMode: Text.WordWrap
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }

            Text {
                objectName: "programsListError"
                visible: Programs.programs.length === 0 && !Programs.listLoading && Programs.listError.length > 0
                width: parent.width
                text: Programs.listError.length > 0 ? Words.failure(Programs.listError) : ""
                wrapMode: Text.WordWrap
                color: Preferences.dangerColor
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }
            ActionButton {
                objectName: "programsListRetry"
                visible: Programs.programs.length === 0 && !Programs.listLoading && Programs.listError.length > 0
                text: Words.tryAgain
                onClicked: Programs.loadList()
            }

            Repeater {
                model: Programs.programs
                Rectangle {
                    id: programRow
                    required property var modelData
                    readonly property bool open: Programs.currentId === modelData.id
                    readonly property bool followed: modelData.active === true
                    objectName: "programRow"
                    width: listColumn.width
                    height: rowBody.implicitHeight + 2 * Preferences.sGapM
                    radius: Preferences.sRadius
                    color: programRow.open ? Preferences.accentSubtle
                                           : (rowMouse.containsMouse ? Preferences.backgroundTertiary : Preferences.backgroundSecondary)
                    border.width: 1
                    border.color: programRow.followed ? Preferences.accentColor : Preferences.borderColor
                    transform: Translate {
                        y: rowMouse.containsMouse ? -Math.round(2 * Preferences.sizeScale) : 0
                        Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    }

                    MouseArea {
                        id: rowMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Programs.open(programRow.modelData.id)
                    }

                    Column {
                        id: rowBody
                        x: Preferences.sGapM
                        y: Preferences.sGapM
                        width: programRow.width - 2 * Preferences.sGapM - (badge.visible ? badge.width + Preferences.sGapS : 0)
                        spacing: Math.round(4 * Preferences.sizeScale)
                        Text {
                            objectName: "programRowTitle"
                            width: parent.width
                            text: programRow.modelData.title
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            color: Preferences.textPrimary
                            font.family: Preferences.headingFont
                            font.pixelSize: Preferences.sHeading
                        }
                        Text {
                            objectName: "programRowSubtitle"
                            width: parent.width
                            text: root.rowSubtitle(programRow.modelData)
                            wrapMode: Text.WordWrap
                            color: Preferences.textMuted
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.sLabel
                        }
                    }

                    Pill {
                        id: badge
                        objectName: "programRowActive"
                        visible: programRow.followed
                        anchors { right: parent.right; rightMargin: Preferences.sGapM; top: parent.top; topMargin: Preferences.sGapM }
                        text: Words.activeBadge
                    }
                }
            }

            Item { width: 1; height: Preferences.sGapS }

            DashedCard {
                objectName: "newProgramCard"
                visible: !root.namingProgram
                width: listColumn.width
                height: Math.round(56 * Preferences.sizeScale)
                text: Words.newProgram
                onClicked: root.startNamingProgram()
            }

            // The dashed card asks for the name once clicked (spec §3 Programs).
            Column {
                visible: root.namingProgram
                width: listColumn.width
                spacing: Preferences.sGapS
                InputField {
                    id: newProgramField
                    objectName: "newProgramField"
                    placeholderText: Words.programName
                    maximumLength: 120
                    onAccepted: root.createProgram()
                    Keys.onEscapePressed: root.stopNamingProgram()
                }
                Row {
                    spacing: Preferences.sGapS
                    ActionButton {
                        objectName: "newProgramButton"
                        text: Words.create
                        onClicked: root.createProgram()
                    }
                    ActionButton {
                        objectName: "newProgramCancel"
                        text: Words.cancel
                        onClicked: root.stopNamingProgram()
                    }
                }
            }
        }
    }

    // ---- The open program ----
    Flickable {
        id: flick
        objectName: "programsDetail"
        x: listFlick.x + root.listWidth + root.columnGap
        width: root.detailWidth
        height: root.height
        contentWidth: width
        contentHeight: body.implicitHeight + 2 * root.padTop
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        Column {
            id: body
            y: root.padTop
            width: flick.width
            spacing: Preferences.sGapM

            // Notice and refusals sit above the program, so they show when there is none open.
            Text {
                objectName: "programsNotice"
                visible: root.notice.length > 0
                width: parent.width
                text: root.notice
                wrapMode: Text.WordWrap
                color: Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }
            Problem { objectName: "programsError"; text: root.problem }

            Column {
                id: program
                visible: root.hasCurrent
                width: parent.width
                spacing: Preferences.sGapL

                // ---- The heading: the name (renamed in place), its size and next up, Duplicate and the ⋯ menu ----
                Item {
                    id: heading
                    width: parent.width
                    height: Math.max(headingText.implicitHeight, actions.implicitHeight)

                    Column {
                        id: headingText
                        anchors { left: parent.left; right: actions.left; rightMargin: Preferences.sGapM }
                        spacing: Preferences.sGapS

                        Row {
                            spacing: Preferences.sGapS
                            // The name is its own field, styled as the page's title; a click or the pencil edits it
                            // where it stands.
                            TextField {
                                id: titleField
                                objectName: "programTitleField"
                                width: Math.min(headingText.width - renameButton.width - parent.spacing,
                                                Math.max(Math.round(120 * Preferences.sizeScale),
                                                         contentWidth + leftPadding + rightPadding + 4))
                                maximumLength: 120
                                color: Preferences.textPrimary
                                selectByMouse: true
                                font.family: Preferences.headingFont
                                font.pixelSize: Preferences.sTitle
                                leftPadding: Preferences.sGapS
                                rightPadding: Preferences.sGapS
                                topPadding: 0
                                bottomPadding: 0
                                background: Rectangle {
                                    radius: Preferences.sControlRadius
                                    color: titleField.activeFocus ? Preferences.backgroundTertiary : "transparent"
                                    border.width: titleField.activeFocus ? 1 : 0
                                    border.color: Preferences.accentColor
                                }
                                onAccepted: root.renameProgram(text)
                                onEditingFinished: root.renameProgram(text)
                            }
                            IconButton {
                                id: renameButton
                                objectName: "programRename"
                                anchors.verticalCenter: titleField.verticalCenter
                                icon: "qrc:/images/pencil.svg"
                                tip: Words.rename
                                onClicked: {
                                    titleField.forceActiveFocus()
                                    titleField.selectAll()
                                }
                            }
                        }
                        // A Binding, not a `text:` binding: putting the saved title back by assignment (a refused rename)
                        // would destroy a plain binding, and the field would then stop following the open program.
                        Binding {
                            target: titleField
                            property: "text"
                            value: root.hasCurrent ? (root.current.title || "") : ""
                        }

                        Text {
                            objectName: "programSummary"
                            width: parent.width
                            wrapMode: Text.WordWrap
                            text: root.summaryText()
                            color: Preferences.textSecondary
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.sHeading
                        }
                    }

                    Row {
                        id: actions
                        anchors { right: parent.right; top: parent.top; topMargin: Preferences.sGapS }
                        spacing: Preferences.sGapS
                        ActionButton {
                            objectName: "programDuplicate"
                            anchors.verticalCenter: parent.verticalCenter
                            text: Words.duplicate
                            onClicked: Programs.duplicate(Programs.currentId)
                        }
                        MoreMenu {
                            objectName: "programMore"
                            anchors.verticalCenter: parent.verticalCenter
                            tip: Words.more
                            items: (root.hasCurrent && root.current.active !== true
                                    ? [{ name: "programActivate", text: Words.followThis, danger: false }] : [])
                                   .concat([{ name: "programDelete", text: Words.deleteWord, danger: true }])
                            onPicked: name => {
                                if (name === "programActivate") {
                                    Programs.activate(Programs.currentId)
                                } else if (name === "programDelete") {
                                    confirmProgram.programId = Programs.currentId
                                    confirmProgram.text = Words.deleteProgramQuestion(root.current.title)
                                    confirmProgram.open()
                                }
                            }
                        }
                    }
                }

                // ---- How the program runs: In rotation | On set days, then its days ----
                Column {
                    width: parent.width
                    spacing: Preferences.sGapS
                    Segmented {
                        prefix: "schedule"
                        options: [{ value: "rotation", label: Words.inRotation }, { value: "days", label: Words.onSetDays }]
                        current: root.onSetDays ? "days" : "rotation"
                        onPicked: value => Programs.setSchedule(Programs.currentId, value, null)
                    }
                    Item { width: 1; height: Preferences.sGapS }
                    Eyebrow { text: Words.plannedDays }
                    DayChips {
                        visible: !root.onSetDays
                        chipWidth: Math.round(52 * Preferences.sizeScale)
                        chipHeight: Math.round(36 * Preferences.sizeScale)
                        days: root.currentDays.map(d => d.weekday)
                        weekStart: root.weekStart
                        onChanged: days => Programs.setDays(Programs.currentId, days)
                    }
                    DaySlots {
                        visible: root.onSetDays
                        width: Math.min(parent.width, Math.round(7 * 110 * Preferences.sizeScale))
                        days: root.currentDays.filter(d => d.routineId)
                        routines: root.routines.map(r => ({ id: r.id, title: r.title }))
                        weekStart: root.weekStart
                        onChanged: days => Programs.setSchedule(Programs.currentId, "days", days)
                    }
                    Text {
                        objectName: "daysHint"
                        width: parent.width
                        text: root.onSetDays ? Words.setDaysHint : Words.plannedDaysHint
                        wrapMode: Text.WordWrap
                        color: Preferences.textMuted
                        font.family: Preferences.appFont
                        font.pixelSize: Preferences.sLabel
                    }
                }

                // ---- Routines, in rotation ----
                Column {
                    width: parent.width
                    spacing: Preferences.sGapS
                    Eyebrow {
                        objectName: "routinesHeading"
                        text: root.onSetDays ? Words.routinesByDay : Words.routinesTitle
                    }

                    Text {
                        objectName: "routinesEmpty"
                        visible: root.routines.length === 0
                        width: parent.width
                        text: Words.noRoutines
                        wrapMode: Text.WordWrap
                        color: Preferences.textMuted
                        font.family: Preferences.appFont
                        font.pixelSize: Preferences.sBody
                    }

                    Grid {
                        id: routineGrid
                        objectName: "routineGrid"
                        width: parent.width
                        columns: root.routineColumns
                        columnSpacing: Preferences.sGapM
                        rowSpacing: Preferences.sGapM

                        Repeater {
                            model: root.routines
                            Rectangle {
                                id: card
                                required property var modelData
                                required property int index
                                readonly property var items: card.modelData.items || []
                                readonly property bool dragging: root.dragFrom === card.index
                                readonly property bool dropHere: root.dragFrom >= 0 && !card.dragging && root.dragTarget === card.index
                                readonly property bool isNext: !root.onSetDays && card.modelData.id === root.nextUpId
                                objectName: "routineRow"
                                width: root.routineCardWidth
                                height: 2 + mosaic.height + bodyBox.height
                                z: card.dragging ? 10 : 0
                                radius: Preferences.sRadius
                                color: Preferences.backgroundSecondary
                                border.width: card.dropHere ? 2 : 1
                                // The next-up routine, the focused one, and the one a drag is over have the accent.
                                border.color: card.isNext || card.activeFocus || card.dragging || card.dropHere
                                              ? Preferences.accentColor
                                              : (open.containsMouse ? Preferences.textMuted : Preferences.borderColor)
                                activeFocusOnTab: true
                                transform: [
                                    Translate {
                                        x: card.dragging ? root.dragDX : 0
                                        y: card.dragging ? root.dragDY : 0
                                    },
                                    Translate {
                                        y: open.containsMouse && root.dragFrom < 0 ? -Math.round(2 * Preferences.sizeScale) : 0
                                        Behavior on y { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                    }
                                ]

                                Component.onCompleted: {
                                    if (root.refocusId === card.modelData.id) {
                                        root.refocusId = 0
                                        card.forceActiveFocus()
                                    }
                                }

                                Keys.onPressed: event => {
                                    if (event.modifiers & Qt.AltModifier) {
                                        if (event.key === Qt.Key_Up || event.key === Qt.Key_Left) {
                                            root.moveRoutine(card.index, card.index - 1)
                                            event.accepted = true
                                        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Right) {
                                            root.moveRoutine(card.index, card.index + 1)
                                            event.accepted = true
                                        }
                                        return
                                    }
                                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        root.openRoutine(card.modelData.id)
                                        event.accepted = true
                                    }
                                }

                                // A click anywhere on the card opens the routine in its editor.
                                MouseArea {
                                    id: open
                                    objectName: "routineEdit"
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.openRoutine(card.modelData.id)
                                }

                                // The first six exercises' pictures, three across and two down.
                                Grid {
                                    id: mosaic
                                    x: 1
                                    y: 1
                                    columns: 3
                                    spacing: root.mosaicGap
                                    Repeater {
                                        model: 6
                                        Item {
                                            id: cell
                                            required property int index
                                            objectName: "routineMosaicCell"
                                            width: root.mosaicCell
                                            height: root.mosaicCellHeight
                                            PictureFrame {
                                                objectName: "routineMosaicPicture"
                                                anchors.fill: parent
                                                visible: cell.index < card.items.length
                                                radius: 0
                                                name: cell.index < card.items.length ? root.pictureOf(card.items[cell.index]) : ""
                                            }
                                            Rectangle {
                                                anchors.fill: parent
                                                visible: cell.index >= card.items.length
                                                color: Preferences.surfaceArt
                                                opacity: 0.5
                                            }
                                        }
                                    }
                                }

                                Item {
                                    id: bodyBox
                                    anchors { left: parent.left; right: parent.right; top: mosaic.bottom }
                                    height: Math.max(names.implicitHeight, side.implicitHeight) + 2 * root.cardPad

                                    Column {
                                        id: names
                                        x: root.cardPad
                                        y: root.cardPad
                                        width: bodyBox.width - 2 * root.cardPad - side.width - Preferences.sGapS
                                        spacing: Math.round(4 * Preferences.sizeScale)
                                        Text {
                                            objectName: "routineTitle"
                                            width: parent.width
                                            text: card.modelData.title
                                            wrapMode: Text.WordWrap
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                            color: Preferences.textPrimary
                                            font.family: Preferences.headingFont
                                            font.pixelSize: Preferences.sCardTitle
                                        }
                                        Text {
                                            objectName: "routineSummary"
                                            width: parent.width
                                            text: Words.routineSummary(card.items.length, root.setTotal(card.modelData))
                                            color: Preferences.textMuted
                                            font.family: Preferences.appFont
                                            font.pixelSize: Preferences.sLabel
                                        }
                                    }

                                    Row {
                                        id: side
                                        anchors { right: parent.right; rightMargin: root.cardPad; verticalCenter: parent.verticalCenter }
                                        spacing: Preferences.sGapS
                                        Pill {
                                            objectName: "routineDays"
                                            visible: root.onSetDays && text.length > 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.onSetDays ? root.routineDaysText(card.modelData.id) : ""
                                        }
                                        Pill {
                                            objectName: "routineNextUp"
                                            visible: card.isNext
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: Words.nextUp
                                        }
                                        MouseArea {
                                            id: grip
                                            objectName: "routineGrip"
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Math.round(32 * Preferences.sizeScale)
                                            height: width
                                            cursorShape: Qt.SizeAllCursor
                                            preventStealing: true
                                            property real startX: 0
                                            property real startY: 0

                                            function pointer(mouse) { return grip.mapToItem(routineGrid, mouse.x, mouse.y) }

                                            onPressed: mouse => {
                                                card.forceActiveFocus()
                                                const p = grip.pointer(mouse)
                                                grip.startX = p.x
                                                grip.startY = p.y
                                                root.dragDX = 0
                                                root.dragDY = 0
                                                root.dragTarget = card.index
                                                root.dragFrom = card.index
                                            }
                                            onPositionChanged: mouse => {
                                                if (!grip.pressed)
                                                    return
                                                const p = grip.pointer(mouse)
                                                root.dragDX = p.x - grip.startX
                                                root.dragDY = p.y - grip.startY
                                                // The cell under the middle of the dragged card is where it would land.
                                                const cx = card.x + card.width / 2 + root.dragDX
                                                const cy = card.y + card.height / 2 + root.dragDY
                                                const stepX = root.routineCardWidth + routineGrid.columnSpacing
                                                const stepY = card.height + routineGrid.rowSpacing
                                                const col = Math.max(0, Math.min(root.routineColumns - 1, Math.floor(cx / stepX)))
                                                const line = Math.max(0, Math.floor(cy / stepY))
                                                root.dragTarget = Math.max(0, Math.min(root.routines.length - 1,
                                                                                       line * root.routineColumns + col))
                                            }
                                            onReleased: {
                                                const from = root.dragFrom
                                                const to = root.dragTarget
                                                root.dragFrom = -1
                                                root.dragDX = 0
                                                root.dragDY = 0
                                                root.dragTarget = -1
                                                root.moveRoutine(from, to)
                                            }
                                            onCanceled: {
                                                root.dragFrom = -1
                                                root.dragDX = 0
                                                root.dragDY = 0
                                                root.dragTarget = -1
                                            }

                                            TintedIcon {
                                                anchors.centerIn: parent
                                                source: "qrc:/images/grip.svg"
                                                size: Math.round(20 * Preferences.sizeScale)
                                                color: Preferences.textMuted
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // "+ Add routine": a dashed card at the end of the grid that asks for the name once clicked.
                        Item {
                            objectName: "routineAddCell"
                            width: root.routineCardWidth
                            height: Math.max(Math.round(160 * Preferences.sizeScale),
                                             2 + 2 * root.mosaicCellHeight + root.mosaicGap + Math.round(80 * Preferences.sizeScale))

                            DashedCard {
                                objectName: "newRoutineCard"
                                anchors.fill: parent
                                visible: !root.namingRoutine
                                text: Words.addRoutine
                                onClicked: root.startNamingRoutine()
                            }

                            Rectangle {
                                anchors.fill: parent
                                visible: root.namingRoutine
                                radius: Preferences.sRadius
                                color: Preferences.backgroundSecondary
                                border.width: 1
                                border.color: Preferences.accentColor

                                Column {
                                    anchors.centerIn: parent
                                    width: parent.width - 2 * Preferences.sGapM
                                    spacing: Preferences.sGapS
                                    InputField {
                                        id: newRoutineField
                                        objectName: "newRoutineField"
                                        placeholderText: Words.routineName
                                        maximumLength: 120
                                        onAccepted: root.createRoutine()
                                        Keys.onEscapePressed: root.stopNamingRoutine()
                                    }
                                    Row {
                                        spacing: Preferences.sGapS
                                        ActionButton {
                                            objectName: "newRoutineButton"
                                            text: Words.create
                                            onClicked: root.createRoutine()
                                        }
                                        ActionButton {
                                            objectName: "newRoutineCancel"
                                            text: Words.cancel
                                            onClicked: root.stopNamingRoutine()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
