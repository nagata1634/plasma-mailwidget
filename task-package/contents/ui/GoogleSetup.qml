import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

// Shown when no Google key is in the wallet yet: how to make one, and fields to enter it.
// The values go to the helper in the body of a local request only, and are kept (in the wallet) only after Google accepted them.
QQC2.ScrollView {
    id: setup
    required property string service // "tasks", "mail" or "calendar"
    required property var status     // { state, setup: { state, error } } from the helper
    required property var request    // (method, path, body, done)
    readonly property var step: status?.setup ?? ({ state: "idle", error: "" })
    readonly property bool waiting: step.state === "waiting"
    property string problem: ""
    readonly property string api: ({ mail: "gmail.googleapis.com", tasks: "tasks.googleapis.com", calendar: "calendar-json.googleapis.com" })[service]
    property string extra: "" // one more line at the end
    contentWidth: availableWidth

    function errorText(e) {
        return ({
            bad_id: i18n("The client ID looks wrong. It ends with .apps.googleusercontent.com"),
            bad_secret: i18n("The client secret looks wrong."),
            bad_client: i18n("Google did not accept the ID and secret. Check both."),
            denied: i18n("The permission was not given. Nothing was saved."),
            timeout: i18n("No answer from the browser. Try again."),
            scope: i18n("The permission was incomplete. Leave the box ticked on Google's page."),
            api_off: i18n("The API is not enabled in your project. Do step 2, wait a minute and try again."),
            store: i18n("Could not save to the wallet. Open the wallet and try again."),
            network: i18n("Could not reach Google. Try again."),
        })[e] ?? (e ? i18n("It did not work (%1).", e) : "")
    }
    function start() {
        problem = ""
        request("POST", "/google/setup", { service: service, client_id: idField.text.trim(), client_secret: secretField.text.trim() }, (x) => {
            let d = {}
            try { d = JSON.parse(x.responseText) } catch (e) {}
            if (x.status === 200 && String(d.url).startsWith("https://accounts.google.com/")) {
                secretField.clear()
                Qt.openUrlExternally(d.url)
            } else {
                problem = errorText(d.error ?? "network")
            }
        })
    }

    ColumnLayout {
        width: setup.availableWidth
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents.Label {
            Layout.fillWidth: true
            font.bold: true
            wrapMode: Text.WordWrap
            text: setup.status?.state === "locked" ? i18n("The wallet is closed")
                : setup.service === "mail" ? i18n("Connect to Gmail") : setup.service === "tasks" ? i18n("Connect to Google Tasks") : i18n("Connect to Google Calendar")
        }

        // the key is there but cannot be read: do not ask for it again
        PlasmaComponents.Label {
            visible: setup.status?.state === "locked"
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: i18n("The key was saved before but cannot be read now. Open the wallet, then press the button.")
        }
        PlasmaComponents.Button {
            visible: setup.status?.state === "locked"
            text: i18n("Read again")
            onClicked: setup.request("POST", "/google/retry", { service: setup.service }, null)
        }

        ColumnLayout {
            visible: setup.status?.state === "missing" && !setup.waiting
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing
            Repeater {
                model: [
                    { text: i18n("1. Make a project in Google Cloud"), url: "https://console.cloud.google.com/projectcreate" },
                    { text: i18n("2. Enable the API"), url: "https://console.cloud.google.com/apis/library/" + setup.api },
                    { text: i18n("3. Set up the consent screen and add yourself as a user"), url: "https://console.cloud.google.com/auth/overview" },
                    { text: i18n("4. Make a client of the type \"Desktop app\""), url: "https://console.cloud.google.com/auth/clients" },
                ]
                PlasmaComponents.Label {
                    required property var modelData
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    textFormat: Text.StyledText
                    text: "<a href=\"" + modelData.url + "\">" + modelData.text + "</a>"
                    onLinkActivated: link => Qt.openUrlExternally(link)
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: i18n("5. Enter the two codes here")
            }
            PlasmaComponents.TextField {
                id: idField
                Layout.fillWidth: true
                placeholderText: i18n("Client ID")
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
            }
            PlasmaComponents.TextField {
                id: secretField
                Layout.fillWidth: true
                placeholderText: i18n("Client secret")
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                onAccepted: if (button.enabled) setup.start()
            }
            PlasmaComponents.Button {
                id: button
                Layout.fillWidth: true
                enabled: idField.text.trim() !== "" && secretField.text.trim() !== ""
                text: i18n("Check and start")
                onClicked: setup.start()
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                visible: text !== ""
                color: Kirigami.Theme.negativeTextColor
                text: setup.problem || (setup.step.state === "error" ? setup.errorText(setup.step.error) : "")
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                font: Kirigami.Theme.smallFont
                text: i18n("The codes are kept in the wallet, and only after Google accepted them.")
                    + (setup.service === "mail" ? " " + i18n("Only sender, subject and date are read, never the text. The only change it makes is marking mail as read.") : setup.service === "calendar" ? " " + i18n("The events are only read, never changed.") : "")
                    + (setup.extra ? "\n" + setup.extra : "")
            }
        }

        ColumnLayout {
            visible: setup.waiting
            Layout.fillWidth: true
            PlasmaComponents.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: i18n("Allow it on Google's page in your browser. Reading starts by itself.")
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                font: Kirigami.Theme.smallFont
                text: i18n("If the page says invalid_client, the client ID is wrong: cancel and check it.")
            }
            PlasmaComponents.Button {
                text: i18n("Cancel")
                onClicked: setup.request("POST", "/google/cancel", { service: setup.service }, null)
            }
        }
    }
}
