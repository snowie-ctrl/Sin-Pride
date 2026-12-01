import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/logbook.mjs" as Log
import "../logic/charts.mjs" as Charts

// Progress (spec §6; facelift spec §3): the exercises logged on the left, each with its picture and best line, newest
// first; on the right the chosen one's chart (best set, estimated one-rep max, volume; plan decision 13) on a value
// axis, with its records; under it, side by side, workouts per week (the last 12, plan decision 23) and the history,
// newest first, each opening in Log a workout for editing or deleting. Each visit asks again.
Rectangle {
    id: root
    objectName: "progressPage"

    color: Preferences.backgroundPrimary

    property string view: "best"
    readonly property var points: Progress.series.points || []
    readonly property string measure: Progress.series.measure || ""
    readonly property string units: Progress.series.units || Profile.profile.units || "lb"
    readonly property bool nothingYet: Progress.recordsLoaded && Progress.records.length === 0
                                       && Workouts.historyLoaded && Workouts.history.length === 0
    // The views this exercise has values for.
    readonly property var options: {
        const out = [{ value: "best", label: Words.viewBest }]
        if (root.points.some(p => p.estimate !== null && p.estimate !== undefined))
            out.push({ value: "estimate", label: Words.viewEstimate })
        if (root.points.some(p => p.volume !== null && p.volume !== undefined))
            out.push({ value: "volume", label: Words.viewVolume })
        return out
    }
    onOptionsChanged: {
        if (!root.options.some(o => o.value === root.view))
            root.view = "best"
    }

    function exerciseOf(id) {
        return ExerciseStore.revision >= 0 && Catalog.own !== undefined ? Catalog.exercise(id) : ({})
    }
    function pictureOf(id) {
        const pictures = root.exerciseOf(id).pictures || []
        return pictures.length ? pictures[0] : ""
    }
    function valuesOf(view) {
        return root.points.map(p => view === "estimate" ? p.estimate : view === "volume" ? p.volume : p.value)
    }
    function chooseFirst() {
        const listed = Progress.records.some(r => r.exerciseId === Progress.seriesId)
        if (!listed && Progress.records.length > 0)
            Progress.loadSeries(Progress.records[0].exerciseId)
    }
    function load() {
        Progress.loadRecords()
        Workouts.loadHistory()
    }
    // Next up when there is one, else a free workout.
    function startLogging() {
        const nextUp = Programs.today && Programs.today.nextUp
        Workouts.startNew(nextUp ? nextUp.routineId : 0)
        Nav.navigateTo("log-page")
    }

    Component.onCompleted: {
        root.load()
        root.chooseFirst()
    }
    Connections {
        target: Progress
        function onRecordsChanged() { root.chooseFirst() }
    }

    PageColumn {
        id: page
        anchors.fill: parent
        ScrollBar.vertical: ScrollBar {}

        // ---- The heading ----
        Item {
            width: page.columnWidth
            height: Math.max(title.implicitHeight, logAny.height)
            Text {
                id: title
                objectName: "progressTitle"
                anchors { left: parent.left; right: logAny.left; rightMargin: Preferences.sGapM; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: Words.progressTitle
                color: Preferences.textPrimary
                font.family: Preferences.headingFont
                font.pixelSize: Preferences.sTitle
            }
            // Quiet, and shown only once something is logged: the empty state offers its own until then.
            ActionButton {
                id: logAny
                objectName: "progressLogAny"
                // The empty state offers its own while nothing is logged, so only one shows.
                visible: !root.nothingYet
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: Words.logAWorkout
                onClicked: root.startLogging()
            }
        }

        // ---- Nothing logged: what will appear here, and the way to start ----
        EmptyState {
            objectName: "progressEmpty"
            visible: root.nothingYet
            width: page.columnWidth
            text: Words.progressEmpty + " " + Words.progressEmptyWhat
            actionText: Words.logAWorkout
            onActed: root.startLogging()
        }

        Card {
            objectName: "progressUnavailable"
            visible: Progress.recordsError.length > 0 && Progress.records.length === 0 && !Progress.recordsLoading
            width: page.columnWidth
            Text {
                width: parent.width
                text: Words.progressUnavailable
                wrapMode: Text.WordWrap
                color: Preferences.textPrimary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }
            ActionButton { objectName: "progressRetry"; text: Words.tryAgain; onClicked: root.load() }
        }

        // ---- The list on the left, the chart and its two companions on the right ----
        Row {
            id: body
            visible: Progress.records.length > 0 || Workouts.history.length > 0
            width: page.columnWidth
            spacing: Math.round(32 * Preferences.sizeScale)

            Column {
                id: list
                objectName: "progressList"
                visible: Progress.records.length > 0
                width: Math.round(320 * Preferences.sizeScale)
                spacing: Math.round(4 * Preferences.sizeScale)
                Repeater {
                    model: Progress.records
                    Rectangle {
                        id: exerciseRow
                        required property var modelData
                        readonly property bool chosen: modelData.exerciseId === Progress.seriesId
                        readonly property int pad: Math.round(8 * Preferences.sizeScale)
                        objectName: "progressExercise"
                        width: list.width
                        height: Math.max(rowPicture.height, rowText.implicitHeight) + 2 * pad
                        radius: Preferences.sRadius
                        color: chosen ? Preferences.accentSubtle : (rowMouse.containsMouse ? Preferences.backgroundTertiary : "transparent")
                        PictureFrame {
                            id: rowPicture
                            objectName: "progressPicture"
                            x: exerciseRow.pad
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.round(60 * Preferences.sizeScale)
                            height: Math.round(40 * Preferences.sizeScale)
                            radius: Math.round(8 * Preferences.sizeScale)
                            name: root.pictureOf(exerciseRow.modelData.exerciseId)
                        }
                        Column {
                            id: rowText
                            anchors { left: rowPicture.right; leftMargin: Math.round(12 * Preferences.sizeScale); right: parent.right; rightMargin: exerciseRow.pad; verticalCenter: parent.verticalCenter }
                            spacing: Math.round(2 * Preferences.sizeScale)
                            Text {
                                objectName: "progressExerciseName"
                                width: parent.width
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                text: root.exerciseOf(exerciseRow.modelData.exerciseId).name || Words.unknownExercise
                                color: Preferences.textPrimary
                                font.family: Preferences.appFont
                                font.pixelSize: Preferences.sBody
                                font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: exerciseRow.modelData.records.length ? Log.recordText(exerciseRow.modelData.records[0]) : ""
                                color: Preferences.textMuted
                                font.family: Preferences.appFont
                                font.pixelSize: Preferences.sCaption
                            }
                        }
                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Progress.loadSeries(exerciseRow.modelData.exerciseId)
                        }
                    }
                }
            }

            Column {
                id: main
                objectName: "progressMain"
                width: page.columnWidth - (list.visible ? list.width + body.spacing : 0)
                spacing: Preferences.sGapL

                // ---- The chosen exercise's chart and records ----
                Card {
                    objectName: "progressChartCard"
                    visible: Progress.records.length > 0
                    width: main.width

                    Text {
                        objectName: "progressName"
                        width: parent.width
                        elide: Text.ElideRight
                        text: Progress.seriesId ? (root.exerciseOf(Progress.seriesId).name || Words.unknownExercise) : ""
                        color: Preferences.textPrimary
                        font.family: Preferences.headingFont
                        font.pixelSize: Preferences.sCardTitle
                    }
                    Row {
                        visible: Progress.seriesError.length > 0 && !Progress.seriesLoading
                        spacing: Preferences.sGapM
                        Text {
                            objectName: "progressSeriesUnavailable"
                            anchors.verticalCenter: parent.verticalCenter
                            text: Words.failure(Progress.seriesError)
                            color: Preferences.textPrimary
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.sBody
                        }
                        ActionButton {
                            objectName: "progressSeriesRetry"
                            text: Words.tryAgain
                            onClicked: Progress.loadSeries(Progress.seriesId)
                        }
                    }
                    Segmented {
                        prefix: "progressView"
                        options: root.options
                        current: root.view
                        onPicked: value => root.view = value
                    }
                    ProgressChart {
                        objectName: "progressChart"
                        width: parent.width
                        height: Math.round(280 * Preferences.sizeScale)
                        values: root.valuesOf(root.view)
                        crowned: root.points.map(p => (p.crowns || []).length > 0)
                        dates: root.points.map(p => p.performedOn)
                        unit: Words.chartUnit(root.view, root.measure, root.units)
                    }
                    Eyebrow { text: Words.recordsTitle }
                    Flow {
                        width: parent.width
                        spacing: Math.round(10 * Preferences.sizeScale)
                        Repeater {
                            model: Progress.series.records || []
                            Rectangle {
                                id: record
                                required property var modelData
                                readonly property int padX: Math.round(16 * Preferences.sizeScale)
                                readonly property int padY: Math.round(12 * Preferences.sizeScale)
                                width: Math.min(recordRow.implicitWidth + 2 * padX, parent ? parent.width : recordRow.implicitWidth)
                                height: recordRow.implicitHeight + 2 * padY
                                radius: Preferences.sRadius
                                color: "transparent"
                                border.width: 1
                                border.color: Preferences.borderColor
                                Row {
                                    id: recordRow
                                    x: record.padX
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Math.round(12 * Preferences.sizeScale)
                                    TintedIcon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        source: "qrc:/images/crown.svg"
                                        size: Math.round(20 * Preferences.sizeScale)
                                        color: Preferences.goldColor
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: Math.round(2 * Preferences.sizeScale)
                                        Text {
                                            objectName: "progressRecord"
                                            text: Words.recordLabel(record.modelData.kind) + ": " + Log.recordText(record.modelData)
                                            color: Preferences.textPrimary
                                            font.family: Preferences.appFont
                                            font.pixelSize: Preferences.sBody
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            text: Words.longDay(record.modelData.performedOn)
                                            color: Preferences.textMuted
                                            font.family: Preferences.appFont
                                            font.pixelSize: Preferences.sCaption
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Under the chart: workouts per week and the history, side by side ----
                Row {
                    id: lower
                    readonly property real half: (width - spacing) / 2
                    visible: Workouts.history.length > 0
                    width: main.width
                    spacing: Preferences.sGapL

                    Card {
                        id: perWeek
                        objectName: "perWeekCard"
                        visible: Workouts.historyLoaded && Workouts.history.length > 0
                        width: lower.half

                        Eyebrow { text: Words.perWeekTitle }
                        Item {
                            id: bars
                            readonly property var weeks: Charts.weekly(Workouts.history, Profile.profile.weekStart || "mon", Programs.todayDate, 12)
                            readonly property int most: Math.max(1, ...bars.weeks.map(w => w.count))
                            readonly property real slot: width / Math.max(1, bars.weeks.length)
                            readonly property var marked: Charts.dateMarks(bars.weeks.length, Math.floor(width / Math.round(44 * Preferences.sizeScale)))
                            readonly property int countRoom: Math.round(20 * Preferences.sizeScale)
                            readonly property int labelRoom: Math.round(22 * Preferences.sizeScale)
                            width: parent.width
                            height: Math.round(150 * Preferences.sizeScale)

                            Repeater {
                                model: bars.weeks
                                Item {
                                    id: week
                                    required property var modelData
                                    required property int index
                                    objectName: "weekBar"
                                    readonly property int count: modelData.count
                                    readonly property string label: Words.weekBarDay(modelData.start)
                                    readonly property bool labelled: bars.marked.indexOf(index) >= 0
                                    readonly property real barRoom: height - bars.countRoom - bars.labelRoom
                                    x: index * bars.slot
                                    width: bars.slot
                                    height: bars.height

                                    Rectangle {
                                        id: bar
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: Math.max(2, Math.min(Math.round(46 * Preferences.sizeScale), week.width - Math.round(6 * Preferences.sizeScale)))
                                        height: Math.max(2, week.barRoom * week.count / bars.most)
                                        y: bars.countRoom + week.barRoom - height
                                        radius: Math.min(width / 2, Math.round(6 * Preferences.sizeScale))
                                        color: week.count > 0 ? Preferences.accentColor : Preferences.backgroundTertiary
                                    }
                                    Text {
                                        objectName: "weekCount"
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: bar.y - height - Math.round(2 * Preferences.sizeScale)
                                        text: week.count
                                        color: week.count > 0 ? Preferences.textPrimary : Preferences.textMuted
                                        font.family: Preferences.appFont
                                        font.pixelSize: Preferences.sCaption
                                    }
                                    Text {
                                        objectName: "weekLabel"
                                        visible: week.labelled
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: bars.height - height
                                        text: week.label
                                        color: Preferences.textMuted
                                        font.family: Preferences.appFont
                                        font.pixelSize: Preferences.sCaption
                                    }
                                }
                            }
                        }
                    }

                    Card {
                        id: historyCard
                        objectName: "historyCard"
                        visible: Workouts.history.length > 0
                        width: lower.half

                        Eyebrow { text: Words.historyTitle }
                        Column {
                            width: parent.width
                            Repeater {
                                model: Workouts.history
                                Rectangle {
                                    id: historyRow
                                    required property var modelData
                                    readonly property int pad: Math.round(4 * Preferences.sizeScale)
                                    // The row's words in one line, as before the facelift.
                                    readonly property string text: Words.longDay(historyRow.modelData.performedOn) + " · "
                                                                   + Words.workoutTitle(historyRow.modelData.title) + " · "
                                                                   + Words.historyCounts(historyRow.modelData.exerciseCount, historyRow.modelData.setCount)
                                    objectName: "historyRow"
                                    Accessible.role: Accessible.Button
                                    Accessible.name: historyRow.text
                                    width: parent.width
                                    height: historyFlow.implicitHeight + 2 * Math.round(10 * Preferences.sizeScale)
                                    radius: Preferences.sControlRadius
                                    color: historyMouse.containsMouse ? Preferences.backgroundTertiary : "transparent"

                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        width: parent.width
                                        height: 1
                                        color: Preferences.borderColor
                                    }
                                    // The day and routine, then the counts; the counts drop under them when the card is narrow.
                                    Flow {
                                        id: historyFlow
                                        x: historyRow.pad
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 2 * historyRow.pad
                                        spacing: Preferences.sGapM
                                        Text {
                                            objectName: "historyDay"
                                            width: Math.min(implicitWidth, historyFlow.width)
                                            elide: Text.ElideRight
                                            text: Words.longDay(historyRow.modelData.performedOn) + " · " + Words.workoutTitle(historyRow.modelData.title)
                                            color: Preferences.textPrimary
                                            font.family: Preferences.appFont
                                            font.pixelSize: Preferences.sBody
                                        }
                                        Text {
                                            objectName: "historyCounts"
                                            text: Words.historyCounts(historyRow.modelData.exerciseCount, historyRow.modelData.setCount)
                                            color: Preferences.textMuted
                                            font.family: Preferences.appFont
                                            font.pixelSize: Preferences.sBody
                                        }
                                    }
                                    MouseArea {
                                        id: historyMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            Workouts.open(historyRow.modelData.id)
                                            Nav.navigateTo("log-page")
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

    // A card: border and fill, its contents in a padded column.
    component Card: Rectangle {
        id: card
        default property alias content: inner.data
        readonly property int pad: Math.round(22 * Preferences.sizeScale)
        height: inner.implicitHeight + 2 * card.pad
        radius: Math.round(16 * Preferences.sizeScale)
        color: Preferences.backgroundSecondary
        border.width: 1
        border.color: Preferences.borderColor
        Column {
            id: inner
            x: card.pad
            y: card.pad
            width: card.width - 2 * card.pad
            spacing: Preferences.sGapM
        }
    }
}
