// Copied from Gluttony app/qml/pages/LoginPage.qml at c1ed705; the crown; the connection screen is named for the page
// tests; the facelift's split screen (SplitStage).
import QtQuick
import QtQuick.Controls
import "../logic/words.mjs" as Words
import "../logic/forms.mjs" as Forms

// Signing in, as in Pageturner. A known device never sees the form: identifyDevice is already on its way when this
// page appears, so it shows "Signing in…" until the answer says the device is new. With no server and nothing
// saved, it says the server can't be reached, with Try again. A new account also needs a sign-up key. Session hands
// it codes; the words are words.mjs's. Facelift spec §3: "Pride" and its line sit on the violet left side, and the
// form sits on the right.
SplitStage {
    id: root
    objectName: "loginPage"

    property bool wantsKey: false
    property string errorText: ""
    property bool submitted: false
    readonly property bool formReady: !Session.busy || root.submitted

    Component.onCompleted: if (form.visible) username.forceActiveFocus()

    function submit() {
        if (Session.busy)
            return
        const problem = Forms.signInProblem(username.text, password.text)
        if (problem) {
            root.errorText = problem
            return
        }
        if (root.wantsKey && key.text.trim().length === 0) {
            root.errorText = Words.enterKey
            return
        }
        root.errorText = ""
        root.submitted = true
        Session.login(username.text, password.text, root.wantsKey ? key.text : "")
    }

    Connections {
        target: Session
        function onLoginFailed(code) {
            root.errorText = Words.signInError(code)
            root.submitted = false
        }
    }

    art: [
        Text {
            objectName: "splitHeading"
            width: parent ? parent.width : implicitWidth
            horizontalAlignment: Text.AlignHCenter
            text: Words.signInTitle
            color: Preferences.textPrimary
            font.family: Preferences.headingFont
            font.weight: Font.Black
            font.pixelSize: Math.round(88 * Preferences.sizeScale)
        },
        Text {
            objectName: "loginTagline"
            width: parent ? parent.width : implicitWidth
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: Words.signInTagline
            color: Preferences.textSecondary
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sHeading
        }
    ]

    Text {
        objectName: "loginTitle"
        text: Words.signIn
        color: Preferences.textPrimary
        font.family: Preferences.headingFont
        font.pixelSize: Math.round(28 * Preferences.sizeScale)
    }

    Text {
        objectName: "signingIn"
        width: parent.width
        visible: !root.formReady && !Session.unreachable
        text: Words.signingIn
        wrapMode: Text.Wrap
        color: Preferences.textMuted
        font.family: Preferences.appFont
        font.pixelSize: Preferences.sBody
    }

    Column {
        objectName: "unreachable"
        visible: Session.unreachable
        width: parent.width
        spacing: Preferences.sGapS

        Text {
            width: parent.width
            text: Words.unreachable
            wrapMode: Text.Wrap
            color: Preferences.dangerColor
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sBody
        }
        ActionButton { text: Words.tryAgain; onClicked: Session.retry() }
    }

    Column {
        id: form
        visible: root.formReady && !Session.unreachable
        width: parent.width
        spacing: Preferences.sGapS
        onVisibleChanged: if (visible) username.forceActiveFocus()

        InputField {
            id: username
            objectName: "usernameField"
            height: Math.round(40 * Preferences.sizeScale)
            leftPadding: Math.round(12 * Preferences.sizeScale)
            font.pixelSize: Preferences.sBody
            placeholderText: Words.username
            onAccepted: password.forceActiveFocus()
        }
        InputField {
            id: password
            objectName: "passwordField"
            height: Math.round(40 * Preferences.sizeScale)
            leftPadding: Math.round(12 * Preferences.sizeScale)
            font.pixelSize: Preferences.sBody
            placeholderText: Words.password
            echoMode: TextInput.Password
            onAccepted: root.wantsKey ? key.forceActiveFocus() : root.submit()
        }
        InputField {
            id: key
            objectName: "keyField"
            visible: root.wantsKey
            height: Math.round(40 * Preferences.sizeScale)
            leftPadding: Math.round(12 * Preferences.sizeScale)
            font.pixelSize: Preferences.sBody
            placeholderText: Words.signUpKey
            onAccepted: root.submit()
        }
        CheckBox {
            id: keyBox
            objectName: "keyBox"
            text: Words.haveAKey
            checked: root.wantsKey
            onToggled: root.wantsKey = checked
            // Basic's own box is a light square, black on this ground; this one is drawn in the app's colours.
            indicator: Rectangle {
                implicitWidth: Math.round(20 * Preferences.sizeScale)
                implicitHeight: Math.round(20 * Preferences.sizeScale)
                x: keyBox.leftPadding
                y: keyBox.topPadding + (keyBox.availableHeight - height) / 2
                radius: Preferences.sControlRadius / 2
                color: Preferences.backgroundTertiary
                border.color: Preferences.borderColor
                Text {
                    anchors.centerIn: parent
                    visible: keyBox.checked
                    text: "✓"
                    color: Preferences.accentColor
                    font.pixelSize: Preferences.sBody
                    font.bold: true
                }
            }
            contentItem: Text {
                leftPadding: keyBox.indicator.width + Preferences.sGapS
                text: keyBox.text
                color: Preferences.textSecondary
                font.family: Preferences.appFont
                font.pixelSize: Preferences.sLabel
                verticalAlignment: Text.AlignVCenter
            }
        }
        Text {
            objectName: "loginError"
            visible: root.errorText.length > 0
            width: parent.width
            text: root.errorText
            wrapMode: Text.Wrap
            color: Preferences.dangerColor
            font.family: Preferences.appFont
            font.pixelSize: Preferences.sLabel
        }
        ActionButton {
            objectName: "loginButton"
            primary: true
            width: parent.width
            text: root.wantsKey ? Words.createAccount : Words.signIn
            enabled: !Session.busy || !root.submitted
            onClicked: root.submit()
        }
    }
}
