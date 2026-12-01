import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words

// The catalog (spec §6; facelift spec §3, Catalog): the filter panel on the left; beside it the heading row (the title,
// how many exercises are shown, Add my own exercise and a field that narrows by name) and the tiles. The tiles fill the
// row: as many columns as fit at the minimum tile width (Preferences.sTile), at most 6, each growing to share what is
// left, so they stay large on a 27". The page's content cap doesn't apply here. Everything reads the copy on this
// device, so it works with no server. With no copy at all it says so (and, with no server either, that Pride can't be
// reached), and offers Try again.
Rectangle {
    id: root
    objectName: "catalogPage"

    color: Preferences.backgroundPrimary

    readonly property bool empty: ExerciseStore.count === 0
    // With no server answering, nothing is on its way to settle the catalog, so waiting for a first answer would
    // never end: the page says what is true (the catalog isn't here, and the server is away) and offers Try again.
    readonly property bool away: !Session.online || Session.offline
    // The catalog's first answer is still to come.
    readonly property bool gathering: ExerciseStore.loading || (!ExerciseStore.settled && !root.away)

    // The room under a tile's picture: two lines of name, one of caption, and ExerciseTile's padding (10 + 4 + 10).
    FontMetrics {
        id: nameMetrics
        font.family: Preferences.appFont
        font.pixelSize: Preferences.sName
        font.weight: Font.DemiBold
    }
    FontMetrics {
        id: captionMetrics
        font.family: Preferences.appFont
        font.pixelSize: Preferences.sCaption
    }
    readonly property int tileTextHeight: Math.ceil(nameMetrics.height * 2 + captionMetrics.height)
                                          + Math.round(24 * Preferences.sizeScale)

    // A new exercise opens on its own page.
    OwnExerciseForm {
        id: ownForm
        onCreated: id => {
            Catalog.open(id)
            Nav.navigateTo("exercise-page")
        }
    }

    FilterPanel {
        id: panel
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: Math.round(280 * Preferences.sizeScale)
        visible: !root.empty
    }

    Item {
        id: main
        anchors {
            left: panel.visible ? panel.right : parent.left
            right: parent.right
            top: parent.top
            bottom: parent.bottom
            leftMargin: Preferences.sGapL
            rightMargin: Preferences.sGapL
            topMargin: Math.round(Preferences.sGapL * 1.5)
        }

        // The title and count on the left, Add my own exercise and the name field on the right; when the window is too
        // narrow for one line, the two controls go under the title.
        Item {
            id: heading
            objectName: "catalogHeading"
            anchors { left: parent.left; right: parent.right; top: parent.top }
            readonly property bool oneLine: width >= titleRow.implicitWidth + controls.implicitWidth + Preferences.sGapL
            height: oneLine ? Math.max(titleRow.height, controls.height)
                            : titleRow.height + Preferences.sGapM + controls.height

            Row {
                id: titleRow
                anchors { left: parent.left; top: parent.top }
                spacing: Preferences.sGapM

                Text {
                    id: title
                    objectName: "catalogTitle"
                    text: Words.catalogTitle
                    color: Preferences.textPrimary
                    font.family: Preferences.headingFont
                    font.pixelSize: Preferences.sTitle
                }

                Text {
                    objectName: "catalogCount"
                    anchors.baseline: title.baseline
                    visible: !root.empty
                    text: Words.shownOf(Catalog.results.length, Catalog.shownCount)
                    color: Preferences.textMuted
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sLabel
                }
            }

            Row {
                id: controls
                x: heading.oneLine ? heading.width - width : 0
                y: heading.oneLine ? Math.round((titleRow.height - height) / 2) : titleRow.height + Preferences.sGapM
                spacing: Preferences.sGapM

                ActionButton {
                    objectName: "addOwnExercise"
                    anchors.verticalCenter: parent.verticalCenter
                    text: Words.addOwnExercise
                    onClicked: ownForm.openNew()
                }

                InputField {
                    id: filterField
                    objectName: "catalogFilterField"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.round(280 * Preferences.sizeScale)
                    height: Preferences.sControl
                    leftPadding: Math.round(12 * Preferences.sizeScale)
                    font.pixelSize: Preferences.sBody
                    visible: !root.empty
                    placeholderText: Words.catalogFilter
                    text: Catalog.text
                    onTextEdited: Catalog.setText(text)
                }
            }
        }

        // Reset (or a grab's start text) changes the catalog's text from outside the field.
        Connections {
            target: Catalog
            function onResultsChanged() {
                if (filterField.text !== Catalog.text)
                    filterField.text = Catalog.text
            }
        }

        // The grid reaches one gap past the right edge, so each cell is a tile plus its gap and the row ends flush.
        GridView {
            id: grid
            objectName: "catalogGrid"

            readonly property int gap: Preferences.sGapM
            readonly property int columns: Math.max(1, Math.min(6, Math.floor(width / (Preferences.sTile + gap))))
            readonly property int tileWidth: cellWidth - gap
            readonly property int tileHeight: Preferences.sGapS + Math.round((tileWidth - 2 * Preferences.sGapS) * 0.75)
                                              + root.tileTextHeight

            anchors {
                left: parent.left
                right: parent.right
                rightMargin: -gap
                top: heading.bottom
                topMargin: Preferences.sGapL
                bottom: parent.bottom
            }
            visible: !root.empty && count > 0
            clip: true
            cellWidth: Math.floor(width / columns)
            cellHeight: tileHeight + gap
            bottomMargin: Preferences.sGapL
            boundsBehavior: Flickable.StopAtBounds
            model: Catalog.results
            delegate: ExerciseTile {
                required property var modelData
                width: grid.tileWidth
                height: grid.tileHeight
                exercise: modelData
                onOpened: id => {
                    Catalog.open(id)
                    Nav.navigateTo("exercise-page")
                }
            }
            ScrollBar.vertical: ScrollBar {}
        }

        Text {
            objectName: "nothingMatches"
            anchors.centerIn: grid
            visible: !root.empty && Catalog.results.length === 0
            text: Words.nothingMatches
            color: Preferences.textMuted
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }

        Text {
            objectName: "catalogLoading"
            anchors.centerIn: parent
            visible: root.empty && root.gathering
            text: Words.catalogLoading
            color: Preferences.textMuted
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }

        Column {
            objectName: "catalogUnavailable"
            anchors.centerIn: parent
            width: Math.min(parent.width, Math.round(420 * Preferences.sizeScale))
            visible: root.empty && !root.gathering
            spacing: Preferences.sGapM

            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: Words.catalogUnavailable + (root.away ? " " + Words.catalogOffline : "")
                color: Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }
            ActionButton {
                objectName: "catalogRetry"
                anchors.horizontalCenter: parent.horizontalCenter
                text: Words.tryAgain
                onClicked: Session.offline ? Session.retry() : ExerciseStore.refresh()
            }
        }
    }
}
