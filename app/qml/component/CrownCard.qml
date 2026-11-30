import QtQuick

// One of Today's recent crowns (spec §6, layout T1): the crown, the exercise and its record, and when.
Rectangle {
    id: card

    property string name: ""
    property string record: ""
    property string when: ""

    implicitWidth: row.implicitWidth + Preferences.sGapM * 2
    implicitHeight: row.implicitHeight + Preferences.sGapL
    radius: Preferences.sRadius
    color: Preferences.backgroundSecondary
    border.width: 1
    border.color: Preferences.borderColor

    Row {
        id: row
        x: Preferences.sGapM
        anchors.verticalCenter: parent.verticalCenter
        spacing: Math.round(12 * Preferences.sizeScale)
        TintedIcon { anchors.verticalCenter: parent.verticalCenter; source: "qrc:/images/crown.svg"; size: Math.round(22 * Preferences.sizeScale); color: Preferences.goldColor }
        Column {
            spacing: Math.round(2 * Preferences.sizeScale)
            Text {
                text: card.name + "  " + card.record
                color: Preferences.textPrimary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
                font.weight: Font.DemiBold
            }
            Text {
                text: card.when
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sCaption
            }
        }
    }
}
