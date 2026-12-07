import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as P5Support

KCM.SimpleKCM {
    id: page
    property alias cfg_size: size.currentIndex
    property alias cfg_interval: interval.value
    property string cfg_label
    property string cfg_labelName
    property alias cfg_unreadOnly: unreadOnly.checked
    property alias cfg_notify: notify.currentIndex
    property string cfg_labelChoices
    readonly property var choices: {
        let list = [];
        try { list = JSON.parse(cfg_labelChoices); } catch (e) {}
        if (!list.some(l => l.id === "INBOX")) list.unshift({ id: "INBOX", name: i18n("Inbox") });
        if (!list.some(l => l.id === cfg_label)) list.push({ id: cfg_label, name: cfg_labelName || cfg_label });
        return list;
    }

    // the round icon: your Google photo needs one more permission (keys made before 2026-12 do not have it).
    // Nothing opens by itself: the browser opens only when "Allow" is pressed
    property string token: ""
    property bool photoAllowed: true // until the helper says otherwise
    property bool mailConnected: false
    property string photoProblem: ""
    function request(method, path, body, done) {
        const x = new XMLHttpRequest();
        x.open(method, "http://127.0.0.1:47819" + path);
        x.setRequestHeader("X-Mailbridge-Token", token);
        if (body !== undefined) x.setRequestHeader("Content-Type", "application/json");
        x.onreadystatechange = () => { if (x.readyState === XMLHttpRequest.DONE && done) done(x); };
        x.send(body === undefined ? null : JSON.stringify(body));
    }
    function checkPhoto() {
        request("GET", "/google", undefined, (x) => {
            if (x.status !== 200) return;
            let d = {};
            try { d = JSON.parse(x.responseText); } catch (e) {}
            page.mailConnected = d.mail?.state === "ok";
            page.photoAllowed = d.mail?.canProfile !== false;
        });
    }
    function allowPhoto() {
        request("POST", "/google/setup", { service: "mail", stored: true }, (x) => {
            let d = {};
            try { d = JSON.parse(x.responseText); } catch (e) {}
            if (x.status === 200 && String(d.url).startsWith("https://accounts.google.com/")) { page.photoProblem = ""; Qt.openUrlExternally(d.url); }
            else page.photoProblem = i18n("Could not start. Open the wallet and try again.");
        });
    }
    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            page.token = (data.stdout || "").trim();
            disconnectSource(source);
            page.checkPhoto();
        }
    }
    Component.onCompleted: exec.connectSource("sh -c 'cat \"$HOME/.config/mailbridge/token\" 2>/dev/null'")
    Timer { interval: 5000; repeat: true; running: page.token !== "" && page.mailConnected && !page.photoAllowed; onTriggered: page.checkPhoto() }

    Kirigami.FormLayout {
        QQC2.ComboBox {
            id: size
            Kirigami.FormData.label: i18n("Size:")
            model: [i18n("Small"), i18n("Medium"), i18n("Large"), i18n("Auto (fit the box)")]
        }
        QQC2.Label {
            text: i18n("To change the size on the desktop, drag the widget's corner in edit mode. With Auto the layout follows the box; the number of messages follows its height.")
            wrapMode: Text.WordWrap
            Layout.maximumWidth: Kirigami.Units.gridUnit * 20
            opacity: 0.7
        }
        QQC2.ComboBox {
            id: label
            Kirigami.FormData.label: i18n("Show:")
            model: choices
            textRole: "name"
            valueRole: "id"
            currentIndex: Math.max(0, choices.findIndex(l => l.id === cfg_label))
            onActivated: { cfg_label = currentValue; cfg_labelName = currentText; }
        }
        QQC2.CheckBox {
            id: unreadOnly
            text: i18n("Unread only")
        }
        QQC2.ComboBox {
            id: notify
            Kirigami.FormData.label: i18n("Notify about new mail:")
            model: [i18n("Automatic (only for the whole inbox)"), i18n("Notify"), i18n("Do not notify")]
        }
        QQC2.Label {
            text: i18n("Labels appear here after Gmail is connected. The round icon and the count open the same label in Gmail.")
            wrapMode: Text.WordWrap
            Layout.maximumWidth: Kirigami.Units.gridUnit * 20
            opacity: 0.7
        }
        QQC2.SpinBox {
            id: interval
            Kirigami.FormData.label: i18n("Refresh every (seconds):")
            from: 2
            to: 120
        }
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: i18n("Round icon")
            visible: page.mailConnected && !page.photoAllowed
        }
        QQC2.Label {
            visible: page.mailConnected && !page.photoAllowed
            text: i18n("The round icon shows Google's G now. To show your Google account's photo there, Gmail must allow it once more: press the button and allow it on Google's page.")
            wrapMode: Text.WordWrap
            Layout.maximumWidth: Kirigami.Units.gridUnit * 20
        }
        QQC2.Button {
            visible: page.mailConnected && !page.photoAllowed
            text: i18n("Allow")
            icon.name: "im-user"
            onClicked: page.allowPhoto()
        }
        QQC2.Label {
            visible: page.photoProblem !== ""
            text: page.photoProblem
            color: Kirigami.Theme.negativeTextColor
            wrapMode: Text.WordWrap
            Layout.maximumWidth: Kirigami.Units.gridUnit * 20
        }
    }
}
