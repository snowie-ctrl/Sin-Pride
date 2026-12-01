import QtQuick

// A small round label: "Active", "Next up". Gold only when it marks a crown or a suggestion.
Rectangle {
    id: pill
    property string text: ""
    property string tone: "accent"
    readonly property color ink: tone === "gold" ? Preferences.goldColor : Preferences.accentColor

    implicitWidth: label.implicitWidth + Preferences.sGapM
    implicitHeight: label.implicitHeight + Math.round(6 * Preferences.sizeScale)
    radius: height / 2
    color: Preferences.accentSubtle
    border.color: pill.ink

    Text {
        id: label
        anchors.centerIn: parent
        text: pill.text
        color: pill.ink
        font.family: Preferences.appFont
        font.pixelSize: Preferences.sCaption
    }
}
