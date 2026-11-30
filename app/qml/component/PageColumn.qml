import QtQuick

// A page's scrolling column, centred and capped at sMaxContent (facelift spec §1), so nothing stretches across a
// 27" window. Pages put their sections inside; the Today and Catalog pages lay out their own columns instead.
Flickable {
    id: page

    default property alias contents: column.data
    readonly property real margin: Preferences.sGapL * 2
    readonly property real columnWidth: Math.min(width - 2 * margin, Preferences.sMaxContent)
    property alias flick: page

    contentWidth: width
    contentHeight: column.implicitHeight + Preferences.sGapL * 3
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
        id: column
        x: (page.width - page.columnWidth) / 2
        y: Preferences.sGapL * 1.5
        width: page.columnWidth
        spacing: Preferences.sGapL
    }
}
