import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

// Mail Widget: an iOS-style view of the inbox.
// Data comes from the local helper (mailbridge, 127.0.0.1:47819), which reads Gmail directly.
// Opening (the round icon, the count, a message, new message) always uses Gmail in the browser.
PlasmoidItem {
    id: root

    readonly property string base: "http://127.0.0.1:47819"
    readonly property int size: Plasmoid.configuration.size // 0 small, 1 medium, 2 large, 3 auto (follow the box)
    property string token: ""
    property var messages: []
    property int unread: 0
    property string account: ""
    property bool bridge: false // helper answered
    property bool alive: false  // the helper read Gmail a moment ago

    // Google key state from the helper (null with an older helper): asked only while there is no fresh data
    property var google: null
    readonly property bool needsSetup: !alive && (google?.mail?.state === "missing" || google?.mail?.state === "locked" || google?.mail?.setup?.state === "waiting")
    function refreshGoogle() {
        if (alive) return;
        request("GET", "/google", undefined, (x) => { root.google = x.status === 200 ? JSON.parse(x.responseText) : null; });
    }
    function request(method, path, body, done) {
        const x = new XMLHttpRequest();
        x.open(method, base + path);
        x.setRequestHeader("X-Mailbridge-Token", token);
        if (body !== undefined) x.setRequestHeader("Content-Type", "application/json");
        x.onreadystatechange = () => { if (x.readyState === XMLHttpRequest.DONE && done) done(x); };
        x.send(body === undefined ? null : JSON.stringify(body));
    }

    readonly property bool onDesktop: Plasmoid.formFactor === PlasmaCore.Types.Planar
    preferredRepresentation: onDesktop ? fullRepresentation : compactRepresentation
    Plasmoid.icon: unread > 0 ? "mail-unread-new" : "mail-message"
    toolTipMainText: i18n("Mail")
    toolTipSubText: !alive ? i18n("Not connected") : unread > 0 ? i18np("%1 unread", "%1 unread", unread) : i18n("No unread mail")

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            if (source.indexOf("mailbridge/token") >= 0) root.token = (data.stdout || "").trim();
            disconnectSource(source);
        }
        function run(cmd) { connectSource(cmd); }
    }

    /** Gmail in the browser, at the label this widget shows (the helper builds the address) */
    function openInbox() { command("inbox"); }

    // the round icon: your Google photo, or Google's "G" (both fetched by the helper), or the mail icon
    property string avatarSource: ""
    property string avatarKind: "none"
    property double avatarAsked: 0
    function refreshAvatar(force) {
        if (!force && Date.now() - avatarAsked < 10 * 60 * 1000) return;
        avatarAsked = Date.now();
        request("GET", "/avatar", undefined, (x) => {
            if (x.status !== 200) { root.avatarAsked = 0; return; }
            let d = {};
            try { d = JSON.parse(x.responseText); } catch (e) {}
            const ok = (d.kind === "photo" || d.kind === "google") && /^image\/(png|jpeg|gif|webp)$/.test(d.type) && typeof d.data === "string";
            const src = ok ? "data:" + d.type + ";base64," + d.data : "";
            if (src !== root.avatarSource) root.avatarSource = src;
            root.avatarKind = ok ? d.kind : "none";
        });
    }

    // which mail: the inbox, or a label and/or unread only (asked from the helper per widget)
    readonly property string label: Plasmoid.configuration.label || "INBOX"
    readonly property bool unreadOnly: Plasmoid.configuration.unreadOnly
    readonly property bool filtered: label !== "INBOX" || unreadOnly
    // notify: 0 = auto (only the whole inbox, as before), 1 = on, 2 = off; told to the helper with every request
    readonly property bool notifyOn: Plasmoid.configuration.notify === 1 || (Plasmoid.configuration.notify === 0 && !filtered)
    readonly property string statePath: "/state?label=" + encodeURIComponent(label) + "&unread=" + (unreadOnly ? "1" : "0") + "&notify=" + (notifyOn ? "1" : "0")
    readonly property string viewTitle: !filtered ? "" : [label === "INBOX" ? i18n("Inbox") : (Plasmoid.configuration.labelName || label), unreadOnly ? i18n("unread only") : ""].filter(x => x).join(" · ")
    property double labelsAsked: 0
    function refreshLabels() { // keep the choices for the settings page (it cannot ask the helper itself)
        if (Date.now() - labelsAsked < 10 * 60 * 1000) return;
        labelsAsked = Date.now();
        request("GET", "/labels", undefined, (x) => {
            if (x.status !== 200) return;
            const text = x.responseText;
            if (text !== "[]" && text !== Plasmoid.configuration.labelChoices) Plasmoid.configuration.labelChoices = text;
        });
    }
    onStatePathChanged: { root.messages = []; root.unread = 0; refresh(); }

    function loadToken() { exec.run("sh -c 'cat \"$HOME/.config/mailbridge/token\" 2>/dev/null'"); }

    function refresh() {
        if (!token) { loadToken(); return; }
        const x = new XMLHttpRequest();
        x.open("GET", base + statePath);
        x.setRequestHeader("X-Mailbridge-Token", token);
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            if (x.status === 200) {
                const s = JSON.parse(x.responseText);
                root.messages = s.messages || [];
                root.unread = s.unread || 0;
                root.account = s.account || "";
                root.alive = !!s.alive;
                root.bridge = true;
                root.refreshGoogle();
                root.refreshLabels();
                root.refreshAvatar(false);
            } else {
                root.bridge = false;
                root.alive = false;
                if (x.status === 401) root.token = ""; // the key changed: read it again
            }
        };
        x.send();
    }

    // mark as read without opening (Gmail directly). The first time, Google must allow a little more (gmail.modify)
    property bool needsMore: false
    property string readProblem: ""
    property int confirmAll: 0 // > 0 while "mark all as read" waits for the second press
    function markRead(ids) {
        if (!ids.length) return;
        root.messages = root.messages.map(m => ids.includes(m.id) ? Object.assign({}, m, { read: true }) : m);
        request("POST", "/command", { type: "mail-read", ids: ids.slice(0, 100) }, (x) => {
            let d = {};
            try { d = JSON.parse(x.responseText); } catch (e) {}
            root.needsMore = x.status === 403 && d.error === "scope";
            root.readProblem = x.status === 200 || root.needsMore ? "" : i18n("Could not mark it as read. Try again.");
            root.refresh();
        });
    }
    function allowMore() {
        request("POST", "/google/setup", { service: "mail", stored: true }, (x) => {
            let d = {};
            try { d = JSON.parse(x.responseText); } catch (e) {}
            if (x.status === 200 && String(d.url).startsWith("https://accounts.google.com/")) Qt.openUrlExternally(d.url);
            else root.readProblem = i18n("Could not start. Open the wallet and try again.");
        });
    }
    onGoogleChanged: if (google?.mail?.canModify) needsMore = false
    // until the photo is there, ask every minute (after "Allow" in the settings the helper fetches it right away)
    Timer { interval: 60000; running: root.avatarKind !== "photo"; repeat: true; onTriggered: root.refreshAvatar(true) }
    Timer { interval: 4000; running: root.confirmAll > 0; onTriggered: root.confirmAll = 0 }

    function command(type, id) {
        const x = new XMLHttpRequest();
        x.open("POST", base + "/command");
        x.setRequestHeader("X-Mailbridge-Token", token);
        x.setRequestHeader("Content-Type", "application/json");
        x.send(JSON.stringify({ type: type, id: id, label: label, labelName: Plasmoid.configuration.labelName || "", unread: unreadOnly }));
        if (!onDesktop) root.expanded = false;
    }

    Timer {
        interval: Math.max(2, Plasmoid.configuration.interval) * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Open mail")
            icon.name: "mail-folder-inbox"
            onTriggered: root.openInbox()
        },
        PlasmaCore.Action {
            text: i18n("New message")
            icon.name: "mail-message-new"
            onTriggered: root.command("compose")
        }
    ]

    // Panel: envelope with the unread count
    compactRepresentation: MouseArea {
        Layout.minimumWidth: Kirigami.Units.iconSizes.small
        onClicked: root.expanded = !root.expanded
        Kirigami.Icon {
            anchors.fill: parent
            source: Plasmoid.icon
            opacity: root.alive ? 1 : 0.5
        }
        Rectangle {
            visible: root.unread > 0
            anchors.right: parent.right
            anchors.top: parent.top
            height: Math.max(Kirigami.Units.gridUnit * 0.8, badge.implicitHeight)
            width: Math.max(height, badge.implicitWidth + Kirigami.Units.smallSpacing * 2)
            radius: height / 2
            color: Kirigami.Theme.negativeTextColor
            PlasmaComponents.Label {
                id: badge
                anchors.centerIn: parent
                text: root.unread > 99 ? "99+" : root.unread
                color: "white"
                font.pixelSize: Kirigami.Units.gridUnit * 0.6
                font.bold: true
            }
        }
    }

    // Desktop (and the panel popup): the iOS-style widget
    fullRepresentation: Item {
        id: full
        readonly property real gu: Kirigami.Units.gridUnit
        /** the layout in use: the chosen size, or (Auto) the shape of the widget's box: narrow → small, wide → medium, big → large */
        readonly property int mode: root.size !== 3 ? root.size : (width < gu * 14 ? 0 : height < gu * 13 ? 1 : 2)
        Layout.preferredWidth: root.size === 0 ? gu * 10 : gu * 21
        Layout.preferredHeight: root.size === 2 ? gu * 22 : gu * 10
        /** the smallest box (a 2×1 piece on a desktop grid): one thing only */
        readonly property bool tiny: width < gu * 18 && height < gu * 8
        Layout.minimumWidth: gu * 6
        Layout.minimumHeight: gu * 3

        readonly property real cardHeight: gu * 2.8
        readonly property real gap: Kirigami.Units.smallSpacing * 1.5
        readonly property int rows: Math.max(1, Math.floor((list.height + gap) / (cardHeight + gap)))

        // avatar (opens this widget's label in Gmail) and compose button, like the iOS widget
        component Avatar: Rectangle {
            width: full.gu * 2.4; height: width; radius: width / 2
            color: Kirigami.Theme.backgroundColor
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            opacity: root.alive ? 1 : 0.4 // dimmed while Gmail cannot be read
            Kirigami.ShadowedImage { // your Google photo, round
                anchors.fill: parent
                visible: root.avatarKind === "photo"
                source: root.avatarKind === "photo" ? root.avatarSource : ""
                fillMode: Image.PreserveAspectCrop
                radius: width / 2
                color: "transparent"
            }
            Image { // Google's "G"
                anchors.centerIn: parent
                width: parent.width * 0.6; height: width
                visible: root.avatarKind === "google"
                source: root.avatarKind === "google" ? root.avatarSource : ""
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
            }
            Kirigami.Icon { // neither could be fetched
                anchors.centerIn: parent
                width: parent.width * 0.6; height: width
                visible: root.avatarKind === "none"
                source: "mail-message"
            }
            TapHandler { onTapped: root.openInbox() }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            PlasmaComponents.ToolTip { text: root.alive ? i18n("Open mail") : i18n("Not connected") }
        }
        component Compose: Rectangle {
            width: full.gu * 2.4; height: width; radius: width / 2
            color: Kirigami.Theme.backgroundColor
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            Kirigami.Icon {
                anchors.centerIn: parent
                width: parent.width * 0.5; height: width
                source: "document-edit"
                color: Kirigami.Theme.negativeTextColor
                isMask: true
            }
            TapHandler { onTapped: root.command("compose") }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            PlasmaComponents.ToolTip { text: i18n("New message") }
        }

        // smallest: the number of unread messages and the newest one
        RowLayout {
            visible: full.tiny
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing * 2
            spacing: Kirigami.Units.largeSpacing
            PlasmaComponents.Label {
                Layout.fillHeight: true
                Layout.maximumWidth: parent.width * 0.35
                verticalAlignment: Text.AlignVCenter
                text: root.unread > 99 ? "99+" : root.unread
                color: root.unread > 0 ? Kirigami.Theme.highlightColor : Kirigami.Theme.disabledTextColor
                font.pixelSize: Math.max(full.gu, Math.min(full.height * 0.5, full.width * 0.2))
                font.bold: true
                Accessible.name: i18np("%1 unread", "%1 unread", root.unread)
                TapHandler { enabled: !root.needsSetup; onTapped: root.openInbox() }
            }
            ColumnLayout {
                id: newest
                readonly property var message: root.messages[0] ?? null
                Layout.fillWidth: true
                spacing: 0
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.bold: !!newest.message && !newest.message.read
                    text: root.needsSetup ? i18n("Not connected yet") : newest.message ? newest.message.from : i18n("No mail in the inbox")
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    opacity: 0.8
                    text: root.needsSetup ? i18n("Make it larger to set it up") : newest.message ? newest.message.subject : ""
                }
                TapHandler { enabled: !root.needsSetup && !!newest.message; onTapped: root.command("open", newest.message.id) }
            }
        }

        GridLayout {
            visible: !full.tiny
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            columns: full.mode === 0 ? 1 : 2
            columnSpacing: Kirigami.Units.largeSpacing
            rowSpacing: Kirigami.Units.smallSpacing

            // small: one row on top (avatar, unread count, compose)
            RowLayout {
                visible: full.mode === 0
                Layout.fillWidth: true
                Avatar {}
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: root.unread
                    font.pixelSize: full.gu * 1.6
                    font.bold: true
                    visible: root.unread > 0
                }
                Item { Layout.fillWidth: true; visible: root.unread === 0 }
                Compose {}
            }
            // medium / large: a column on the left
            ColumnLayout {
                visible: full.mode !== 0
                Layout.fillHeight: true
                Avatar {}
                Item { Layout.fillHeight: true }
                Compose {}
            }

            Item {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true

                Loader {
                    anchors.fill: parent
                    active: root.needsSetup
                    sourceComponent: GoogleSetup {
                        service: "mail"
                        status: root.google?.mail
                        request: root.request
                    }
                }
                // the heading, "mark all as read", and the messages; scrolls when they do not fit
                ColumnLayout {
                    anchors.fill: parent
                    spacing: full.gap
                    visible: !root.needsSetup && root.messages.length > 0 // the last list stays while Gmail cannot be read
                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.viewTitle !== "" || root.unread > 0
                        PlasmaComponents.Label { // which label this widget shows
                            Layout.fillWidth: true
                            text: root.viewTitle
                            elide: Text.ElideRight
                            font.bold: true
                            color: Kirigami.Theme.highlightColor
                        }
                        PlasmaComponents.ToolButton {
                            readonly property var unreadIds: root.messages.filter(m => !m.read).map(m => m.id)
                            visible: unreadIds.length > 0
                            icon.name: "mail-mark-read"
                            text: root.confirmAll > 0 ? i18n("Press again: %1 as read", unreadIds.length) : i18n("All read")
                            onClicked: {
                                if (root.confirmAll > 0) { root.confirmAll = 0; root.markRead(unreadIds); }
                                else root.confirmAll = unreadIds.length;
                            }
                        }
                    }
                    RowLayout { // the first time: Google must allow marking as read
                        Layout.fillWidth: true
                        visible: root.needsMore || root.readProblem !== ""
                        PlasmaComponents.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            font: Kirigami.Theme.smallFont
                            color: Kirigami.Theme.negativeTextColor
                            text: root.readProblem || i18n("To mark mail as read here, Gmail must allow it once more. Press the button and allow it on Google's page.")
                        }
                        PlasmaComponents.Button {
                            visible: root.needsMore
                            text: i18n("Allow")
                            onClicked: root.allowMore()
                        }
                    }
                    PlasmaComponents.ScrollView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: availableWidth
                        ListView {
                            id: messageList
                            clip: true
                            spacing: full.gap
                            model: root.messages
                            boundsBehavior: Flickable.StopAtBounds
                            delegate: MailCard {
                                required property var modelData
                                message: modelData
                                width: messageList.width
                                height: full.cardHeight
                                onClicked: root.command("open", message.id)
                                onMarkRead: root.markRead([message.id])
                            }
                        }
                    }
                }
                PlasmaComponents.Label {
                    anchors.centerIn: parent
                    width: parent.width
                    visible: !root.needsSetup && root.messages.length === 0
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    opacity: 0.7
                    text: !root.bridge ? i18n("The helper is not running.\nRun contents/install-bridge.sh once.")
                        : !root.alive ? i18n("The mail cannot be read right now. It is tried again by itself.")
                        : root.filtered ? (root.viewTitle + "\n" + i18n("No mail here"))
                        : i18n("No mail in the inbox")
                }
            }
        }
    }
}
