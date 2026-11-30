import QtQuick
import QtQuick.Controls

// The ⋯ menu: the quiet home for Delete and other rare actions (facelift spec §2).
IconButton {
    id: more

    // [{name, text, danger}]: name becomes the item's objectName and is what picked() says.
    property var items: []
    signal picked(string name)

    icon: "qrc:/images/more.svg"
    onClicked: menu.open()

    // The Menu itself, for tests: its delegates are not QObject children, so findChild cannot reach them.
    readonly property alias popupMenu: menu

    function open() { menu.open() }

    Menu {
        id: menu
        y: more.height
        Repeater {
            model: more.items
            MenuItem {
                objectName: modelData.name
                text: modelData.text
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
                contentItem: Text {
                    text: modelData.text
                    color: modelData.danger ? Preferences.dangerColor : Preferences.textPrimary
                    font: parent.font
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle { color: parent.highlighted ? Preferences.backgroundTertiary : Preferences.backgroundSecondary }
                onTriggered: more.picked(modelData.name)
            }
        }
        background: Rectangle {
            implicitWidth: Math.round(200 * Preferences.sizeScale)
            color: Preferences.backgroundSecondary
            border.color: Preferences.borderColor
            radius: Preferences.sControlRadius
        }
    }
}
