import QtQuick

// A section's small capital label: NEXT UP, THIS WEEK, RECENT CROWNS.
Text {
    font.family: Preferences.appFont
    font.pixelSize: Preferences.sEyebrow
    font.capitalization: Font.AllUppercase
    font.letterSpacing: 1.6 * Preferences.sizeScale
    color: Preferences.textMuted
}
