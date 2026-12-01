import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as P5Support

KCM.SimpleKCM {
    id: page
    property string cfg_levels: "{}"
    property alias cfg_useGoogle: useGoogle.checked
    property alias cfg_dayUrl: dayUrl.text
    property alias cfg_newUrl: newUrl.text

    property var calendars: []
    property string token: ""
    property bool adding: false
    property string message: ""
    readonly property var levelKeys: ["notify", "show", "hide"]

    function levelOf(id) {
        try { return JSON.parse(cfg_levels)[id] || "show"; } catch (e) { return "show"; }
    }
    function setLevel(id, level) {
        let l = {};
        try { l = JSON.parse(cfg_levels); } catch (e) {}
        l[id] = level;
        cfg_levels = JSON.stringify(l);
    }

    // The calendars' secret addresses are kept by the helper in the Secret Service (KWallet), never in the widget's settings.
    function request(method, path, body, done) {
        const x = new XMLHttpRequest();
        x.open(method, "http://127.0.0.1:47819" + path);
        x.setRequestHeader("X-Mailbridge-Token", token);
        if (body !== undefined) x.setRequestHeader("Content-Type", "application/json");
        x.onreadystatechange = () => { if (x.readyState === XMLHttpRequest.DONE) done(x); };
        x.send(body === undefined ? null : JSON.stringify(body));
    }
    function load() {
        request("GET", "/calendars", undefined, (x) => {
            if (x.status === 200) page.calendars = JSON.parse(x.responseText);
            else page.message = i18n("The helper is not running. Run the Mail Widget's contents/install-bridge.sh once.");
        });
    }
    function add() {
        const url = urlField.text.trim();
        if (!url) return;
        page.message = i18n("Reading the calendar…");
        addButton.enabled = false;
        request("POST", "/calendars", { url: url }, (x) => {
            addButton.enabled = true;
            if (x.status === 200) {
                const r = JSON.parse(x.responseText);
                page.message = i18n("Added “%1” (%2 events).", r.name, r.count);
                urlField.text = "";
                page.adding = false;
                page.load();
            } else if (x.status === 409) {
                page.message = i18n("This calendar is already added.");
            } else if (x.status === 400) {
                page.message = i18n("That is not an https:// address. Copy the “Secret address in iCal format”.");
            } else if (x.status === 503) {
                page.message = i18n("Could not save to the wallet. Open the wallet and try again.");
            } else if (x.status === 501) {
                page.message = i18n("python3-dateutil is needed for iCal addresses.");
            } else {
                page.message = i18n("Could not read that address. Check it and try again.");
            }
        });
    }
    function remove(id) {
        request("POST", "/calendars/remove", { id: id }, (x) => {
            if (x.status === 503) page.message = i18n("Could not save to the wallet. Open the wallet and try again.");
            page.load();
        });
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            page.token = (data.stdout || "").trim();
            disconnectSource(source);
            page.load();
        }
    }
    Component.onCompleted: exec.connectSource("sh -c 'cat \"$HOME/.config/mailbridge/token\" 2>/dev/null'")

    Kirigami.FormLayout {
        QQC2.Label {
            Kirigami.FormData.label: i18n("Size:")
            text: i18n("Follows the widget's box: small = today's events, medium = the month, wide = the month and the agenda. Resize it on the desktop in edit mode.")
            wrapMode: Text.WordWrap
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            opacity: 0.7
        }

        Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: i18n("Calendars") }
        Repeater {
            model: page.calendars
            delegate: RowLayout {
                required property var modelData
                Kirigami.FormData.label: modelData.name + ":"
                QQC2.ComboBox {
                    model: [i18n("Notify"), i18n("Show only"), i18n("Hide")]
                    currentIndex: Math.max(0, page.levelKeys.indexOf(page.levelOf(modelData.id)))
                    onActivated: (i) => page.setLevel(modelData.id, page.levelKeys[i])
                }
                QQC2.Button {
                    visible: !modelData.google
                    icon.name: "list-remove"
                    QQC2.ToolTip.text: i18n("Remove this calendar")
                    QQC2.ToolTip.visible: hovered
                    onClicked: page.remove(modelData.id)
                }
            }
        }
        QQC2.CheckBox {
            id: useGoogle
            text: i18n("Read Google Calendar directly (the widget asks for the key if there is none)")
        }
        QQC2.Button {
            visible: !page.adding
            text: i18n("Add a calendar")
            icon.name: "list-add"
            onClicked: { page.adding = true; page.message = ""; urlField.forceActiveFocus(); }
        }
        RowLayout {
            visible: page.adding
            Kirigami.FormData.label: i18n("Address:")
            QQC2.TextField {
                id: urlField
                Layout.preferredWidth: Kirigami.Units.gridUnit * 18
                echoMode: TextInput.Password
                placeholderText: i18n("Paste the secret address in iCal format")
                onAccepted: page.add()
            }
            QQC2.Button { id: addButton; text: i18n("Add"); onClicked: page.add() }
            QQC2.Button { text: i18n("Cancel"); onClicked: { page.adding = false; urlField.text = ""; } }
        }
        QQC2.Label {
            visible: page.message !== ""
            text: page.message
            wrapMode: Text.WordWrap
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
        }
        QQC2.Label {
            text: i18n("Google Calendar: Settings and sharing → Integrate calendar → “Secret address in iCal format”. Notifications use the reminders set on each event.")
            wrapMode: Text.WordWrap
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            opacity: 0.7
        }

        Kirigami.Separator { Kirigami.FormData.isSection: true; Kirigami.FormData.label: i18n("Opening") }
        QQC2.TextField {
            id: dayUrl
            Kirigami.FormData.label: i18n("Day view URL:")
            Layout.preferredWidth: Kirigami.Units.gridUnit * 22
        }
        QQC2.TextField {
            id: newUrl
            Kirigami.FormData.label: i18n("New event URL:")
            Layout.preferredWidth: Kirigami.Units.gridUnit * 22
        }
        QQC2.Label {
            text: i18n("{y} {m} {d} are replaced by the date. Pages open in the browser set in System Settings → Default Applications.")
            opacity: 0.7
        }
    }
}
