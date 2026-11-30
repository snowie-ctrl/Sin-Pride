import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/logbook.mjs" as Log

// One exercise (spec §6; facelift spec §3, Exercise). Two columns, about 55 : 45: on the left the picture, filling a
// 3:2 frame, with real thumbnails under it that switch pictures; on the right the facts: the name, its level, measure
// and region as chips, Add to a routine… as the page's main button, what it works and its equipment as chips (the main
// muscle filled), and the person's records with gold crowns. Below both: the steps, numbered, at a readable width, and
// the source's credit last. Own exercises are edited here and deleted from the ⋯ menu. The history and records come from
// Progress's series of it. An exercise that has left the catalog still opens (history names it) and says so.
Rectangle {
    id: root
    objectName: "exercisePage"

    color: Preferences.backgroundPrimary

    signal backRequested()

    readonly property var exercise: Catalog.current
    readonly property bool found: root.exercise !== undefined && root.exercise.id !== undefined
    readonly property var pictures: root.found ? (root.exercise.pictures || []) : []
    property int pictureIndex: 0
    // The person's history and records for it (spec §6), from Progress's series of this exercise.
    readonly property bool historyHere: root.found && Progress.seriesId === root.exercise.id
                                        && Progress.series.exerciseId === root.exercise.id
    readonly property var records: root.historyHere ? (Progress.series.records || []) : []
    readonly property var recent: root.historyHere ? (Progress.series.recent || []) : []
    onExerciseChanged: {
        root.pictureIndex = 0
        if (root.found && Progress.seriesId !== root.exercise.id)
            Progress.loadSeries(root.exercise.id)
    }
    Component.onCompleted: {
        if (root.found && Progress.seriesId !== root.exercise.id)
            Progress.loadSeries(root.exercise.id)
    }

    readonly property bool own: root.found && root.exercise.source === "own" && root.exercise.removed !== true
    readonly property bool shown: root.found && root.exercise.removed !== true
    // Set while this page's Delete is waiting on the service, so another page's removal doesn't move this one.
    property bool deleting: false
    // Why the last Delete was refused; the exercise stays as it was.
    property string problem: ""

    // The gap between the two columns, and the pictures column's share: 1.25 : 1, about 55 : 45.
    readonly property int columnGap: Math.round(40 * Preferences.sizeScale)
    readonly property int picturesWidth: Math.max(0, Math.round((page.columnWidth - root.columnGap) * 1.25 / 2.25))
    // The level, measure and region, as Pride words; an own exercise may have no level.
    readonly property var summary: root.found ? [Words.valueLabel("level", root.exercise.level),
                                                 Words.valueLabel("measure", root.exercise.measure),
                                                 Words.valueLabel("region", root.exercise.region)].filter(t => t) : []

    OwnExerciseForm { id: ownForm }
    AddToRoutine { id: addPopup }

    ConfirmDialog {
        id: confirmDelete
        yesText: Words.deleteWord
        text: root.found ? Words.deleteOwnQuestion(root.exercise.name) : ""
        onAccepted: {
            root.problem = ""
            root.deleting = true
            Catalog.removeOwn(root.exercise.id)
        }
    }

    Connections {
        target: Catalog
        function onOwnRemoved() {
            if (!root.deleting)
                return
            root.deleting = false
            Nav.navigateTo("catalog-page")
        }
        function onOwnFailed(code, field) {
            if (!root.deleting)
                return
            root.deleting = false
            root.problem = Words.saveProblem(code, field)
        }
    }

    PageColumn {
        id: page
        anchors.fill: parent

        // The way back, quiet, above everything.
        Rectangle {
            id: back
            objectName: "exerciseBack"
            width: backLabel.implicitWidth + Preferences.sGapM * 2
            height: Preferences.sControl
            radius: Preferences.sControlRadius
            color: backMouse.containsMouse ? Preferences.backgroundTertiary : "transparent"
            Accessible.role: Accessible.Button
            Accessible.name: Words.back

            Text {
                id: backLabel
                anchors.centerIn: parent
                text: "‹  " + Words.back
                color: backMouse.containsMouse ? Preferences.textPrimary : Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sLabel
            }
            MouseArea {
                id: backMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.backRequested()
            }
        }

        Text {
            objectName: "exerciseMissing"
            width: page.columnWidth
            visible: !root.found
            wrapMode: Text.Wrap
            text: Words.exerciseMissing
            color: Preferences.textSecondary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }

        Row {
            id: columns
            visible: root.found
            width: page.columnWidth
            spacing: root.columnGap

            // The pictures.
            Column {
                id: picturesColumn
                width: root.picturesWidth
                spacing: Math.round(12 * Preferences.sizeScale)

                // PictureFrame's own fill mode (PreserveAspectCrop): the picture fills the frame, no dark bands.
                PictureFrame {
                    objectName: "exercisePicture"
                    width: parent.width
                    height: Math.round(width * 2 / 3)
                    radius: Math.round(16 * Preferences.sizeScale)
                    name: root.pictures.length > 0 ? root.pictures[Math.min(root.pictureIndex, root.pictures.length - 1)] : ""
                }

                Flow {
                    width: parent.width
                    spacing: Math.round(10 * Preferences.sizeScale)
                    visible: root.pictures.length > 1

                    Repeater {
                        model: root.pictures.length > 1 ? root.pictures : []
                        delegate: Rectangle {
                            id: thumb
                            required property int index
                            required property string modelData
                            readonly property bool current: thumb.index === root.pictureIndex
                            objectName: "pictureThumb" + index
                            width: Math.round(120 * Preferences.sizeScale)
                            height: Math.round(width * 2 / 3)
                            radius: Preferences.sControlRadius + border.width
                            color: "transparent"
                            border.width: Math.max(2, Math.round(2 * Preferences.sizeScale))
                            border.color: thumb.current ? Preferences.accentColor : "transparent"
                            Accessible.role: Accessible.Button
                            Accessible.name: Words.pictureCount(thumb.index, root.pictures.length)

                            PictureFrame {
                                anchors.fill: parent
                                anchors.margins: thumb.border.width
                                radius: Preferences.sControlRadius
                                name: thumb.modelData
                                opacity: thumb.current || thumbMouse.containsMouse ? 1 : 0.6
                            }
                            MouseArea {
                                id: thumbMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.pictureIndex = thumb.index
                            }
                        }
                    }
                }
            }

            // The facts.
            Column {
                id: facts
                width: Math.max(0, page.columnWidth - root.columnGap - picturesColumn.width)
                spacing: Math.round(20 * Preferences.sizeScale)

                Text {
                    objectName: "exerciseName"
                    width: parent.width
                    wrapMode: Text.Wrap
                    lineHeight: 1.05
                    text: root.found ? root.exercise.name : ""
                    color: Preferences.textPrimary
                    font.family: Preferences.headingFont
                    font.pixelSize: Preferences.sTitle
                }

                Text {
                    objectName: "exerciseGone"
                    width: parent.width
                    wrapMode: Text.Wrap
                    visible: root.found && root.exercise.removed === true
                    text: Words.exerciseGone
                    color: Preferences.textSecondary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sBody
                    font.italic: true
                }

                Flow {
                    objectName: "exerciseSummary"
                    width: parent.width
                    spacing: Preferences.sGapS
                    visible: root.summary.length > 0
                    Repeater {
                        model: root.summary
                        delegate: FactChip {
                            required property string modelData
                            text: modelData
                        }
                    }
                }

                Row {
                    spacing: Preferences.sGapS
                    visible: root.shown || root.own

                    ActionButton {
                        objectName: "addToRoutine"
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.shown
                        primary: true
                        text: Words.addToRoutine
                        onClicked: addPopup.openFor(root.exercise.id)
                    }
                    ActionButton {
                        objectName: "editOwn"
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.own
                        text: Words.edit
                        onClicked: ownForm.openFor(root.exercise)
                    }
                    // Destroying things is quiet (facelift spec §2): Delete waits in the ⋯ menu, red only in its
                    // confirmation.
                    MoreMenu {
                        objectName: "exerciseMore"
                        tip: Words.more
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.own
                        items: [{ name: "deleteOwn", text: Words.deleteWord, danger: true }]
                        onPicked: name => {
                            if (name === "deleteOwn")
                                confirmDelete.open()
                        }
                    }
                }

                Problem { objectName: "exerciseError"; text: root.problem }

                ChipGroup {
                    objectName: "exercisePrimary"
                    title: Words.works
                    facet: "muscle"
                    values: root.found ? (root.exercise.primary || []) : []
                    filled: true
                }

                ChipGroup {
                    objectName: "exerciseSecondary"
                    title: Words.alsoWorks
                    facet: "muscle"
                    values: root.found ? (root.exercise.secondary || []) : []
                    visible: root.found && (root.exercise.secondary || []).length > 0
                }

                ChipGroup {
                    objectName: "exerciseEquipment"
                    title: Words.equipmentTitle
                    facet: "equipment"
                    values: root.found ? (root.exercise.equipment || []) : []
                }

                Section {
                    objectName: "exerciseRecords"
                    title: Words.yourRecords
                    visible: root.found

                    EmptyState {
                        objectName: "exerciseNoHistory"
                        width: parent.width
                        visible: root.historyHere && root.records.length === 0
                        text: Words.noHistoryYet
                    }

                    Repeater {
                        model: root.records
                        delegate: Rectangle {
                            id: recordCard
                            required property var modelData
                            width: parent ? parent.width : 0
                            height: recordRow.implicitHeight + Math.round(12 * Preferences.sizeScale) * 2
                            radius: Preferences.sRadius
                            color: Preferences.backgroundSecondary
                            border.color: Preferences.borderColor

                            Row {
                                id: recordRow
                                anchors { left: parent.left; leftMargin: Preferences.sGapM; verticalCenter: parent.verticalCenter }
                                spacing: Preferences.sGapS
                                TintedIcon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: "qrc:/images/crown.svg"
                                    size: Math.round(20 * Preferences.sizeScale)
                                    color: Preferences.goldColor
                                }
                                Text {
                                    objectName: "exerciseRecord"
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Words.recordLabel(recordCard.modelData.kind) + ": " + Log.recordText(recordCard.modelData)
                                    color: Preferences.textPrimary
                                    font.family: Preferences.appFont
                                    font.pixelSize: Preferences.sBody
                                }
                            }
                        }
                    }
                }

                Section {
                    title: Words.yourRecent
                    visible: root.recent.length > 0
                    Repeater {
                        model: root.recent
                        delegate: Text {
                            required property var modelData
                            objectName: "exerciseRecent"
                            width: parent ? parent.width : 0
                            wrapMode: Text.Wrap
                            text: Words.longDay(modelData.performedOn) + " · " + Log.setsLine(modelData.sets, root.exercise.measure, Profile.profile.units)
                            color: Preferences.textSecondary
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.sBody
                        }
                    }
                }
            }
        }

        // How it's done: below both columns, numbered, at a readable width.
        Column {
            id: howTo
            visible: root.found
            width: Math.min(page.columnWidth, Math.round(900 * Preferences.sizeScale))
            topPadding: Math.round(16 * Preferences.sizeScale)
            spacing: Math.round(14 * Preferences.sizeScale)

            Eyebrow { text: Words.stepsTitle }

            Repeater {
                model: root.found ? (root.exercise.steps || []) : []
                delegate: Item {
                    id: step
                    required property string modelData
                    required property int index
                    objectName: "exerciseStep"
                    width: howTo.width
                    height: Math.max(number.height, stepText.anchors.topMargin + stepText.implicitHeight)

                    Rectangle {
                        id: number
                        width: Math.round(28 * Preferences.sizeScale)
                        height: width
                        radius: width / 2
                        color: Preferences.accentSubtle
                        Text {
                            anchors.centerIn: parent
                            text: String(step.index + 1)
                            color: Preferences.textPrimary
                            font.family: Preferences.appFont
                            font.pixelSize: Preferences.sLabel
                            font.weight: Font.DemiBold
                        }
                    }
                    Text {
                        id: stepText
                        anchors {
                            left: number.right
                            leftMargin: Math.round(12 * Preferences.sizeScale)
                            right: parent.right
                            top: parent.top
                            topMargin: Math.round(4 * Preferences.sizeScale)
                        }
                        wrapMode: Text.Wrap
                        text: step.modelData
                        color: Preferences.textSecondary
                        font.family: Preferences.appFont
                        font.pixelSize: Preferences.sBody
                        lineHeight: 1.45
                    }
                }
            }

            Text {
                objectName: "exerciseNoSteps"
                width: parent.width
                wrapMode: Text.Wrap
                visible: root.found && (root.exercise.steps || []).length === 0
                text: Words.noSteps
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }
        }

        // The source's credit, last.
        Text {
            objectName: "exerciseCredit"
            width: page.columnWidth
            visible: root.found
            wrapMode: Text.Wrap
            text: !root.found ? "" : (root.exercise.source === "own" ? Words.ownCredit
                                                               : Words.creditLine(root.exercise.source, root.exercise.licence))
            color: Preferences.textMuted
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sCaption
        }
    }

    // A titled block of the facts column: an eyebrow over its contents.
    component Section: Column {
        id: section
        property string title: ""
        default property alias content: body.data
        // An inline component has a scope of its own, so it sizes itself from its parent (the facts column).
        width: parent ? parent.width : 0
        spacing: Preferences.sGapS

        Eyebrow { text: section.title }
        Column {
            id: body
            width: section.width
            spacing: Preferences.sGapS
        }
    }

    // A fact as a chip: a muscle, a piece of equipment, the level. It isn't a filter, so it has no hover or click.
    component FactChip: Rectangle {
        id: chip
        property string text: ""
        property bool filled: false
        objectName: "factChip"
        implicitWidth: label.implicitWidth + Math.round(26 * Preferences.sizeScale)
        implicitHeight: label.implicitHeight + Math.round(14 * Preferences.sizeScale)
        radius: height / 2
        color: chip.filled ? Preferences.accentSubtle : "transparent"
        border.color: chip.filled ? Preferences.accentColor : Preferences.borderColor

        Text {
            id: label
            anchors.centerIn: parent
            text: chip.text
            color: chip.filled ? Preferences.textPrimary : Preferences.textSecondary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sLabel
        }
    }

    // Works, Also works, Equipment: an eyebrow over the values as chips. `text` reads them as one line, as the page
    // did before the facelift (and as the tests check them).
    component ChipGroup: Column {
        id: group
        property string title: ""
        property string facet: "muscle"
        property var values: []
        property bool filled: false
        readonly property string text: Words.listLabel(group.facet, group.values)
        width: parent ? parent.width : 0
        spacing: Preferences.sGapS

        Eyebrow { text: group.title }
        Flow {
            width: group.width
            spacing: Preferences.sGapS
            Repeater {
                model: group.values
                delegate: FactChip {
                    required property string modelData
                    text: Words.valueLabel(group.facet, modelData)
                    filled: group.filled
                }
            }
        }
    }
}
