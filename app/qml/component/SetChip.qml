import QtQuick
import "../logic/words.mjs" as Words
import "../logic/logbook.mjs" as Log

// One set on a Log a workout card (layout L2): "135 × 12", with "warm-up" beside a warm-up, which also reads
// quieter. A click asks the page to edit it in place (SetEditor). A set Save found a problem in is outlined in the
// danger colour. Facelift spec §3: bigger, with 15px numbers and more room; §2: a changed chip flashes briefly in
// accentSubtle (the page calls flash() when an edit changed it).
Rectangle {
    id: chip

    property var set: ({})
    property string measure: ""
    // The person's units, so a set entered in the other one shows its unit.
    property string units: ""
    property bool flagged: false
    // How many times this chip has flashed, so the page tests can see a flash without timing it.
    property int flashes: 0
    signal edit()

    function flash() {
        chip.flashes += 1
        pulse.restart()
    }

    implicitWidth: row.implicitWidth + Math.round(32 * Preferences.sizeScale)
    implicitHeight: Math.round(38 * Preferences.sizeScale)
    radius: height / 2
    color: mouse.containsMouse ? Qt.lighter(Preferences.backgroundTertiary, 1.2) : Preferences.backgroundTertiary
    border.width: 1
    border.color: chip.flagged ? Preferences.dangerColor : (chip.set.warmup ? Preferences.textMuted : Preferences.borderColor)

    // The flash: accentSubtle over the chip, up and away in 200ms, never repeating on its own.
    Rectangle {
        id: glow
        objectName: "setChipFlash"
        anchors.fill: parent
        radius: parent.radius
        color: Preferences.accentSubtle
        opacity: 0
    }
    SequentialAnimation {
        id: pulse
        NumberAnimation { target: glow; property: "opacity"; to: 1; duration: 60; easing.type: Easing.OutCubic }
        NumberAnimation { target: glow; property: "opacity"; to: 0; duration: 140; easing.type: Easing.OutCubic }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Math.round(6 * Preferences.sizeScale)
        Text {
            id: label
            objectName: "setChipText"
            text: Log.setLabel(chip.set, chip.measure, chip.units)
            color: chip.set.warmup ? Preferences.textSecondary : Preferences.textPrimary
            font.family: Preferences.appFont
            font.pixelSize: Math.round(15 * Preferences.sizeScale)
            font.features: { "tnum": 1 }
        }
        Text {
            visible: chip.set.warmup === true
            anchors.baseline: label.baseline
            text: Words.warmupShort
            color: Preferences.textMuted
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sCaption
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: chip.edit()
    }
}
