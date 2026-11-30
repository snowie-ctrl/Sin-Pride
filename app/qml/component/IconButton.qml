import QtQuick
import QtQuick.Controls

// A quiet square button holding one icon: a row's × (remove), the ⋯ menu, a pencil (rename). Facelift spec §2:
// destroying things is quiet, so even a remove is muted here and red only in its confirmation.
Rectangle {
    id: button

    property url icon
    property string tip: ""
    property bool danger: false
    signal clicked()

    implicitWidth: Math.round(32 * Preferences.sizeScale)
    implicitHeight: implicitWidth
    radius: Preferences.sControlRadius
    color: mouse.containsMouse ? Preferences.backgroundTertiary : "transparent"
    opacity: enabled ? 1 : 0.45
    Accessible.role: Accessible.Button
    Accessible.name: button.tip

    TintedIcon {
        anchors.centerIn: parent
        source: button.icon
        size: Math.round(18 * Preferences.sizeScale)
        color: mouse.containsMouse ? (button.danger ? Preferences.dangerColor : Preferences.textPrimary)
                                   : Preferences.textMuted
    }

    ToolTip.visible: mouse.containsMouse && button.tip.length > 0
    ToolTip.delay: 400
    ToolTip.text: button.tip

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: button.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: button.clicked()
    }
}
