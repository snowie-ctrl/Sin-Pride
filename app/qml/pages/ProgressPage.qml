import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/logbook.mjs" as Log
import "../logic/charts.mjs" as Charts

// Progress (spec §6): the exercises logged, newest first, and the chosen one's chart (best set, estimated one-rep max,
// volume; plan decision 13) with its records; then workouts per week (the last 12, plan decision 23) and the history,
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

    Component.onCompleted: {
        root.load()
        root.chooseFirst()
    }
    Connections {
        target: Progress
        function onRecordsChanged() { root.chooseFirst() }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: Preferences.spacingLarge
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        Column {
            id: column
            width: flick.width
            spacing: Preferences.spacingLarge

            Row {
                spacing: Preferences.spacingLarge
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Words.progressTitle
                    color: Preferences.textPrimary
                    font.family: Preferences.headingFont
                    font.pixelSize: 26
                }
                // Always there: the primary one on the empty panel only shows while nothing is logged.
                ActionButton {
                    objectName: "progressLogAny"
                    anchors.verticalCenter: parent.verticalCenter
                    text: Words.logAWorkout
                    onClicked: {
                        const nextUp = Programs.today && Programs.today.nextUp
                        Workouts.startNew(nextUp ? nextUp.routineId : 0)
                        Nav.navigateTo("log-page")
                    }
                }
            }

            Panel {
                objectName: "progressEmpty"
                visible: root.nothingYet
                Text {
                    width: parent.width
                    text: Words.progressEmpty
                    wrapMode: Text.WordWrap
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.fontSizeBody
                }
                ActionButton {
                    objectName: "progressLog"
                    primary: true
                    text: Words.logAWorkout
                    onClicked: {
                        const nextUp = Programs.today && Programs.today.nextUp
                        Workouts.startNew(nextUp ? nextUp.routineId : 0)
                        Nav.navigateTo("log-page")
                    }
                }
            }

            Panel {
                objectName: "progressUnavailable"
                visible: Progress.recordsError.length > 0 && Progress.records.length === 0 && !Progress.recordsLoading
                Text {
                    width: parent.width
                    text: Words.progressUnavailable
                    wrapMode: Text.WordWrap
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.fontSizeBody
                }
                ActionButton { objectName: "progressRetry"; text: Words.tryAgain; onClicked: root.load() }
            }

            // ---- The exercises and the chosen one's chart ----
            Row {
                visible: Progress.records.length > 0
                width: parent.width
                spacing: Preferences.spacingLarge

                Column {
                    id: list
                    width: 300
                    spacing: 4
                    Repeater {
                        model: Progress.records
                        Rectangle {
                            id: exerciseRow
                            required property var modelData
                            readonly property bool chosen: modelData.exerciseId === Progress.seriesId
                            objectName: "progressExercise"
                            width: list.width
                            height: 56
                            radius: Preferences.controlRadius
                            color: chosen ? Preferences.accentSubtle : (rowMouse.containsMouse ? Preferences.backgroundTertiary : "transparent")
                            Column {
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 24
                                spacing: 2
                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: root.exerciseOf(exerciseRow.modelData.exerciseId).name || Words.unknownExercise
                                    color: Preferences.textPrimary
                                    font.family: Preferences.appFont
                                    font.pixelSize: Preferences.fontSizeBody
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    text: exerciseRow.modelData.records.length ? Log.recordText(exerciseRow.modelData.records[0]) : ""
                                    color: Preferences.textMuted
                                    font.family: Preferences.appFont
                                    font.pixelSize: Preferences.fontSizeCaption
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

                Rectangle {
                    width: Math.max(360, parent.width - list.width - Preferences.spacingLarge)
                    height: chartColumn.implicitHeight + 48
                    radius: Preferences.cornerRadius
                    color: Preferences.backgroundSecondary
                    border.width: 1
                    border.color: Preferences.borderColor

                    Column {
                        id: chartColumn
                        x: 24
                        y: 24
                        width: parent.width - 48
                        spacing: Preferences.spacingMedium

                        Text {
                            objectName: "progressName"
                            text: Progress.seriesId ? (root.exerciseOf(Progress.seriesId).name || Words.unknownExercise) : ""
                            color: Preferences.textPrimary
                            font.family: Preferences.headingFont
                            font.pixelSize: 26
                        }
                        Row {
                            visible: Progress.seriesError.length > 0 && !Progress.seriesLoading
                            spacing: Preferences.spacingMedium
                            Text {
                                objectName: "progressSeriesUnavailable"
                                anchors.verticalCenter: parent.verticalCenter
                                text: Words.failure(Progress.seriesError)
                                color: Preferences.textPrimary
                                font.family: Preferences.appFont
                                font.pixelSize: Preferences.fontSizeBody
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
                            height: 260
                            values: root.valuesOf(root.view)
                            crowned: root.points.map(p => (p.crowns || []).length > 0)
                            unit: Words.chartUnit(root.view, root.measure, root.units)
                        }
                        Text {
                            text: Words.recordsTitle.toUpperCase()
                            color: Preferences.textMuted
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.fontSizeCaption
                            font.letterSpacing: 12 * 0.12
                        }
                        Repeater {
                            model: Progress.series.records || []
                            Row {
                                required property var modelData
                                spacing: Preferences.spacingSmall
                                TintedIcon { anchors.verticalCenter: parent.verticalCenter; source: "qrc:/images/crown.svg"; size: 16; color: Preferences.goldColor }
                                Text {
                                    objectName: "progressRecord"
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Words.recordLabel(parent.modelData.kind) + ": " + Log.recordText(parent.modelData)
                                    color: Preferences.textPrimary
                                    font.family: Preferences.appFont
                                    font.pixelSize: Preferences.fontSizeBody
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Words.longDay(parent.modelData.performedOn)
                                    color: Preferences.textMuted
                                    font.family: Preferences.appFont
                                    font.pixelSize: Preferences.fontSizeCaption
                                }
                            }
                        }
                    }
                }
            }

            // ---- Workouts per week ----
            Column {
                width: parent.width
                spacing: Preferences.spacingSmall
                visible: Workouts.historyLoaded && Workouts.history.length > 0
                Text {
                    text: Words.perWeekTitle.toUpperCase()
                    color: Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.fontSizeCaption
                    font.letterSpacing: 12 * 0.12
                }
                Row {
                    id: bars
                    spacing: Preferences.spacingSmall
                    readonly property var weeks: Charts.weekly(Workouts.history, Profile.profile.weekStart || "mon", Programs.todayDate, 12)
                    readonly property int most: Math.max(1, ...bars.weeks.map(w => w.count))
                    Repeater {
                        model: bars.weeks
                        Column {
                            required property var modelData
                            objectName: "weekBar"
                            readonly property int count: modelData.count
                            spacing: 4
                            Item {
                                width: 40
                                height: 80
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    width: parent.width
                                    height: Math.max(2, 80 * parent.parent.count / bars.most)
                                    radius: 4
                                    color: parent.parent.count > 0 ? Preferences.accentColor : Preferences.backgroundTertiary
                                }
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: parent.count
                                color: Preferences.textSecondary
                                font.family: Preferences.appFont
                                font.pixelSize: Preferences.fontSizeCaption
                            }
                        }
                    }
                }
            }

            // ---- The history ----
            Column {
                width: parent.width
                spacing: 4
                visible: Workouts.history.length > 0
                Text {
                    text: Words.historyTitle.toUpperCase()
                    color: Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.fontSizeCaption
                    font.letterSpacing: 12 * 0.12
                }
                Repeater {
                    model: Workouts.history
                    Rectangle {
                        id: historyRow
                        required property var modelData
                        width: parent.width
                        height: 44
                        radius: Preferences.controlRadius
                        color: historyMouse.containsMouse ? Preferences.backgroundTertiary : "transparent"
                        Text {
                            objectName: "historyRow"
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: Words.longDay(historyRow.modelData.performedOn) + " · " + Words.workoutTitle(historyRow.modelData.title)
                                  + " · " + Words.historyCounts(historyRow.modelData.exerciseCount, historyRow.modelData.setCount)
                            color: Preferences.textPrimary
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.fontSizeBody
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

    // A plain card for a sentence and a button (as on Today).
    component Panel: Rectangle {
        id: panel
        default property alias content: body.data
        width: parent ? parent.width : 0
        height: visible ? body.implicitHeight + 2 * Preferences.spacingLarge : 0
        radius: Preferences.cornerRadius
        color: Preferences.backgroundSecondary
        border.width: 1
        border.color: Preferences.borderColor
        Column {
            id: body
            x: Preferences.spacingLarge
            y: Preferences.spacingLarge
            width: panel.width - 2 * Preferences.spacingLarge
            spacing: Preferences.spacingMedium
        }
    }
}
