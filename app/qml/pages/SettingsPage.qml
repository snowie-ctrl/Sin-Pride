import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/forms.mjs" as Forms

// Settings (spec §6; facelift spec §3): grouped cards side by side, two across on the laptop and three once the size
// step makes the window wide. Training (each pick saves at once), Your equipment (a switch per piece, all on until the
// person turns off what they don't have), Account with the devices that sign in by themselves, and the Look. Every
// word of a refusal comes from Words.saveProblem, so the page never words an error itself.
Rectangle {
    id: root
    objectName: "settingsPage"

    color: Preferences.backgroundPrimary

    // The equipment words in the server's order (prideCatalog.EQUIPMENT): a save sends the whole list in this order.
    readonly property var equipmentWords: ["barbell", "dumbbell", "kettlebell", "machine", "cable", "bands",
                                           "bodyweight", "bench", "pull-up bar", "other"]
    readonly property var profile: Profile.profile
    // Why something about a device failed, in words; set by a failure, cleared once the list is fresh.
    property string accountProblem: ""
    property string profileProblem: ""

    function show(value) { return value === undefined ? "" : String(value) }

    // The increment box whose value was last sent, so only its typed text is let go once the save is answered.
    property var sentBox: null

    // `box` keeps what was typed until the server has it: another save (units, equipment) changes the profile too,
    // and must not put the old value back over an increment that was typed but not saved (spec §8).
    function saveIncrement(field, text, current, box) {
        const problem = Forms.incrementProblem(text)
        if (problem.length) {
            root.profileProblem = problem
            return
        }
        const value = Forms.parseNumber(text)
        root.profileProblem = ""
        // Leaving a field alone must not send anything.
        if (value !== current) {
            const changes = {}
            changes[field] = value
            root.sentBox = box
            Profile.save(changes)
        } else {
            box.dirty = false
        }
    }

    function toggleEquipment(word) {
        const have = root.profile.equipment || []
        const next = root.equipmentWords.filter(w => w === word ? have.indexOf(w) < 0 : have.indexOf(w) >= 0)
        Profile.save({ equipment: next })
    }

    function signInDate(iso) {
        return iso ? Words.lastSignIn + " " + Qt.formatDate(new Date(iso), "d MMM yyyy") : Words.neverSignedIn
    }

    Component.onCompleted: Session.loadDevices()

    Connections {
        target: Session
        function onAccountFailed(what, code) { root.accountProblem = Words.deviceError(code) }
        function onDevicesChanged() {
            if (Session.devicesError.length === 0 && !Session.devicesLoading)
                root.accountProblem = ""
        }
    }

    Connections {
        target: Profile
        function onFailed(code, field) {
            root.profileProblem = Words.saveProblem(code, field)
            root.sentBox = null
            savedNote.visible = false
        }
        function onSaved() {
            if (root.sentBox)
                root.sentBox.dirty = false
            root.sentBox = null
            root.profileProblem = ""
            savedNote.visible = true
            savedTimer.restart()
        }
    }

    PageColumn {
        id: page
        anchors.fill: parent
        ScrollBar.vertical: ScrollBar {}

        // The title, with "Saved" beside it for a moment after a pick reaches the server.
        Row {
            spacing: Preferences.sGapL

            Text {
                objectName: "settingsTitle"
                text: Words.settingsTitle
                color: Preferences.textPrimary
                font.family: Preferences.headingFont
                font.pixelSize: Preferences.sTitle
            }
            Text {
                id: savedNote
                objectName: "settingsSaved"
                anchors.verticalCenter: parent.verticalCenter
                visible: false
                text: Words.settingsSaved
                color: Preferences.successColor
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sLabel
                Timer { id: savedTimer; interval: 2500; onTriggered: savedNote.visible = false }
            }
        }

        // A refused setting, from any card: the equipment card's refusals land here too.
        Problem {
            objectName: "settingsError"
            text: root.profileProblem
            font.pixelSize: Preferences.sLabel
        }

        // The cards. Placed by hand rather than reparented, so the order never depends on which binding runs first:
        // two across, Training and Look on the left, equipment and Account on the right; three across, Training,
        // equipment and Account, with Look under Account.
        Item {
            id: cards
            width: parent.width

            readonly property int columns: Preferences.sizeScale > 1 ? 3 : 2
            readonly property real gap: Preferences.sGapL
            readonly property real cardWidth: (width - (columns - 1) * gap) / columns

            height: Math.max(training.y + training.height, equipment.y + equipment.height,
                             account.y + account.height, look.y + look.height)

            // ---- Training ----
            Card {
                id: training
                objectName: "settingsTraining"
                title: Words.trainingTitle
                x: 0
                y: 0
                width: cards.cardWidth

                NotLoaded { retry: true }

                Column {
                    width: parent.width
                    spacing: Preferences.sGapM
                    visible: Profile.loaded

                    SettingRow {
                        label: Words.unitsTitle
                        Segmented {
                            prefix: "units"
                            options: [{ value: "lb", label: Words.unitsLabel("lb") }, { value: "kg", label: Words.unitsLabel("kg") }]
                            current: root.profile.units
                            onPicked: value => Profile.save({ units: value })
                        }
                    }

                    SettingRow {
                        label: Words.incrementsTitle
                        hint: Words.incrementsHint
                        Row {
                            spacing: Preferences.sGapM
                            Column {
                                spacing: Math.round(4 * Preferences.sizeScale)
                                Caption { text: Words.upperIncrement; font.pixelSize: Preferences.sLabel }
                                InputField {
                                    id: upperBox
                                    objectName: "upperIncrementField"
                                    width: Math.round(96 * Preferences.sizeScale)
                                    height: Math.round(40 * Preferences.sizeScale)
                                    leftPadding: Math.round(12 * Preferences.sizeScale)
                                    font.pixelSize: Preferences.sBody
                                    // True from the first keystroke until the server has the value.
                                    property bool dirty: false
                                    onTextEdited: dirty = true
                                    onEditingFinished: root.saveIncrement("upperIncrement", text, root.profile.upperIncrement, upperBox)
                                }
                                // A Binding, not a `text:` binding, and idle while the box holds something unsaved.
                                Binding {
                                    target: upperBox
                                    property: "text"
                                    value: root.show(root.profile.upperIncrement)
                                    when: !upperBox.dirty
                                }
                            }
                            Column {
                                spacing: Math.round(4 * Preferences.sizeScale)
                                Caption { text: Words.lowerIncrement; font.pixelSize: Preferences.sLabel }
                                InputField {
                                    id: lowerBox
                                    objectName: "lowerIncrementField"
                                    width: Math.round(96 * Preferences.sizeScale)
                                    height: Math.round(40 * Preferences.sizeScale)
                                    leftPadding: Math.round(12 * Preferences.sizeScale)
                                    font.pixelSize: Preferences.sBody
                                    // True from the first keystroke until the server has the value.
                                    property bool dirty: false
                                    onTextEdited: dirty = true
                                    onEditingFinished: root.saveIncrement("lowerIncrement", text, root.profile.lowerIncrement, lowerBox)
                                }
                                // A Binding, not a `text:` binding, and idle while the box holds something unsaved.
                                Binding {
                                    target: lowerBox
                                    property: "text"
                                    value: root.show(root.profile.lowerIncrement)
                                    when: !lowerBox.dirty
                                }
                            }
                        }
                    }

                    SettingRow {
                        label: Words.goalTitle
                        Segmented {
                            prefix: "goal"
                            options: ["strength", "muscle", "general"].map(g => ({ value: g, label: Words.goalLabel(g) }))
                            current: root.profile.goal
                            onPicked: value => Profile.save({ goal: value })
                        }
                    }

                    SettingRow {
                        label: Words.daysPerWeekTitle
                        Segmented {
                            prefix: "days"
                            options: [2, 3, 4, 5, 6].map(d => ({ value: d, label: String(d) }))
                            current: root.profile.daysPerWeek
                            onPicked: value => Profile.save({ daysPerWeek: value })
                        }
                    }

                    SettingRow {
                        label: Words.weekStartTitle
                        Segmented {
                            prefix: "weekStart"
                            options: [{ value: "mon", label: Words.weekdayLong(0) }, { value: "sun", label: Words.weekdayLong(6) }]
                            current: root.profile.weekStart
                            onPicked: value => Profile.save({ weekStart: value })
                        }
                    }
                }

                // Shown even when the profile can't be loaded: the replay changes nothing until a starter is adopted.
                SettingRow {
                    label: Words.replayIntro
                    hint: Words.replayHint
                    ActionButton {
                        objectName: "replayIntro"
                        text: Words.showIntro
                        onClicked: Nav.navigateTo("intro-page")
                    }
                }
            }

            // ---- Your equipment ----
            Card {
                id: equipment
                objectName: "settingsEquipment"
                title: Words.equipmentTitleSettings
                x: cards.cardWidth + cards.gap
                y: 0
                width: cards.cardWidth

                Caption {
                    objectName: "equipmentAllOn"
                    width: parent.width
                    text: Words.equipmentAllOn
                    muted: true
                    font.pixelSize: Preferences.sLabel
                }

                NotLoaded { retry: false }

                Grid {
                    id: equipmentGrid
                    visible: Profile.loaded
                    width: parent.width
                    columns: 2
                    columnSpacing: Preferences.sGapL
                    rowSpacing: Math.round(4 * Preferences.sizeScale)

                    Repeater {
                        model: root.equipmentWords
                        EquipmentSwitch {
                            objectName: "equipment-" + modelData
                            width: (equipmentGrid.width - equipmentGrid.columnSpacing) / 2
                            text: Words.valueLabel("equipment", modelData)
                            chosen: (root.profile.equipment || []).indexOf(modelData) >= 0
                            onToggled: root.toggleEquipment(modelData)
                        }
                    }
                }
            }

            // ---- Account ----
            Card {
                id: account
                objectName: "settingsAccount"
                title: Words.accountTitle
                x: cards.columns === 3 ? 2 * (cards.cardWidth + cards.gap) : cards.cardWidth + cards.gap
                y: cards.columns === 3 ? 0 : equipment.height + cards.gap
                width: cards.cardWidth

                Text {
                    width: parent.width
                    text: Words.signedInAs + " " + Session.username
                    elide: Text.ElideRight
                    color: Preferences.textPrimary
                    font.family: Preferences.appFont
                    font.pixelSize: Preferences.sBody
                }

                Eyebrow { text: Words.devicesTitle }

                Repeater {
                    model: Session.devices
                    Item {
                        objectName: "deviceRow"
                        width: parent.width
                        height: Math.max(deviceText.implicitHeight, Math.round(44 * Preferences.sizeScale))

                        Column {
                            id: deviceText
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: parent.width - (signOutSlot.active ? signOutSlot.width + Preferences.sGapM : 0)
                            spacing: Math.round(2 * Preferences.sizeScale)

                            // This device by name, with its short id beneath; another device by its short id, with
                            // its last sign-in beneath.
                            Text {
                                objectName: "deviceName"
                                width: parent.width
                                elide: Text.ElideRight
                                text: modelData.current ? Words.thisDevice : modelData.label
                                color: Preferences.textPrimary
                                font.family: Preferences.appFont
                                font.pixelSize: Preferences.sBody
                            }
                            Text {
                                objectName: "deviceDetail"
                                width: parent.width
                                elide: Text.ElideRight
                                text: modelData.current ? modelData.label : root.signInDate(modelData.lastSignIn)
                                color: Preferences.textMuted
                                font.family: Preferences.appFont
                                font.pixelSize: Preferences.sLabel
                            }
                        }
                        // Never on this device's own row: signing it out is Sign out's job. A Loader, so that row
                        // has no such button at all.
                        Loader {
                            id: signOutSlot
                            active: !modelData.current
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            sourceComponent: ActionButton {
                                objectName: "removeDevice"
                                text: Words.removeDevice
                                danger: true
                                onClicked: Session.removeDevice(modelData.id)
                            }
                        }
                    }
                }

                Problem {
                    objectName: "devicesError"
                    font.pixelSize: Preferences.sLabel
                    text: root.accountProblem.length ? root.accountProblem
                          : (Session.devicesError.length ? Words.deviceError(Session.devicesError) : "")
                }
            }

            // ---- Look ----
            Card {
                id: look
                objectName: "settingsLook"
                title: Words.lookTitle
                x: cards.columns === 3 ? 2 * (cards.cardWidth + cards.gap) : 0
                y: cards.columns === 3 ? account.height + cards.gap : training.height + cards.gap
                width: cards.cardWidth

                SettingRow {
                    label: Words.lookLabel
                    ActionButton {
                        objectName: "resetLook"
                        text: Words.resetLook
                        onClicked: Preferences.resetAll()
                    }
                }
            }
        }
    }

    // A card: its heading in Cinzel, holding whatever the section puts inside.
    component Card: Rectangle {
        id: card

        property string title: ""
        default property alias content: body.data

        height: body.implicitHeight + 2 * Preferences.sGapL
        radius: Preferences.sRadius
        color: Preferences.backgroundSecondary
        border.color: Preferences.borderColor

        Column {
            id: body
            x: Preferences.sGapL
            y: Preferences.sGapL
            width: card.width - 2 * Preferences.sGapL
            spacing: Preferences.sGapM

            Text {
                width: parent.width
                text: card.title
                elide: Text.ElideRight
                color: Preferences.textPrimary
                font.family: Preferences.headingFont
                font.pixelSize: Preferences.sCardTitle
            }
        }
    }

    // One setting: the label (and its hint beneath, muted) on the left, the control on the right. The label gets
    // what the control leaves, so a long label wraps instead of running under its control.
    component SettingRow: Item {
        id: row

        property string label: ""
        property string hint: ""
        default property alias control: slot.data

        width: parent ? parent.width : 0
        implicitHeight: Math.max(labels.implicitHeight, slot.height)
        height: implicitHeight

        Column {
            id: labels
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            width: Math.max(0, row.width - slot.width - (slot.width > 0 ? Preferences.sGapM : 0))
            spacing: Math.round(2 * Preferences.sizeScale)

            Text {
                width: parent.width
                text: row.label
                wrapMode: Text.WordWrap
                color: Preferences.textPrimary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sBody
            }
            Text {
                visible: row.hint.length > 0
                width: parent.width
                text: row.hint
                wrapMode: Text.WordWrap
                color: Preferences.textMuted
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sLabel
            }
        }

        Item {
            id: slot
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: childrenRect.width
            height: childrenRect.height
        }
    }

    // A piece of equipment: its name and a switch, the whole row a click target. Named equipment-<word> by the page.
    component EquipmentSwitch: Rectangle {
        id: piece

        property string text: ""
        property bool chosen: false
        signal toggled()

        height: Math.round(40 * Preferences.sizeScale)
        radius: Preferences.sControlRadius
        color: pieceMouse.containsMouse ? Preferences.backgroundTertiary : "transparent"
        Accessible.role: Accessible.CheckBox
        Accessible.name: piece.text
        Accessible.checkable: true
        Accessible.checked: piece.chosen

        Text {
            anchors {
                left: parent.left; leftMargin: Preferences.sGapS
                right: track.left; rightMargin: Preferences.sGapS
                verticalCenter: parent.verticalCenter
            }
            text: piece.text
            elide: Text.ElideRight
            color: piece.chosen ? Preferences.textPrimary : Preferences.textSecondary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }

        Rectangle {
            id: track
            anchors { right: parent.right; rightMargin: Preferences.sGapS; verticalCenter: parent.verticalCenter }
            width: Math.round(36 * Preferences.sizeScale)
            height: Math.round(20 * Preferences.sizeScale)
            radius: height / 2
            color: piece.chosen ? Preferences.accentColor : Preferences.backgroundTertiary
            border.color: piece.chosen ? Preferences.accentColor : Preferences.borderColor

            Rectangle {
                readonly property int inset: Math.round(2 * Preferences.sizeScale)
                width: height
                height: track.height - 2 * inset
                radius: height / 2
                y: inset
                x: piece.chosen ? track.width - width - inset : inset
                color: Preferences.textPrimary
                Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
            }
        }

        MouseArea {
            id: pieceMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: piece.toggled()
        }
    }

    // What a card shows while the profile isn't here: "…", or that it can't be loaded (with Try again where asked).
    component NotLoaded: Column {
        property bool retry: false

        visible: !Profile.loaded
        width: parent ? parent.width : 0
        spacing: Preferences.sGapS

        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: Profile.error.length ? Words.profileUnavailable : "…"
            color: Preferences.textSecondary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }
        ActionButton {
            visible: parent.retry && Profile.error.length > 0
            text: Words.tryAgain
            onClicked: Profile.load()
        }
    }
}
