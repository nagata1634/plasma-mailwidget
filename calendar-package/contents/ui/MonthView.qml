import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

// A 1–31 month grid like Plasma's own calendar: ‹ Today › to move between months, today filled,
// the selected day framed, and up to three dots in the colors of the calendars that have events that day.
ColumnLayout {
    id: month
    required property var widget        // the PlasmoidItem (data and helpers)
    property date selected: widget.now
    property int year: widget.now.getFullYear()
    property int monthIndex: widget.now.getMonth()
    property bool showPlus: true
    readonly property color accent: Kirigami.Theme.negativeTextColor
    readonly property real gu: Kirigami.Units.gridUnit
    spacing: 0

    signal plus()
    signal picked(date day) // a day was tapped

    function shift(n) {
        const d = new Date(year, monthIndex + n, 1);
        year = d.getFullYear();
        monthIndex = d.getMonth();
    }
    function goToday() {
        year = widget.now.getFullYear();
        monthIndex = widget.now.getMonth();
        selected = widget.now;
    }

    readonly property var first: new Date(year, monthIndex, 1)
    readonly property int offset: first.getDay()
    readonly property int rows: Math.ceil((offset + new Date(year, monthIndex + 1, 0).getDate()) / 7)
    /** "yyyy-MM-dd" → calendar colors of the events that day (all-day events spanning days count on each day) */
    readonly property var dots: {
        const map = {};
        for (const e of widget.events) {
            if (widget.levelOf(e.calendarId) === "hide") continue;
            const s = widget.startOf(e), en = widget.endOf(e);
            let d = new Date(s.getFullYear(), s.getMonth(), s.getDate());
            const last = e.allDay ? new Date(en.getTime() - 1) : en;
            for (let i = 0; i < 40 && d <= last; i++) {
                const k = widget.dayKey(d);
                const c = widget.colorOf(e.calendarId);
                if (!map[k]) map[k] = [];
                if (map[k].indexOf(c) < 0 && map[k].length < 3) map[k].push(c);
                d = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1);
            }
        }
        return map;
    }

    RowLayout {
        Layout.fillWidth: true
        PlasmaComponents.Label {
            Layout.fillWidth: true
            text: Qt.formatDate(month.first, i18nc("month heading, Qt format", "MMMM yyyy"))
            font.bold: true
        }
        PlasmaComponents.ToolButton { icon.name: "go-previous"; onClicked: month.shift(-1); display: PlasmaComponents.AbstractButton.IconOnly; text: i18n("Previous month") }
        PlasmaComponents.ToolButton { text: i18n("Today"); onClicked: month.goToday() }
        PlasmaComponents.ToolButton { icon.name: "go-next"; onClicked: month.shift(1); display: PlasmaComponents.AbstractButton.IconOnly; text: i18n("Next month") }
        PlasmaComponents.ToolButton {
            visible: month.showPlus
            icon.name: "list-add"
            display: PlasmaComponents.AbstractButton.IconOnly
            text: i18n("New event")
            onClicked: month.plus()
        }
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        columns: 7
        rowSpacing: 0
        columnSpacing: 0
        Repeater {
            model: 7
            PlasmaComponents.Label {
                required property int index
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: Qt.locale().dayName(index, Locale.NarrowFormat)
                font.bold: true
                opacity: 0.7
            }
        }
        Repeater {
            model: month.rows * 7
            Item {
                id: cell
                required property int index
                readonly property date day: new Date(month.year, month.monthIndex, index - month.offset + 1)
                readonly property bool inMonth: day.getMonth() === month.monthIndex
                readonly property bool today: widget.dayKey(day) === widget.dayKey(widget.now)
                readonly property bool chosen: widget.dayKey(day) === widget.dayKey(month.selected)
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: month.gu * 1.4
                Rectangle { // selected day
                    anchors.fill: parent
                    anchors.margins: 2
                    radius: Kirigami.Units.cornerRadius
                    color: Kirigami.Theme.textColor
                    opacity: cell.chosen && !cell.today ? 0.15 : (hover.hovered ? 0.08 : 0)
                }
                Rectangle { // today
                    anchors.centerIn: label
                    width: Math.min(cell.width, cell.height) * 0.8
                    height: width
                    radius: width / 2
                    color: month.accent
                    visible: cell.today
                }
                PlasmaComponents.Label {
                    id: label
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -parent.height * 0.08
                    text: cell.day.getDate()
                    color: cell.today ? "white" : Kirigami.Theme.textColor
                    opacity: cell.inMonth ? 1 : 0.35
                    font.bold: cell.today
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: parent.height * 0.08
                    spacing: 2
                    opacity: cell.inMonth ? 1 : 0.35
                    Repeater {
                        model: month.dots[widget.dayKey(cell.day)] || []
                        Rectangle { required property var modelData; width: 4; height: 4; radius: 2; color: modelData }
                    }
                }
                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: {
                        month.selected = cell.day;
                        month.picked(cell.day);
                        if (!cell.inMonth) { month.year = cell.day.getFullYear(); month.monthIndex = cell.day.getMonth(); }
                    }
                    onDoubleTapped: widget.openDay(cell.day)
                }
            }
        }
    }
}
