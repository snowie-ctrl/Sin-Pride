import QtQuick
import "../logic/words.mjs" as Words
import "../logic/logbook.mjs" as Log

// One set on a Log a workout card (layout L2): "135 × 12", with "warm-up" beside a warm-up, which also reads
// quieter. A click asks the page to edit it in place (SetEditor). A set Save found a problem in is outlined in the
// danger colour.
Rectangle {
    id: chip

    property var set: ({})
    property string measure: ""
    // The person's units, so a set entered in the other one shows its unit.
    property string units: ""
    property bool flagged: false
    signal edit()

    implicitWidth: row.implicitWidth + 28
    implicitHeight: 34
    radius: height / 2
    color: mouse.containsMouse ? Qt.lighter(Preferences.backgroundTertiary, 1.2) : Preferences.backgroundTertiary
    border.width: 1
    border.color: chip.flagged ? Preferences.dangerColor : (chip.set.warmup ? Preferences.textMuted : Preferences.borderColor)

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Text {
            id: label
            objectName: "setChipText"
            text: Log.setLabel(chip.set, chip.measure, chip.units)
            color: chip.set.warmup ? Preferences.textSecondary : Preferences.textPrimary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.fontSizeBody
        }
        Text {
            visible: chip.set.warmup === true
            anchors.baseline: label.baseline
            text: Words.warmupShort
            color: Preferences.textMuted
            font.family: Preferences.appFont
            font.pixelSize: Preferences.fontSizeCaption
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
