import QtQuick
import "../logic/words.mjs" as Words
import "../logic/forms.mjs" as Forms
import "../logic/units.mjs" as Units

// A set being edited in place on its card (layout L2): the measure's own fields, Warm-up, Remove and Done. What is
// typed stays here until Done, Enter, or the page's Save commits it, so moving between fields never redraws the card.
// An empty field is null; one that does not read as a number is NaN, so forms.mjs names it rather than it vanishing.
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
    property bool warm: false
    property string weightUnit: "lb"
    property string distanceUnit: "km"

    width: 300
    implicitHeight: body.implicitHeight + 24
    height: implicitHeight
    radius: Preferences.cornerRadius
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
        x: 12
        y: 12
        width: editor.width - 24
        spacing: 10

        Row {
            visible: editor.lifts
            spacing: Preferences.spacingSmall
            Column {
                spacing: 4
                Caption { text: Words.weightLabel }
                NumberField { id: weightField; objectName: "editWeight"; onAccepted: editor.commit() }
            }
            Column {
                spacing: 4
                Caption { text: " " }
                Segmented {
                    prefix: "editWeightUnit"
                    options: [{ value: "lb", label: Words.unitLabel("lb") }, { value: "kg", label: Words.unitLabel("kg") }]
                    current: editor.weightUnit
                    onPicked: value => editor.weightUnit = value
                }
            }
            Column {
                spacing: 4
                Caption { text: Words.repsLabel }
                NumberField { id: repsField; objectName: "editReps"; onAccepted: editor.commit() }
            }
        }
        Row {
            visible: editor.measure === "distance_time"
            spacing: Preferences.spacingSmall
            Column {
                spacing: 4
                Caption { text: Words.distanceLabel }
                NumberField { id: distanceField; objectName: "editDistance"; onAccepted: editor.commit() }
            }
            Column {
                spacing: 4
                Caption { text: " " }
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
            spacing: 4
            Caption { text: Words.timeLabel }
            InputField { id: secondsField; objectName: "editSeconds"; width: 96; placeholderText: "1:30"; onAccepted: editor.commit() }
        }
        Row {
            spacing: Preferences.spacingSmall
            Chip { objectName: "editWarmup"; text: Words.warmup; chosen: editor.warm; onToggled: editor.warm = !editor.warm }
            ActionButton { objectName: "editRemove"; danger: true; compact: true; text: Words.remove; onClicked: editor.removed() }
            ActionButton { objectName: "editDone"; compact: true; text: Words.doneWord; onClicked: editor.commit() }
        }
        Problem { objectName: "editProblem"; text: editor.problem }
    }
}
