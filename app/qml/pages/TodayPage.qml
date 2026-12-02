import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/units.mjs" as Units
import "../logic/logbook.mjs" as Log

// Today (facelift spec §3, layout B "Throne + side"). The main column holds Next up: its name at page-title size, when
// it is planned and how big it is, then one wide card per exercise with its picture on the left and its target, last
// time and open suggestion on the right (a gold chip with Take it and Not yet, or a stall's tip with Noted). One
// column of cards, two once the main column is wider than 1100px (base). The side column stays in view while the
// cards scroll: Log this workout, the week as a list, and the recent crowns. Each visit asks the server again.
Rectangle {
    id: root
    objectName: "todayPage"

    color: Preferences.backgroundPrimary

    readonly property var today: Programs.today
    readonly property bool hasToday: today !== undefined && today.week !== undefined
    readonly property var program: hasToday ? today.program : null
    readonly property var nextUp: hasToday ? today.nextUp : null
    // Routine planning spec §2: on set days a date with no routine is a rest day; the throne gives way to the rest card.
    readonly property bool restDay: hasToday && today.restDay === true
    readonly property string schedule: hasToday && today.schedule ? today.schedule : "rotation"
    // Set while this page's own "empty program" is being made, so only that save moves the person on.
    property bool makingEmpty: false
    // A line above the heading: "Earned it" after a step-up is taken, a refusal, or a change made elsewhere.
    property string notice: ""
    // Gold is for crowns and suggestions only (spec §7): the "Earned it" line is gold, a refusal or a change made
    // elsewhere is not.
    property bool noticeEarned: false
    // The suggestion being decided, with its exercise's name, for the words once the answer comes.
    property var deciding: ({})
    // True from a decision's request to its answer, so a second tap cannot post the same suggestion twice (the second
    // would be refused as already settled, and its words would sit over the true "Earned it").
    property bool pending: false

    // ---- The layout (facelift spec §1, §3) ----
    readonly property real margin: Preferences.sGapL * 2
    readonly property int padTop: Math.round(Preferences.sGapL * 1.5)
    readonly property real contentWidth: Math.min(width - 2 * margin, Preferences.sMaxContent)
    // The side column shows once there is an answer: the week is there with or without a program.
    readonly property bool showSide: root.hasToday
    readonly property int sideWidth: Math.round(360 * Preferences.sizeScale)
    readonly property int columnGap: Math.round(40 * Preferences.sizeScale)
    readonly property real mainWidth: showSide ? contentWidth - sideWidth - columnGap : contentWidth
    readonly property int cardColumns: mainWidth > Math.round(1100 * Preferences.sizeScale) ? 2 : 1
    readonly property real cardWidth: (mainWidth - (cardColumns - 1) * Preferences.sGapM) / cardColumns
    readonly property int picWidth: Math.round(220 * Preferences.sizeScale)
    readonly property int picHeight: Math.round(picWidth * 2 / 3)
    readonly property int cardPad: Math.round(18 * Preferences.sizeScale)
    // The heading counts every item next up holds, drawn or not.
    readonly property var allItems: root.nextUp ? (root.nextUp.items || []) : []
    readonly property int setTotal: root.allItems.reduce((n, item) => n + (item.sets || 0), 0)

    function decide(suggestion, exercise, take, item) {
        if (root.pending)
            return
        root.pending = true
        root.notice = ""
        root.noticeEarned = false
        const name = exercise.name || Words.unknownExercise
        root.deciding = { id: suggestion.id, name: name, earned: Log.earned(name, suggestion, item) }
        if (take)
            Progress.accept(suggestion.id)
        else
            Progress.dismiss(suggestion.id)
    }

    // The weekday (0 = Monday) of a YYYY-MM-DD date.
    function weekdayOf(iso) {
        const [y, m, d] = String(iso).split("-").map(Number)
        return (new Date(Date.UTC(y, m - 1, d)).getUTCDay() + 6) % 7
    }

    // A target line: a ramp's "135 → 155 → 175 lb · 10–12 / 8–10 / 6–8", or the plain one.
    function targetText(item, measure) {
        return Units.hasRamp(item) ? Words.rampTarget(item) : Units.target(item, measure)
    }

    // A workout with no routine behind it, or the next up one when there is one (spec §6: any routine, or a free workout).
    function logFree() {
        Workouts.startNew(root.nextUp ? root.nextUp.routineId : 0)
        Nav.navigateTo("log-page")
    }

    // A loss on another device may have been met elsewhere while Today was not on screen; the service keeps it until
    // a page has said so (milestone 1's carried item: Today says so too, not only Programs).
    function takeGoneNotice() {
        if (Programs.goneNotice.length === 0)
            return
        root.notice = Words.goneElsewhere
        root.noticeEarned = false
        Programs.clearGoneNotice()
    }

    // An exercise the catalog does not know, or has taken out, is named when it can be and marked as gone.
    // The catalog can arrive after Today does, and an own exercise can change, so the lookup reads their revisions
    // to run again when either does. The rows wait for the catalog's first answer, so none is drawn nameless.
    function exerciseOf(item) {
        return ExerciseStore.revision >= 0 && Catalog.own !== undefined ? Catalog.exercise(item.exerciseId) : ({})
    }
    function isGone(exercise) { return exercise.id === undefined || exercise.removed === true }

    // Each visit asks again, so the week and next up are fresh. A visit after a failed first fetch, or after a start
    // with no server (where none was made), asks again too, so Today never stays blank. A visit that finds nothing
    // held, nothing failed and the server in reach is waiting for signing in's own fetch, so it does not ask twice.
    Component.onCompleted: {
        root.takeGoneNotice()
        if (!Programs.todayLoading && (root.hasToday || Programs.todayError.length > 0 || Session.offline))
            Programs.loadToday()
    }

    Connections {
        target: Programs
        function onGoneNoticeChanged() { root.takeGoneNotice() }
        function onSaved(what) {
            if (what === "program" && root.makingEmpty) {
                root.makingEmpty = false
                Nav.navigateTo("programs-page")
            }
        }
        function onFailed(what) {
            if (what === "program")
                root.makingEmpty = false
        }
    }

    Connections {
        target: Progress
        function onDecided(id, what) {
            root.pending = false
            if (id === root.deciding.id && what === "accepted") {
                root.notice = root.deciding.earned
                root.noticeEarned = true
            }
        }
        function onFailed(what, code, field) {
            if (what === "accept" || what === "dismiss") {
                root.pending = false
                root.notice = Words.saveProblem(code, field)
                root.noticeEarned = false
            }
        }
    }

    // ---- The main column ----
    Flickable {
        id: flick
        objectName: "todayMain"
        x: (root.width - root.contentWidth) / 2
        width: root.mainWidth
        height: root.height
        contentWidth: width
        contentHeight: column.implicitHeight + 2 * root.padTop
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        Column {
            id: column
            y: root.padTop
            width: flick.width
            spacing: Preferences.sGapL

            Text {
                objectName: "todayNotice"
                visible: text.length > 0
                width: parent.width
                text: root.notice
                wrapMode: Text.WordWrap
                color: root.noticeEarned ? Preferences.goldColor : Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }

            Text {
                objectName: "todayLoading"
                visible: Programs.todayLoading && !root.hasToday
                text: Words.todayLoadingText
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }

            Panel {
                objectName: "todayUnavailable"
                // No answer and nothing on its way (a failed ask, or an offline start where none was made).
                visible: !root.hasToday && (!Programs.todayLoading || Session.offline)
                Text {
                    width: parent.width
                    text: Words.todayUnavailable
                    wrapMode: Text.WordWrap
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sBody
                }
                ActionButton { objectName: "todayRetry"; text: Words.tryAgain; onClicked: Programs.loadToday() }
            }

            // No program at all: two large choices side by side, and a free workout as a quiet button beneath.
            Panel {
                objectName: "noProgramCard"
                visible: root.hasToday && root.program === null && Programs.programs.length === 0
                Text {
                    width: parent.width
                    text: Words.noProgram
                    wrapMode: Text.WordWrap
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sBody
                }
                Row {
                    id: choices
                    width: parent.width
                    spacing: Preferences.sGapM
                    Choice {
                        objectName: "todayShowIntro"
                        width: (choices.width - choices.spacing) / 2
                        lead: true
                        crown: true
                        icon: "qrc:/images/crown.svg"
                        text: Words.showIntro
                        onClicked: Nav.navigateTo("intro-page")
                    }
                    Choice {
                        objectName: "todayEmptyProgram"
                        width: (choices.width - choices.spacing) / 2
                        icon: "qrc:/images/plus.svg"
                        text: Words.startEmptyProgram
                        onClicked: {
                            root.makingEmpty = true
                            Programs.create(Words.myProgram)
                        }
                    }
                }
                ActionButton {
                    objectName: "todayLogFree"
                    text: Words.logAWorkout
                    onClicked: root.logFree()
                }
            }

            Panel {
                objectName: "pickProgramCard"
                visible: root.hasToday && root.program === null && Programs.programs.length > 0
                Text {
                    width: parent.width
                    text: Words.pickProgram
                    wrapMode: Text.WordWrap
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sBody
                }
                Row {
                    spacing: Preferences.sGapS
                    ActionButton {
                        objectName: "todayPickProgram"
                        primary: true
                        text: Words.openPrograms
                        onClicked: Nav.navigateTo("programs-page")
                    }
                    ActionButton {
                        objectName: "todayLogFree"
                        text: Words.logAWorkout
                        onClicked: root.logFree()
                    }
                }
            }

            Panel {
                objectName: "noRoutinesCard"
                visible: root.hasToday && root.program !== null && root.nextUp === null && !root.restDay
                         && root.schedule !== "days"
                Text {
                    width: parent.width
                    text: root.program ? Words.noRoutinesYet(root.program.title) : ""
                    wrapMode: Text.WordWrap
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sBody
                }
                Row {
                    spacing: Preferences.sGapS
                    ActionButton {
                        objectName: "todayOpenPrograms"
                        primary: true
                        text: Words.openPrograms
                        onClicked: {
                            Programs.open(root.program.id)
                            Nav.navigateTo("programs-page")
                        }
                    }
                    ActionButton {
                        objectName: "todayLogFree"
                        text: Words.logAWorkout
                        onClicked: root.logFree()
                    }
                }
            }

            // ---- A rest day (routine planning spec §2): the throne gives way to this card ----
            Panel {
                objectName: "restDayCard"
                visible: root.hasToday && root.restDay
                Eyebrow { objectName: "restDayEyebrow"; text: Words.restDayEyebrow }
                Text {
                    objectName: "restDayLine"
                    width: parent.width
                    text: Words.restDayLine
                    wrapMode: Text.WordWrap
                    color: Preferences.textPrimary
                    font.family: Preferences.headingFont
                    font.pixelSize: Preferences.sCardTitle
                }
                Text {
                    objectName: "restDayNext"
                    visible: root.nextUp !== null && !!root.today.plannedDay
                    width: parent.width
                    text: visible ? Words.dayRoutine(root.weekdayOf(root.today.plannedDay), root.nextUp.title) : ""
                    wrapMode: Text.WordWrap
                    color: Preferences.textSecondary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sHeading
                }
                // The next day's first five pictures.
                Row {
                    visible: root.nextUp !== null
                    spacing: Preferences.sGapS
                    Repeater {
                        model: root.nextUp && ExerciseStore.settled ? (root.nextUp.items || []).slice(0, 5) : []
                        PictureFrame {
                            required property var modelData
                            objectName: "restDayPicture"
                            readonly property var exercise: root.exerciseOf(modelData)
                            width: Math.round(120 * Preferences.sizeScale)
                            height: Math.round(80 * Preferences.sizeScale)
                            name: exercise.pictures && exercise.pictures.length > 0 ? exercise.pictures[0] : ""
                        }
                    }
                }
            }

            // ---- Next up: the heading, then one wide card per exercise ----
            Column {
                id: nextUpBlock
                objectName: "nextUpCard"
                visible: root.hasToday && root.nextUp !== null && !root.restDay
                width: parent.width
                spacing: Preferences.sGapL

                Column {
                    width: parent.width
                    spacing: Preferences.sGapS
                    Eyebrow { text: Words.nextUp }
                    Text {
                        objectName: "nextUpTitle"
                        width: parent.width
                        text: root.nextUp ? root.nextUp.title : ""
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        color: Preferences.textPrimary
                        font.family: Preferences.headingFont
                        font.pixelSize: Preferences.sTitle
                    }
                    Text {
                        objectName: "nextUpWhen"
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: Words.plannedFor(root.hasToday ? root.today.plannedDay : null, Programs.todayDate)
                              + " · " + Words.routineSummary(root.allItems.length, root.setTotal)
                        color: Preferences.textSecondary
                        font.family: Preferences.appFont
                        font.pixelSize: Preferences.sHeading
                    }
                }

                Grid {
                    id: cards
                    width: parent.width
                    columns: root.cardColumns
                    columnSpacing: Preferences.sGapM
                    rowSpacing: Preferences.sGapM

                    Repeater {
                        model: root.nextUp && ExerciseStore.settled ? root.nextUp.items : []
                        Rectangle {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property var exercise: root.exerciseOf(modelData)
                            readonly property bool gone: root.isGone(exercise)
                            readonly property var suggestion: modelData.suggestion || null
                            readonly property bool stepUp: suggestion !== null && suggestion.kind === "increase"
                            readonly property bool stall: suggestion !== null && suggestion.kind === "stall"
                            readonly property string measure: modelData.measure || row.exercise.measure || ""
                            objectName: "todayItem"
                            width: root.cardWidth
                            height: Math.max(root.picHeight + 2, info.implicitHeight + 2 * root.cardPad)
                            radius: Preferences.sRadius
                            color: Preferences.backgroundSecondary
                            border.width: 1
                            // A card holding an open suggestion has the gold border (spec §2's card meanings).
                            border.color: row.suggestion !== null ? Preferences.goldColor : Preferences.borderColor

                            PictureFrame {
                                id: pic
                                objectName: "todayItemPicture"
                                x: 1
                                y: 1
                                width: root.picWidth
                                height: row.height - 2
                                radius: Math.max(0, Preferences.sRadius - 1)
                                name: row.exercise.pictures && row.exercise.pictures.length > 0 ? row.exercise.pictures[0] : ""
                            }

                            Column {
                                id: info
                                x: pic.x + pic.width + root.cardPad
                                y: root.cardPad
                                width: row.width - x - root.cardPad
                                spacing: Math.round(4 * Preferences.sizeScale)

                                Text {
                                    objectName: "todayItemName"
                                    width: parent.width
                                    text: row.exercise.name || Words.unknownExercise
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    color: Preferences.textPrimary
                                    font.family: Preferences.appFont
                                    font.pixelSize: Preferences.sName
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    objectName: "todayItemTarget"
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: root.targetText(row.modelData, row.measure)
                                    color: Preferences.textPrimary
                                    font.family: Preferences.appFont
                                    font.pixelSize: Preferences.sTarget
                                    font.weight: Font.DemiBold
                                    font.features: { "tnum": 1 }
                                }
                                Text {
                                    objectName: "todayItemLast"
                                    visible: text.length > 0
                                    width: parent.width
                                    wrapMode: Text.WordWrap
                                    text: row.modelData.last ? Words.lastTime(Log.setsLine(row.modelData.last.sets, row.measure, Profile.profile.units)) : ""
                                    color: Preferences.textMuted
                                    font.family: Preferences.appFont
                                    font.pixelSize: Preferences.sLabel
                                }
                                Text {
                                    objectName: "todayItemGone"
                                    visible: row.gone
                                    width: parent.width
                                    text: Words.leftCatalog
                                    color: Preferences.textMuted
                                    font.family: Preferences.appFont
                                    font.pixelSize: Preferences.sLabel
                                }

                                // The suggestion, at the card's foot.
                                Item {
                                    visible: foot.visible
                                    width: 1
                                    height: Preferences.sGapS
                                }
                                Flow {
                                    id: foot
                                    visible: row.stepUp || row.stall
                                    width: parent.width
                                    spacing: Preferences.sGapS

                                    GoldChip {
                                        objectName: "todayItemSuggestion"
                                        visible: row.stepUp
                                        text: row.stepUp ? Log.chipText(row.modelData, row.suggestion, row.measure) : ""
                                    }
                                    ActionButton {
                                        objectName: "todayTakeIt"
                                        visible: row.stepUp
                                        compact: true
                                        enabled: !root.pending
                                        gold: true
                                        text: Words.takeIt
                                        onClicked: root.decide(row.suggestion, row.exercise, true, row.modelData)
                                    }
                                    ActionButton {
                                        objectName: "todayNotYet"
                                        visible: row.stepUp
                                        compact: true
                                        enabled: !root.pending
                                        text: Words.notYet
                                        onClicked: root.decide(row.suggestion, row.exercise, false, row.modelData)
                                    }
                                    Text {
                                        objectName: "todayStall"
                                        visible: row.stall
                                        width: foot.width
                                        wrapMode: Text.WordWrap
                                        textFormat: Text.StyledText
                                        text: "<b><font color=\"" + Preferences.goldColor + "\">" + Words.holdingSteady + "</font></b> " + Words.stallTip
                                        color: Preferences.textSecondary
                                        font.family: Preferences.appFont
                                        font.pixelSize: Preferences.sLabel
                                    }
                                    ActionButton {
                                        objectName: "todayNoted"
                                        visible: row.stall
                                        compact: true
                                        enabled: !root.pending
                                        text: Words.noted
                                        onClicked: root.decide(row.suggestion, row.exercise, false, row.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- The side column: stays in view while the cards scroll ----
    Flickable {
        id: side
        objectName: "todaySide"
        visible: root.showSide
        x: flick.x + root.mainWidth + root.columnGap
        width: root.sideWidth
        height: root.height
        contentWidth: width
        contentHeight: sideColumn.implicitHeight + 2 * root.padTop
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: sideColumn
            y: root.padTop
            width: side.width
            spacing: Preferences.sGapL

            // On a rest day Log a workout is a quiet button (routine planning spec §2); it still opens the next
            // day's routine, so training anyway is one click.
            ActionButton {
                objectName: "logThisWorkout"
                visible: root.hasToday && (root.nextUp !== null || root.restDay || (root.program !== null && root.schedule === "days"))
                width: parent.width
                implicitHeight: Math.round(52 * Preferences.sizeScale)
                primary: !quiet
                // Nothing next up (a rest day, or set days with no routine ahead): training anyway is a quiet button.
                readonly property bool quiet: root.restDay || root.nextUp === null
                text: quiet ? Words.logAWorkout : Words.logThisWorkout
                onClicked: root.logFree()   // the next day's routine, or a free workout when none is assigned
            }

            Panel {
                objectName: "todayWeek"
                visible: root.hasToday
                Eyebrow { text: Words.thisWeek }
                WeekStrip {
                    width: parent.width
                    days: root.hasToday ? root.today.week : []
                    todayIso: Programs.todayDate
                    schedule: root.schedule
                }
            }

            Panel {
                objectName: "crownsRow"
                visible: root.hasToday && (root.today.crowns || []).length > 0
                Eyebrow { text: Words.recentCrowns }
                Repeater {
                    model: root.hasToday ? (root.today.crowns || []) : []
                    CrownLine {
                        required property var modelData
                        objectName: "crownCard"
                        name: root.exerciseOf(modelData).name || Words.unknownExercise
                        record: Log.recordText(modelData)
                        when: Words.crownWhen(modelData.performedOn, Programs.todayDate)
                    }
                }
            }
        }
    }

    // A plain card holding a few lines and buttons: the states without next up, and the side column's panels.
    component Panel: Rectangle {
        id: panel
        default property alias content: body.data
        width: parent ? parent.width : 0
        height: visible ? body.implicitHeight + 2 * Preferences.sGapL : 0
        radius: Preferences.sRadius
        color: Preferences.backgroundSecondary
        border.width: 1
        border.color: Preferences.borderColor

        Column {
            id: body
            x: Preferences.sGapL
            y: Preferences.sGapL
            width: panel.width - 2 * Preferences.sGapL
            spacing: Preferences.sGapM
        }
    }

    // One of the two large choices with no program (spec §3 Today): an icon and the words, the whole card a button.
    // The lead choice has the accent border.
    component Choice: Rectangle {
        id: choice
        property string text: ""
        property url icon
        property bool lead: false
        // A crown icon is always gold (spec §2).
        property bool crown: false
        signal clicked()

        height: Math.round(132 * Preferences.sizeScale)
        radius: Preferences.sRadius
        color: choiceMouse.containsMouse ? Preferences.backgroundTertiary : Preferences.backgroundPrimary
        border.width: 1
        border.color: choice.lead ? Preferences.accentColor : Preferences.borderColor
        Accessible.role: Accessible.Button
        Accessible.name: choice.text

        Column {
            anchors.centerIn: parent
            width: parent.width - 2 * Preferences.sGapL
            spacing: Preferences.sGapS
            TintedIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                source: choice.icon
                size: Math.round(28 * Preferences.sizeScale)
                color: choice.crown ? Preferences.goldColor : (choice.lead ? Preferences.accentColor : Preferences.textMuted)
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: choice.text
                color: Preferences.textPrimary
                font.family: Preferences.headingFont
                font.pixelSize: Preferences.sHeading
            }
        }

        MouseArea {
            id: choiceMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: choice.clicked()
        }
    }

    // One recent crown on its own line (spec §3 Today): the gold crown, the exercise and its record, and the day.
    component CrownLine: Item {
        id: line
        property string name: ""
        property string record: ""
        property string when: ""

        width: parent ? parent.width : 0
        height: Math.max(crownIcon.height, words.implicitHeight)

        TintedIcon {
            id: crownIcon
            anchors.verticalCenter: parent.verticalCenter
            source: "qrc:/images/crown.svg"
            size: Math.round(22 * Preferences.sizeScale)
            color: Preferences.goldColor
        }
        Column {
            id: words
            anchors { left: crownIcon.right; leftMargin: Preferences.sGapM; right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: Math.round(2 * Preferences.sizeScale)
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: line.name + " · " + line.record
                color: Preferences.textPrimary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width
                text: line.when
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sLabel
            }
        }
    }
}
