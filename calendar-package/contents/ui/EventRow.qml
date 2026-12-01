import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

// One event: a bar in the calendar's color, the title, and the time (and place). Finished events are dimmed.
Item {
    id: row
    required property var event
    property string color: Kirigami.Theme.highlightColor
    property bool past: false
    signal clicked()

    function timeText() {
        if (event.allDay) return i18n("All day");
        const s = new Date(event.start), e = new Date(event.end);
        return Qt.formatTime(s, "H:mm") + "–" + Qt.formatTime(e, "H:mm");
    }

    RowLayout {
        anchors.fill: parent
        spacing: Kirigami.Units.smallSpacing
        opacity: row.past ? 0.5 : 1
        Rectangle {
            Layout.fillHeight: true
            Layout.topMargin: 2
            Layout.bottomMargin: 2
            Layout.preferredWidth: 4
            radius: 2
            color: row.color
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: row.event.title
                font.bold: true
                elide: Text.ElideRight
                textFormat: Text.PlainText
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: row.timeText() + (row.event.location ? "  " + row.event.location : "")
                elide: Text.ElideRight
                textFormat: Text.PlainText
                opacity: 0.75
                font: Kirigami.Theme.smallFont
            }
        }
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: row.clicked() }
}
