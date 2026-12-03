import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

// Calendar Widget: upcoming events, iOS style.
// Data comes from the Mail Widget's helper (mailbridge, 127.0.0.1:47819): Google Calendar directly, or iCalendar (ICS) feeds.
PlasmoidItem {
    id: root

    readonly property string base: "http://127.0.0.1:47819"
    property string token: ""
    property var calendars: []
    property var events: []
    property bool alive: false
    property var now: new Date()
    property var detail: null // the event shown in the detail card
    // Google key state from the helper: asked only when there is nothing to show, or when it was chosen in the settings
    property var google: null
    readonly property bool wantsGoogle: Plasmoid.configuration.useGoogle || calendars.length === 0
    readonly property bool needsSetup: wantsGoogle && (google?.calendar?.state === "missing" || google?.calendar?.state === "locked" || google?.calendar?.setup?.state === "waiting")
    function refreshGoogle() {
        if (!wantsGoogle || google?.calendar?.state === "ok") return;
        request("GET", "/google", undefined, (x) => { root.google = x.status === 200 ? JSON.parse(x.responseText) : null; });
    }

    readonly property bool onDesktop: Plasmoid.formFactor === PlasmaCore.Types.Planar
    preferredRepresentation: onDesktop ? fullRepresentation : compactRepresentation
    toolTipMainText: Qt.formatDate(now, Qt.locale().dateFormat(Locale.LongFormat))
    toolTipSubText: {
        const next = upcoming()[0];
        return next ? i18n("Next: %1 (%2)", next.title, dayLabel(next) + " " + timeOf(next)) : i18n("No upcoming events");
    }

    // ---- data ----------------------------------------------------------------
    function levels() {
        try { return JSON.parse(Plasmoid.configuration.levels); } catch (e) { return {}; }
    }
    function levelOf(id) { return levels()[id] || "show"; }
    function colorOf(id) {
        for (const c of calendars) if (c.id === id && c.color) return c.color;
        return Kirigami.Theme.highlightColor;
    }
    function calendarName(id) {
        for (const c of calendars) if (c.id === id) return c.name;
        return "";
    }
    /** an all-day "2026-10-20" is a local date; a timed one is an ISO instant */
    function startOf(e) { return e.allDay ? localDate(e.start) : new Date(e.start); }
    function endOf(e) { return e.allDay ? localDate(e.end) : new Date(e.end); }
    function localDate(s) { const p = s.split("-"); return new Date(+p[0], +p[1] - 1, +p[2]); }
    function dayKey(d) { return Qt.formatDate(d, "yyyy-MM-dd"); }

    /** events not hidden and not over yet (ongoing ones included) */
    function upcoming() {
        const t = now.getTime();
        return events.filter(e => levelOf(e.calendarId) !== "hide" && endOf(e).getTime() > t
            || (e.allDay && dayKey(startOf(e)) === dayKey(now) && levelOf(e.calendarId) !== "hide"));
    }
    function dayLabel(e) {
        const d = startOf(e);
        const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const diff = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - today) / 86400000);
        if (diff < 0 && endOf(e) <= today) return Qt.formatDate(d, i18nc("day heading in the list, Qt format", "ddd, MMM d")); // over (seen by scrolling back)
        if (diff <= 0) return i18n("Today");
        if (diff === 1) return i18n("Tomorrow");
        return Qt.formatDate(d, i18nc("day heading in the list, Qt format", "ddd, MMM d"));
    }
    /** events (not hidden) on the given day; all-day events end the day before their end date */
    function eventsOn(d) {
        const a = new Date(d.getFullYear(), d.getMonth(), d.getDate()), b = new Date(a.getTime() + 86400000);
        return events.filter(e => levelOf(e.calendarId) !== "hide" && startOf(e) < b && endOf(e) > a);
    }
    /** why there is nothing to show, or "" */
    function status() {
        if (!alive) return i18n("The helper is not running.\nRun the Mail Widget's contents/install-bridge.sh once.");
        if (calendars.length === 0) return i18n("No calendars yet.\nAdd one in the widget's settings.");
        return "";
    }
    function timeOf(e) {
        if (e.allDay) return i18n("All day");
        return Qt.formatTime(new Date(e.start), "H:mm") + "–" + Qt.formatTime(new Date(e.end), "H:mm");
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            if (source.indexOf("mailbridge/token") >= 0) {
                root.token = (data.stdout || "").trim();
                root.pushLevels();
            }
            disconnectSource(source);
        }
        function run(cmd) { connectSource(cmd); }
    }
    function loadToken() { exec.run("sh -c 'cat \"$HOME/.config/mailbridge/token\" 2>/dev/null'"); }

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
        if (!token) { loadToken(); return; }
        request("GET", "/calendar", undefined, (x) => {
            if (x.status !== 200) { root.alive = false; if (x.status === 401) root.token = ""; return; }
            const s = JSON.parse(x.responseText);
            root.calendars = s.calendars || [];
            root.events = s.events || [];
            root.alive = !!s.alive;
            root.refreshGoogle();
            for (const a of s.actions || []) if (a.type === "calendar-open") root.openDay(a.date ? localDate(a.date) : now);
        });
    }
    /** the notification settings live in the widget; the helper uses them for the notifications */
    function pushLevels() { if (token) request("POST", "/calendar/prefs", { levels: levels() }); }
    Connections {
        target: Plasmoid.configuration
        function onLevelsChanged() { root.pushLevels(); }
    }

    /** open with the browser chosen in System Settings (Default Applications) */
    function openUrl(url) {
        Qt.openUrlExternally(url);
        if (!onDesktop) root.expanded = false;
    }
    function openDay(d) {
        openUrl(Plasmoid.configuration.dayUrl
            .replace("{y}", d.getFullYear()).replace("{m}", d.getMonth() + 1).replace("{d}", d.getDate()));
    }
    function newEvent() { openUrl(Plasmoid.configuration.newUrl); }

    Timer {
        interval: root.needsSetup ? 4000 : 15000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Open today")
            icon.name: "view-calendar-day"
            onTriggered: root.openDay(root.now)
        },
        PlasmaCore.Action {
            text: i18n("New event")
            icon.name: "list-add"
            onTriggered: root.newEvent()
        }
    ]

    // ---- panel: today's date on a calendar icon --------------------------------
    compactRepresentation: MouseArea {
        Layout.minimumWidth: Kirigami.Units.iconSizes.small
        onClicked: root.expanded = !root.expanded
        Kirigami.Icon {
            anchors.fill: parent
            source: "view-calendar"
            opacity: root.alive ? 1 : 0.5
        }
        PlasmaComponents.Label {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: parent.height * 0.08
            text: root.now.getDate()
            font.pixelSize: parent.height * 0.38
            font.bold: true
        }
    }

    // ---- desktop (and the panel popup) ----------------------------------------
    // The layout follows only the widget's box (resize it in edit mode), like the iOS widgets:
    //   small  → today's events in time order
    //   medium → the 1–31 month (tap a day: its events on top)
    //   large  → the month on the left, the agenda on the right (like Google Calendar's iOS widget)
    fullRepresentation: Item {
        id: full
        readonly property real gu: Kirigami.Units.gridUnit
        /** the smallest box (a 2×1 piece on a desktop grid): the next event only */
        readonly property bool tiny: !root.needsSetup && width < gu * 18 && height < gu * 8
        readonly property int mode: root.needsSetup || tiny ? -1 : width >= gu * 24 ? 2 : (width >= gu * 13 && height >= gu * 12 ? 1 : 0)
        Layout.preferredWidth: gu * 26
        Layout.preferredHeight: gu * 14
        Layout.minimumWidth: gu * 6
        Layout.minimumHeight: gu * 3

        readonly property real rowHeight: gu * 2.3
        readonly property real headerHeight: gu * 1.3
        readonly property color accent: Kirigami.Theme.negativeTextColor
        property var dayOverlay: null // medium: the day whose events are shown on top of the month

        /** every event (not hidden) with day headings, and where `from` starts (the first one not over yet) */
        function agendaAll(from) {
            const items = [];
            let lastDay = "", start = -1;
            const today = root.dayKey(from) === root.dayKey(root.now);
            const begin = today ? root.now : new Date(from.getFullYear(), from.getMonth(), from.getDate());
            for (const e of root.events) {
                if (root.levelOf(e.calendarId) === "hide") continue;
                const label = root.dayLabel(e);
                const ahead = !(root.endOf(e) <= begin && !(e.allDay && today && root.dayKey(root.startOf(e)) === root.dayKey(root.now)));
                if (label !== lastDay || (ahead && start < 0)) {
                    if (ahead && start < 0) start = items.length;
                    items.push({ header: label });
                } else if (ahead && start < 0) {
                    start = items.length;
                }
                items.push({ event: e });
                lastDay = label;
            }
            return { items: items, start: start < 0 ? items.length : start };
        }

        // scrolls: down for later events, up for earlier ones; goes back to `from` when left alone
        component AgendaList: Item {
            id: listArea
            property date from: root.now
            readonly property var all: full.agendaAll(listArea.from)
            readonly property real startY: {
                let y = 0;
                for (let i = 0; i < all.start; i++) y += all.items[i].header !== undefined ? full.headerHeight : full.rowHeight;
                return y;
            }
            readonly property bool nothingAhead: all.start >= all.items.length
            property double touched: 0
            function home() { flick.contentY = Math.max(0, Math.min(startY, flick.contentHeight - flick.height)); }
            onFromChanged: { touched = 0; Qt.callLater(home); }
            onStartYChanged: if (Date.now() - touched > 90000) Qt.callLater(home)
            Timer { interval: 15000; repeat: true; running: true; onTriggered: if (listArea.touched && !flick.moving && Date.now() - listArea.touched > 90000) { listArea.touched = 0; listArea.home(); } }
            Flickable {
                id: flick
                anchors.fill: parent
                clip: true
                contentWidth: width
                contentHeight: column.height + Math.max(0, height - (column.height - listArea.startY)) // room so `from` can sit at the top
                boundsBehavior: Flickable.StopAtBounds
                onMovementStarted: listArea.touched = Date.now()
                onMovementEnded: listArea.touched = Date.now()
                Component.onCompleted: listArea.home()
                Column {
                    id: column
                    width: flick.width
                    spacing: 0
                    Repeater {
                        model: listArea.all.items
                        delegate: Loader {
                            required property var modelData
                            width: column.width
                            height: modelData.header !== undefined ? full.headerHeight : full.rowHeight
                            sourceComponent: modelData.header !== undefined ? headerComp : rowComp
                            Component {
                                id: headerComp
                                PlasmaComponents.Label {
                                    text: modelData.header
                                    verticalAlignment: Text.AlignBottom
                                    font.bold: true
                                    opacity: 0.7
                                    font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                                }
                            }
                            Component {
                                id: rowComp
                                EventRow {
                                    event: modelData.event
                                    color: root.colorOf(modelData.event.calendarId)
                                    past: new Date(modelData.event.end) < root.now && !(modelData.event.allDay && root.dayKey(root.startOf(modelData.event)) === root.dayKey(root.now))
                                    onClicked: root.detail = modelData.event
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
                visible: listArea.nothingAhead && flick.contentY >= listArea.startY - 1
                text: root.status() || i18n("No upcoming events")
            }
        }

        /** one day's events in time order (small, and the medium overlay) */
        component DayList: Item {
            id: dayArea
            property date day: root.now
            readonly property var list: root.eventsOn(day)
            ColumnLayout {
                anchors.fill: parent
                spacing: 0
                Repeater {
                    model: dayArea.list.slice(0, Math.max(0, Math.floor(dayArea.height / full.rowHeight)))
                    EventRow {
                        required property var modelData
                        event: modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: full.rowHeight
                        color: root.colorOf(modelData.calendarId)
                        past: !modelData.allDay && new Date(modelData.end) < root.now
                        onClicked: root.detail = modelData
                    }
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    visible: dayArea.list.length === 0
                    text: root.status() || i18n("No events")
                    wrapMode: Text.WordWrap
                    opacity: 0.6
                }
                Item { Layout.fillHeight: true }
            }
        }

        component PlusButton: PlasmaComponents.ToolButton {
            icon.name: "list-add"
            display: PlasmaComponents.AbstractButton.IconOnly
            text: i18n("New event")
            onClicked: root.newEvent()
        }

        Loader {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            active: root.needsSetup
            visible: !smallSetup.visible
            sourceComponent: GoogleSetup {
                service: "calendar"
                status: root.google?.calendar
                request: root.request
                extra: i18n("A calendar's secret iCal address can be added in the widget's settings instead.")
            }
        }
        PlasmaComponents.Label {
            id: smallSetup
            visible: root.needsSetup && full.width < full.gu * 18 && full.height < full.gu * 8
            anchors.centerIn: parent
            width: parent.width - full.gu
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            text: i18n("Make it larger to set it up")
        }
        // smallest: the next event and when it starts
        RowLayout {
            id: nextEvent
            readonly property var event: root.upcoming()[0] ?? null
            visible: full.tiny
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing * 2
            spacing: Kirigami.Units.largeSpacing
            Rectangle {
                visible: !!nextEvent.event
                Layout.fillHeight: true
                Layout.preferredWidth: 4
                radius: 2
                color: nextEvent.event ? root.colorOf(nextEvent.event.calendarId) : "transparent"
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    opacity: 0.85
                    visible: !!nextEvent.event
                    text: nextEvent.event ? root.dayLabel(nextEvent.event) + " " + root.timeOf(nextEvent.event) : ""
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    textFormat: Text.PlainText
                    font.bold: true
                    text: nextEvent.event ? nextEvent.event.title : root.status() || i18n("No upcoming events")
                }
            }
            TapHandler { enabled: !!nextEvent.event; onTapped: root.openDay(root.startOf(nextEvent.event)) }
        }

        // small: today's events
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            visible: full.mode === 0
            spacing: 0
            RowLayout {
                Layout.fillWidth: true
                PlasmaComponents.Label {
                    text: Qt.locale().dayName(root.now.getDay(), Locale.ShortFormat)
                    color: full.accent
                    font.bold: true
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    text: root.now.getDate()
                    font.pixelSize: full.gu * 1.6
                    font.weight: Font.Light
                    TapHandler { onTapped: root.openDay(root.now) }
                }
                PlusButton {}
            }
            DayList { Layout.fillWidth: true; Layout.fillHeight: true; day: root.now }
        }

        // medium: the month; a tapped day's events on top. If the events cannot be read, say why under the month
        PlasmaComponents.Label {
            id: monthProblem
            visible: full.mode === 1 && root.status() !== ""
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Kirigami.Units.smallSpacing }
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            font: Kirigami.Theme.smallFont
            color: Kirigami.Theme.negativeTextColor
            text: root.status()
        }
        MonthView {
            id: monthMedium
            anchors.fill: parent
            anchors.bottomMargin: Kirigami.Units.smallSpacing + (monthProblem.visible ? monthProblem.implicitHeight + Kirigami.Units.smallSpacing : 0)
            anchors.margins: Kirigami.Units.smallSpacing
            visible: full.mode === 1
            widget: root
            onPlus: root.newEvent()
            onPicked: (day) => full.dayOverlay = day
        }
        Rectangle {
            anchors.fill: parent
            visible: full.mode === 1 && full.dayOverlay !== null
            radius: Kirigami.Units.cornerRadius * 2
            color: Kirigami.Theme.backgroundColor
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            TapHandler {} // keep taps from reaching the month below
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                RowLayout {
                    Layout.fillWidth: true
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: full.dayOverlay ? (root.dayKey(full.dayOverlay) === root.dayKey(root.now) ? i18n("Today")
                            : Qt.formatDate(full.dayOverlay, i18nc("day heading in the list, Qt format", "ddd, MMM d"))) : ""
                        font.bold: true
                    }
                    PlasmaComponents.ToolButton {
                        icon.name: "view-calendar-day"
                        display: PlasmaComponents.AbstractButton.IconOnly
                        text: i18n("Open in calendar")
                        onClicked: { root.openDay(full.dayOverlay); full.dayOverlay = null; }
                    }
                    PlasmaComponents.ToolButton {
                        icon.name: "window-close"
                        display: PlasmaComponents.AbstractButton.IconOnly
                        text: i18n("Close")
                        onClicked: full.dayOverlay = null
                    }
                }
                DayList { Layout.fillWidth: true; Layout.fillHeight: true; day: full.dayOverlay || root.now }
            }
        }

        // large: the month on the left, the agenda on the right
        RowLayout {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.largeSpacing * 2
            visible: full.mode === 2
            MonthView {
                id: monthLarge
                Layout.fillHeight: true
                // a layout fills by default: keep the month to half the box (at most ~20 characters) so the agenda gets the rest
                Layout.fillWidth: false
                Layout.preferredWidth: Math.min(parent.width * 0.5, full.gu * 20)
                Layout.maximumWidth: Layout.preferredWidth
                widget: root
                onPlus: root.newEvent()
            }
            AgendaList { Layout.fillWidth: true; Layout.fillHeight: true; from: monthLarge.selected }
        }

        // detail card for a clicked event
        Rectangle {
            anchors.fill: parent
            visible: root.detail !== null
            radius: Kirigami.Units.cornerRadius * 2
            color: Kirigami.Theme.backgroundColor
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            TapHandler {} // keep clicks from reaching the list below
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing
                RowLayout {
                    Layout.fillWidth: true
                    Rectangle {
                        Layout.preferredWidth: 4
                        Layout.fillHeight: true
                        radius: 2
                        color: root.detail ? root.colorOf(root.detail.calendarId) : "transparent"
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: root.detail ? root.detail.title : ""
                        font.bold: true
                        font.pixelSize: full.gu * 1.1
                        wrapMode: Text.WordWrap
                        textFormat: Text.PlainText
                    }
                }
                PlasmaComponents.Label {
                    text: root.detail ? root.dayLabel(root.detail) + "  " + root.timeOf(root.detail) : ""
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    visible: !!(root.detail && root.detail.location)
                    text: root.detail ? root.detail.location : ""
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    opacity: 0.8
                }
                PlasmaComponents.Label {
                    text: root.detail ? root.calendarName(root.detail.calendarId) : ""
                    opacity: 0.6
                    font: Kirigami.Theme.smallFont
                }
                Item { Layout.fillHeight: true }
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    PlasmaComponents.Button {
                        text: i18n("Open in calendar")
                        icon.name: "view-calendar-day"
                        onClicked: { root.openDay(root.startOf(root.detail)); root.detail = null; }
                    }
                    PlasmaComponents.Button {
                        text: i18n("Close")
                        onClicked: root.detail = null
                    }
                }
            }
        }
    }
}
