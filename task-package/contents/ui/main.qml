import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

// Task Widget: Thunderbird's open tasks grouped by due date; tick to complete, + to add.
// Data comes from the Mail Widget's helper (mailbridge, 127.0.0.1:47819), which the Thunderbird add-on keeps up to date.
PlasmoidItem {
    id: root

    readonly property string base: "http://127.0.0.1:47819"
    property string token: ""
    property var lists: []
    property var tasks: []
    property bool alive: false
    property var now: new Date()
    property var doneIds: ({}) // ticked here, waiting for Thunderbird to confirm

    // Google key state from the helper (null with an older helper): asked only while there is no fresh data
    property var google: null
    readonly property bool needsSetup: !alive && (google?.tasks?.state === "missing" || google?.tasks?.state === "locked" || google?.tasks?.setup?.state === "waiting")
    function refreshGoogle() {
        if (alive) return;
        request("GET", "/google", undefined, (x) => { root.google = x.status === 200 ? JSON.parse(x.responseText) : null; });
    }

    readonly property bool onDesktop: Plasmoid.formFactor === PlasmaCore.Types.Planar
    preferredRepresentation: onDesktop ? fullRepresentation : compactRepresentation
    readonly property var open: tasks.filter(t => !doneIds[t.id])
    toolTipMainText: i18n("Tasks")
    toolTipSubText: !alive ? i18n("Thunderbird is not connected") : i18np("%1 open task", "%1 open tasks", open.length)

    function dueDate(t) {
        if (!t.due) return null;
        if (t.dueAllDay) { const p = t.due.split("-"); return new Date(+p[0], +p[1] - 1, +p[2]); }
        return new Date(t.due);
    }
    /** 0 overdue, 1 today, 2 tomorrow, 3 later, 4 no due date */
    function bucket(t) {
        const d = dueDate(t);
        if (!d) return 4;
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const day = new Date(d.getFullYear(), d.getMonth(), d.getDate());
        const diff = Math.round((day - today) / 86400000);
        if (diff < 0 || (!t.dueAllDay && d < now)) return 0;
        return diff === 0 ? 1 : diff === 1 ? 2 : 3;
    }
    function bucketLabel(b) {
        return [i18n("Overdue"), i18n("Today"), i18n("Tomorrow"), i18n("Later"), i18n("No due date")][b];
    }
    function sorted() {
        return open.slice().sort((a, b) => {
            const ba = bucket(a), bb = bucket(b);
            if (ba !== bb) return ba - bb;
            const da = dueDate(a), db = dueDate(b);
            if (da && db && da - db !== 0) return da - db;
            return a.title.localeCompare(b.title);
        });
    }
    function colorOf(listId) {
        for (const l of lists) if (l.id === listId && l.color) return l.color;
        return Kirigami.Theme.highlightColor;
    }
    function dueText(t) {
        const d = dueDate(t);
        if (!d) return "";
        const b = bucket(t);
        const time = t.dueAllDay ? "" : " " + Qt.formatTime(d, "H:mm");
        if (b === 1 || b === 2) return bucketLabel(b) + time;
        return Qt.formatDate(d, i18nc("due date, Qt format", "MMM d")) + time;
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            if (source.indexOf("mailbridge/token") >= 0) root.token = (data.stdout || "").trim();
            disconnectSource(source);
        }
    }
    function request(method, path, body, done) {
        const x = new XMLHttpRequest();
        x.open(method, base + path);
        x.setRequestHeader("X-Mailbridge-Token", token);
        if (body !== undefined) x.setRequestHeader("Content-Type", "application/json");
        x.onreadystatechange = () => { if (x.readyState === XMLHttpRequest.DONE && done) done(x); };
        x.send(body === undefined ? null : JSON.stringify(body));
    }
    function refresh() {
        now = new Date();
        if (!token) { exec.connectSource("sh -c 'cat \"$HOME/.config/mailbridge/token\" 2>/dev/null'"); return; }
        request("GET", "/tasks", undefined, (x) => {
            if (x.status !== 200) { root.alive = false; if (x.status === 401) root.token = ""; return; }
            const s = JSON.parse(x.responseText);
            root.lists = s.lists || [];
            root.tasks = s.tasks || [];
            root.alive = !!s.alive;
            root.refreshGoogle();
            // forget ticks Thunderbird has taken in
            const keep = {};
            for (const t of root.tasks) if (root.doneIds[t.id]) keep[t.id] = true;
            root.doneIds = keep;
        });
    }
    function complete(t) {
        const d = Object.assign({}, doneIds);
        d[t.id] = true;
        doneIds = d;
        request("POST", "/command", { type: "task-complete", listId: t.listId, id: t.id });
    }
    function add(title, due) {
        const listId = Plasmoid.configuration.addList || (lists[0] ? lists[0].id : "");
        if (!title.trim() || !listId) return;
        request("POST", "/command", { type: "task-add", listId: listId, title: title.trim(), due: due });
    }

    /** ask Thunderbird to fetch from Google now (the add-on does it at most once per 30 s) */
    function sync() {
        if (token) request("POST", "/command", { type: "task-sync" });
    }
    onExpandedChanged: () => { if (root.expanded && !root.onDesktop) sync(); }

    Timer {
        interval: 5000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    compactRepresentation: MouseArea {
        Layout.minimumWidth: Kirigami.Units.iconSizes.small
        onClicked: root.expanded = !root.expanded
        Kirigami.Icon { anchors.fill: parent; source: "view-task"; opacity: root.alive ? 1 : 0.5 }
        Rectangle {
            visible: root.open.length > 0
            anchors.right: parent.right
            anchors.top: parent.top
            height: Math.max(Kirigami.Units.gridUnit * 0.8, badge.implicitHeight)
            width: Math.max(height, badge.implicitWidth + Kirigami.Units.smallSpacing * 2)
            radius: height / 2
            color: Kirigami.Theme.highlightColor
            PlasmaComponents.Label {
                id: badge
                anchors.centerIn: parent
                text: root.open.length > 99 ? "99+" : root.open.length
                color: Kirigami.Theme.highlightedTextColor
                font.pixelSize: Kirigami.Units.gridUnit * 0.6
                font.bold: true
            }
        }
    }

    fullRepresentation: Item {
        id: full
        readonly property real gu: Kirigami.Units.gridUnit
        Layout.preferredWidth: gu * 16
        Layout.preferredHeight: gu * 16
        /** the smallest box (a 2×1 piece on a desktop grid): one thing only */
        readonly property bool tiny: width < gu * 18 && height < gu * 8
        Layout.minimumWidth: gu * 6
        Layout.minimumHeight: gu * 3
        readonly property real rowHeight: gu * 2.1
        readonly property real headerHeight: gu * 1.3
        property bool adding: false

        /** headings and all open tasks (the list scrolls) */
        function entries() {
            const out = [];
            let last = -1;
            for (const t of root.sorted()) {
                const b = root.bucket(t);
                if (b !== last) out.push({ header: root.bucketLabel(b), overdue: b === 0 });
                out.push({ task: t });
                last = b;
            }
            return out;
        }
        // rebuilt only when something changed (the data is read every 5 s), so the scroll position stays
        property var rows: []
        property string rowsKey: ""
        function updateRows() {
            const e = entries();
            const key = JSON.stringify(e);
            if (key === rowsKey) return;
            const y = flick.contentY;
            rowsKey = key;
            rows = e;
            Qt.callLater(() => { flick.contentY = Math.max(0, Math.min(y, flick.contentHeight - flick.height)); });
        }
        Component.onCompleted: updateRows()
        Connections {
            target: root
            function onOpenChanged() { full.updateRows(); }
            function onNowChanged() { full.updateRows(); }
        }

        // smallest: the next task and when it is due
        RowLayout {
            id: next
            readonly property var task: full.rows.find(r => r.task)?.task ?? null
            visible: full.tiny
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing * 2
            spacing: Kirigami.Units.largeSpacing
            Rectangle {
                visible: !!next.task && !root.needsSetup
                Layout.fillHeight: true
                Layout.preferredWidth: 4
                radius: 2
                color: next.task ? root.colorOf(next.task.listId) : "transparent"
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    wrapMode: Text.Wrap
                    maximumLineCount: full.height > full.gu * 5 ? 2 : 1
                    textFormat: Text.PlainText
                    font.bold: true
                    text: root.needsSetup ? i18n("Not connected yet") : next.task ? next.task.title : i18n("All done")
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    opacity: 0.85
                    color: next.task && root.bucket(next.task) === 0 ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                    text: root.needsSetup ? i18n("Make it larger to set it up")
                        : next.task ? (root.dueText(next.task) || i18n("No due date")) + (root.open.length > 1 ? " · " + i18n("%1 more", root.open.length - 1) : "") : ""
                }
            }
        }

        ColumnLayout {
            visible: !full.tiny
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing

            RowLayout {
                Layout.fillWidth: true
                PlasmaComponents.Label {
                    text: i18n("Tasks")
                    font.bold: true
                    color: Kirigami.Theme.highlightColor
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: root.open.length
                    opacity: 0.6
                }
                PlasmaComponents.ToolButton {
                    icon.name: "view-refresh"
                    display: PlasmaComponents.AbstractButton.IconOnly
                    text: i18n("Refresh")
                    enabled: root.alive
                    onClicked: root.sync()
                }
                PlasmaComponents.ToolButton {
                    icon.name: full.adding ? "window-close" : "list-add"
                    display: PlasmaComponents.AbstractButton.IconOnly
                    text: full.adding ? i18n("Cancel") : i18n("New task")
                    enabled: root.lists.length > 0
                    onClicked: { full.adding = !full.adding; if (full.adding) field.forceActiveFocus(); }
                }
            }

            // adding: title and a quick due date
            ColumnLayout {
                visible: full.adding
                Layout.fillWidth: true
                PlasmaComponents.TextField {
                    id: field
                    Layout.fillWidth: true
                    placeholderText: i18n("New task")
                    onAccepted: addRow.submit()
                }
                RowLayout {
                    id: addRow
                    Layout.fillWidth: true
                    property int due: 0 // 0 none, 1 today, 2 tomorrow
                    function submit() {
                        const d = new Date(root.now.getFullYear(), root.now.getMonth(), root.now.getDate() + (due === 2 ? 1 : 0));
                        root.add(field.text, due === 0 ? "" : Qt.formatDate(d, "yyyy-MM-dd"));
                        field.text = "";
                        full.adding = false;
                    }
                    Repeater {
                        model: [i18n("No due date"), i18n("Today"), i18n("Tomorrow")]
                        PlasmaComponents.Button {
                            required property int index
                            required property string modelData
                            text: modelData
                            checkable: true
                            checked: addRow.due === index
                            onClicked: addRow.due = index
                        }
                    }
                    Item { Layout.fillWidth: true }
                    PlasmaComponents.Button { text: i18n("Add"); icon.name: "list-add"; onClicked: addRow.submit() }
                }
            }

            Item {
                id: listArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                Loader {
                    anchors.fill: parent
                    active: root.needsSetup
                    sourceComponent: GoogleSetup {
                        service: "tasks"
                        status: root.google?.tasks
                        request: root.request
                    }
                }
                PlasmaComponents.ScrollView {
                  visible: !root.needsSetup
                  anchors.fill: parent
                  PlasmaComponents.ScrollBar.horizontal.policy: PlasmaComponents.ScrollBar.AlwaysOff
                  Flickable {
                  id: flick
                  clip: true
                  contentWidth: width
                  contentHeight: taskColumn.implicitHeight
                  boundsBehavior: Flickable.StopAtBounds
                  Column {
                    id: taskColumn
                    width: flick.width - Kirigami.Units.gridUnit // room for the scroll bar
                    Repeater {
                        model: full.rows
                        delegate: Loader {
                            required property var modelData
                            width: taskColumn.width
                            height: modelData.header !== undefined ? full.headerHeight : full.rowHeight
                            sourceComponent: modelData.header !== undefined ? headerComp : rowComp
                            Component {
                                id: headerComp
                                PlasmaComponents.Label {
                                    text: modelData.header
                                    verticalAlignment: Text.AlignBottom
                                    font.bold: true
                                    font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                                    color: modelData.overdue ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                                    opacity: modelData.overdue ? 1 : 0.7
                                }
                            }
                            Component {
                                id: rowComp
                                RowLayout {
                                    spacing: Kirigami.Units.smallSpacing
                                    Rectangle { // tick to complete
                                        Layout.preferredWidth: full.gu * 1.1
                                        Layout.preferredHeight: Layout.preferredWidth
                                        radius: width / 2
                                        color: tick.hovered ? Qt.alpha(root.colorOf(modelData.task.listId), 0.3) : "transparent"
                                        border.width: 2
                                        border.color: root.colorOf(modelData.task.listId)
                                        HoverHandler { id: tick; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: root.complete(modelData.task) }
                                        PlasmaComponents.ToolTip { text: i18n("Mark as done") }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        PlasmaComponents.Label {
                                            Layout.fillWidth: true
                                            text: modelData.task.title
                                            elide: Text.ElideRight
                                            textFormat: Text.PlainText
                                        }
                                        PlasmaComponents.Label {
                                            Layout.fillWidth: true
                                            visible: text !== ""
                                            text: root.dueText(modelData.task)
                                            font: Kirigami.Theme.smallFont
                                            color: root.bucket(modelData.task) === 0 ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                                            opacity: root.bucket(modelData.task) === 0 ? 1 : 0.6
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                  }
                }
                PlasmaComponents.Label {
                    anchors.centerIn: parent
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    opacity: 0.7
                    visible: !root.needsSetup && root.open.length === 0
                    text: !root.alive && root.tasks.length === 0 ? i18n("Thunderbird is not connected.\nRun the Mail Widget's contents/install-bridge.sh once.")
                        : root.lists.length === 0 ? i18n("No task lists yet.\nAdd your Google task lists in the widget's Thunderbird (Provider for Google Calendar).")
                        : i18n("All done")
                }
            }
        }
    }
}
