import QtQuick
import QtQuick.Controls
import "logic/words.mjs" as Words

// The app around its pages: the side rail and the page beside it. The rail holds Today, Programs, Catalog and
// Progress at the top, with Settings and Sign out at the foot. Pages are swapped by name, and a
// new shell starts on Nav.currentPage. While the server cannot be reached, a banner at the top of the page area says so.
Rectangle {
    id: root
    objectName: "navShell"

    color: Preferences.backgroundPrimary

    property string currentPage: ""
    // The last page that is not an exercise, which the Exercise page's Back returns to. A routine counts as a list
    // page, so Back from an exercise opened there returns to it.
    property string lastListPage: "catalog-page"

    // Each page adds its own entry here.
    readonly property var pageComponents: ({ "today-page": todayPage, "catalog-page": catalogPage, "exercise-page": exercisePage,
                                         "settings-page": settingsPage,
                                         "programs-page": programsPage, "routine-page": routinePage, "log-page": logPage,
                                         "progress-page": progressPage })
    readonly property string startPage: root.pageComponents[Nav.currentPage] !== undefined ? Nav.currentPage : "catalog-page"

    Component.onCompleted: {
        root.currentPage = root.startPage
        if (root.startPage !== "exercise-page")
            root.lastListPage = root.startPage
    }

    Connections {
        target: Nav
        function onChangePage(page) {
            if (root.pageComponents[page] === undefined)
                return
            if (page !== "exercise-page")
                root.lastListPage = page
            root.currentPage = page
        }
    }

    Component { id: todayPage; TodayPage {} }
    Component { id: programsPage; ProgramsPage {} }
    Component { id: routinePage; RoutinePage {} }
    Component { id: logPage; LogPage {} }
    Component { id: progressPage; ProgressPage {} }
    Component { id: catalogPage; CatalogPage {} }
    Component { id: settingsPage; SettingsPage {} }
    Component { id: exercisePage; ExercisePage { onBackRequested: Nav.navigateTo(root.lastListPage) } }

    Rectangle {
        id: rail
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        width: Preferences.sRail
        color: Preferences.backgroundSecondary

        Column {
            anchors { top: parent.top; topMargin: Preferences.sGapM; horizontalCenter: parent.horizontalCenter }
            spacing: Preferences.sGapS

            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                source: "qrc:/icons/prideAppIcon.png"
                sourceSize: Qt.size(Math.round(40 * Preferences.sizeScale), Math.round(40 * Preferences.sizeScale))
                width: Math.round(40 * Preferences.sizeScale)
                height: Math.round(40 * Preferences.sizeScale)
                fillMode: Image.PreserveAspectFit
            }
            Item { width: 1; height: Preferences.sGapS }
            RailButton {
                objectName: "railToday"
                label: Words.navToday
                pageTag: "today-page"
                alsoOn: Workouts.editingId > 0 ? "" : "log-page"
                iconSource: "qrc:/images/today.svg"
                onActivated: Nav.navigateTo("today-page")
            }
            RailButton {
                objectName: "railPrograms"
                label: Words.navPrograms
                pageTag: "programs-page"
                alsoOn: "routine-page"
                iconSource: "qrc:/images/programs.svg"
                onActivated: Nav.navigateTo("programs-page")
            }
            RailButton {
                objectName: "railCatalog"
                label: Words.navCatalog
                pageTag: "catalog-page"
                iconSource: "qrc:/images/catalog.svg"
                onActivated: Nav.navigateTo("catalog-page")
            }
            RailButton {
                objectName: "railProgress"
                label: Words.navProgress
                pageTag: "progress-page"
                alsoOn: Workouts.editingId > 0 ? "log-page" : ""
                iconSource: "qrc:/images/progress.svg"
                onActivated: Nav.navigateTo("progress-page")
            }
        }

        Column {
            anchors { bottom: parent.bottom; bottomMargin: Preferences.sGapM; horizontalCenter: parent.horizontalCenter }
            spacing: Preferences.sGapS

            RailButton {
                objectName: "railSettings"
                label: Words.navSettings
                pageTag: "settings-page"
                iconSource: "qrc:/images/settings.svg"
                onActivated: Nav.navigateTo("settings-page")
            }
            Rectangle {
                width: Math.round(40 * Preferences.sizeScale)
                height: 1
                color: Preferences.borderColor
                anchors.horizontalCenter: parent.horizontalCenter
            }
            RailButton {
                objectName: "railSignOut"
                label: Words.signOut
                iconSource: "qrc:/images/signout.svg"
                onActivated: Session.logout()
            }
        }
    }

    Rectangle {
        id: banner
        objectName: "offlineBanner"
        visible: !Session.online
        anchors { left: rail.right; right: parent.right; top: parent.top }
        height: visible ? Math.round(32 * Preferences.sizeScale) : 0
        color: Preferences.accentSubtle

        Text {
            anchors.centerIn: parent
            text: Words.offline
            color: Preferences.textPrimary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sCaption
        }
    }

    Loader {
        id: pageLoader
        anchors { left: rail.right; right: parent.right; top: banner.bottom; bottom: parent.bottom }
        sourceComponent: root.pageComponents[root.currentPage] || null
        onLoaded: { if (pageLoader.item) arrive.restart() }
        ParallelAnimation {
            id: arrive
            NumberAnimation { target: pageLoader.item; property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.OutCubic }
            NumberAnimation { target: pageLoader.item; property: "y"; from: 8; to: 0; duration: 180; easing.type: Easing.OutCubic }
        }
    }

    // An icon with its label underneath. (Gluttony's NavShell at c1ed705.)
    component RailButton: Rectangle {
        id: button

        property string label: ""
        property string pageTag: ""
        // A second page that lights this button too (the routine editor belongs to Programs).
        property string alsoOn: ""
        property url iconSource
        readonly property bool selected: pageTag.length > 0
                                         && (root.currentPage === pageTag || root.currentPage === alsoOn
                                             || (root.currentPage === "exercise-page"
                                                 && (root.lastListPage === pageTag || root.lastListPage === alsoOn)))
        signal activated()

        width: Math.round(68 * Preferences.sizeScale)
        height: Math.round(58 * Preferences.sizeScale)
        radius: Preferences.sRadius
        color: button.selected ? Preferences.accentSubtle
                               : (mouse.containsMouse ? Preferences.backgroundTertiary : "transparent")

        Column {
            anchors.centerIn: parent
            spacing: Math.round(4 * Preferences.sizeScale)
            TintedIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                source: button.iconSource
                size: Math.round(22 * Preferences.sizeScale)
                color: button.selected ? Preferences.accentColor : Preferences.textMuted
            }
            Text {
                objectName: "railLabel"
                anchors.horizontalCenter: parent.horizontalCenter
                text: button.label
                color: button.selected ? Preferences.textPrimary : Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Math.round(11 * Preferences.sizeScale)
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.activated()
        }
    }
}
