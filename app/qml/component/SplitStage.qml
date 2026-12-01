import QtQuick
import QtQuick.Controls
import QtQuick.Shapes

// The split screen that sign-in and the intro share (facelift spec §3). On the left (55%) is a deep violet ground,
// a radial glow from #3A1F7A into the page colour, with a large faint crown and whatever the page puts in `art`.
// On the right is the page's form on the page colour, `formWidth` wide, scrolling if it is taller than the window.
// The glow's inner colour is the one literal colour the spec names; everything else is a Preferences token.
Rectangle {
    id: stage

    // The left side's column: a title and a line, centred over the crown.
    property alias art: artColumn.data
    // The right side's column.
    default property alias content: formColumn.data
    property real formWidth: Math.round(360 * Preferences.sizeScale)
    // Centred on the right; false keeps the column near the top, for a page whose steps change height.
    property bool centred: true

    color: Preferences.backgroundPrimary

    Item {
        id: artSide
        objectName: "splitArt"
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: Math.round(stage.width * 0.55)
        clip: true

        Shape {
            anchors.fill: parent
            ShapePath {
                strokeWidth: -1
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: artSide.width * 0.45
                    centerY: artSide.height * 0.45
                    centerRadius: Math.max(artSide.width, artSide.height) * 0.8
                    focalX: centerX
                    focalY: centerY
                    GradientStop { position: 0; color: "#3A1F7A" }
                    GradientStop { position: 1; color: Preferences.backgroundPrimary }
                }
                startX: 0; startY: 0
                PathLine { x: artSide.width; y: 0 }
                PathLine { x: artSide.width; y: artSide.height }
                PathLine { x: 0; y: artSide.height }
                PathLine { x: 0; y: 0 }
            }
        }

        // The crown, large and faint, behind the words.
        TintedIcon {
            anchors.centerIn: parent
            source: "qrc:/images/crown.svg"
            size: Math.round(Math.min(artSide.width, artSide.height) * 0.7)
            color: Preferences.accentColor
            opacity: 0.1
        }

        Column {
            id: artColumn
            anchors.centerIn: parent
            width: artSide.width - 4 * Preferences.sGapL
            spacing: Preferences.sGapM
        }
    }

    Flickable {
        id: formSide
        anchors { left: artSide.right; right: parent.right; top: parent.top; bottom: parent.bottom }
        contentWidth: width
        contentHeight: Math.max(height, formColumn.y + formColumn.implicitHeight + 2 * Preferences.sGapL)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}

        Column {
            id: formColumn
            objectName: "splitForm"
            width: Math.min(stage.formWidth, formSide.width - 2 * Preferences.sGapL)
            x: (formSide.width - width) / 2
            y: stage.centred ? Math.max(2 * Preferences.sGapL, (formSide.height - implicitHeight) / 2)
                             : Math.max(2 * Preferences.sGapL, Math.round(formSide.height * 0.15))
            spacing: Preferences.sGapM
        }
    }
}
