import QtQuick
import "../logic/words.mjs" as Words
import "../logic/forms.mjs" as Forms
import "../logic/units.mjs" as Units

// A set being edited in place on its card (layout L2): the measure's own fields, Warm-up, Remove and Done. What is
// typed stays here until Done, Enter, or the page's Save commits it, so moving between fields never redraws the card.
// An empty field is null; one that does not read as a number is NaN, so forms.mjs names it rather than it vanishing.
// Facelift: sizes through the size step; the rows wrap in a narrow card; Remove is quiet (spec §2).
Rectangle {
    id: editor
    objectName: "setEditor"

    property var set: ({})
    property string measure: ""
    // The words of the problem Save found in this set.
    property string problem: ""
    signal done(var value)
    signal removed()

    readonly property bool lifts: measure === "weight_reps" || measure === "reps"
    readonly property string units: Profile.profile.units || "lb"
    readonly property int pad: Math.round(12 * Preferences.sizeScale)
    property bool warm: false
    property string weightUnit: "lb"
    property string distanceUnit: "km"

    width: Math.round(300 * Preferences.sizeScale)
    implicitHeight: body.implicitHeight + 2 * editor.pad
    height: implicitHeight
    radius: Preferences.sRadius
    color: Preferences.backgroundTertiary
    border.width: 1
    border.color: Preferences.accentColor

    Component.onCompleted: {
        editor.warm = editor.set.warmup === true
        editor.weightUnit = editor.set.weightUnit || editor.units
        editor.distanceUnit = editor.set.distanceUnit || (editor.units === "kg" ? "km" : "mi")
        weightField.text = Units.number(editor.set.weight)
        repsField.text = Units.number(editor.set.reps)
        secondsField.text = editor.set.seconds !== null && editor.set.seconds !== undefined ? Units.duration(editor.set.seconds) : ""
        distanceField.text = Units.number(editor.set.distance)
        if (editor.lifts)
            repsField.forceActiveFocus()
        else if (editor.measure === "time")
            secondsField.forceActiveFocus()
        else
            distanceField.forceActiveFocus()
    }

    function value() {
        const number = t => String(t).trim().length ? Forms.parseNumber(t) : null
        const out = { warmup: editor.warm, weight: null, weightUnit: null, reps: null, seconds: null, distance: null,
                      distanceUnit: null }
        if (editor.lifts) {
            out.weight = number(weightField.text)
            out.weightUnit = out.weight === null && editor.measure === "reps" ? null : editor.weightUnit
            out.reps = number(repsField.text)
        }
        if (editor.measure === "time" || editor.measure === "distance_time")
            out.seconds = secondsField.text.trim().length ? Units.parseDuration(secondsField.text) : null
        if (editor.measure === "distance_time") {
            out.distance = number(distanceField.text)
            out.distanceUnit = out.distance === null ? null : editor.distanceUnit
        }
        return out
    }
    function commit() { editor.done(editor.value()) }

    Column {
        id: body
        x: editor.pad
        y: editor.pad
        width: editor.width - 2 * editor.pad
        spacing: Math.round(10 * Preferences.sizeScale)

        Flow {
            visible: editor.lifts
            width: body.width
            spacing: Preferences.sGapS
            Column {
                spacing: Math.round(4 * Preferences.sizeScale)
                Caption { text: Words.weightLabel; font.pixelSize: Preferences.sLabel }
                NumberField {
                    id: weightField
                    objectName: "editWeight"
                    width: Math.round(72 * Preferences.sizeScale)
                    height: Preferences.sControl
                    font.pixelSize: Preferences.sBody
                    onAccepted: editor.commit()
                }
            }
            Column {
                spacing: Math.round(4 * Preferences.sizeScale)
                Caption { text: " "; font.pixelSize: Preferences.sLabel }
                Segmented {
                    prefix: "editWeightUnit"
                    options: [{ value: "lb", label: Words.unitLabel("lb") }, { value: "kg", label: Words.unitLabel("kg") }]
                    current: editor.weightUnit
                    onPicked: value => editor.weightUnit = value
                }
            }
            Column {
                spacing: Math.round(4 * Preferences.sizeScale)
                Caption { text: Words.repsLabel; font.pixelSize: Preferences.sLabel }
                NumberField {
                    id: repsField
                    objectName: "editReps"
                    width: Math.round(72 * Preferences.sizeScale)
                    height: Preferences.sControl
                    font.pixelSize: Preferences.sBody
                    onAccepted: editor.commit()
                }
            }
        }
        Flow {
            visible: editor.measure === "distance_time"
            width: body.width
            spacing: Preferences.sGapS
            Column {
                spacing: Math.round(4 * Preferences.sizeScale)
                Caption { text: Words.distanceLabel; font.pixelSize: Preferences.sLabel }
                NumberField {
                    id: distanceField
                    objectName: "editDistance"
                    width: Math.round(72 * Preferences.sizeScale)
                    height: Preferences.sControl
                    font.pixelSize: Preferences.sBody
                    onAccepted: editor.commit()
                }
            }
            Column {
                spacing: Math.round(4 * Preferences.sizeScale)
                Caption { text: " "; font.pixelSize: Preferences.sLabel }
                Segmented {
                    prefix: "editDistanceUnit"
                    options: ["km", "mi", "m"].map(u => ({ value: u, label: Words.unitLabel(u) }))
                    current: editor.distanceUnit
                    onPicked: value => editor.distanceUnit = value
                }
            }
        }
        Column {
            visible: editor.measure === "time" || editor.measure === "distance_time"
            spacing: Math.round(4 * Preferences.sizeScale)
            Caption { text: Words.timeLabel; font.pixelSize: Preferences.sLabel }
            InputField {
                id: secondsField
                objectName: "editSeconds"
                width: Math.round(96 * Preferences.sizeScale)
                height: Preferences.sControl
                font.pixelSize: Preferences.sBody
                placeholderText: "1:30"
                onAccepted: editor.commit()
            }
        }
        Flow {
            width: body.width
            spacing: Preferences.sGapS
            Chip { objectName: "editWarmup"; text: Words.warmup; chosen: editor.warm; onToggled: editor.warm = !editor.warm }
            ActionButton { objectName: "editRemove"; compact: true; text: Words.remove; onClicked: editor.removed() }
            ActionButton { objectName: "editDone"; compact: true; text: Words.doneWord; onClicked: editor.commit() }
        }
        Problem { objectName: "editProblem"; text: editor.problem; font.pixelSize: Preferences.sLabel }
    }
}
