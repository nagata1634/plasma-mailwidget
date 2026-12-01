import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

// One message: sender (bold if unread), subject, date on the right. Read mail is dimmed.
Rectangle {
    id: card
    required property var message
    signal clicked()

    radius: Kirigami.Units.cornerRadius * 2
    color: hover.hovered ? Qt.lighter(Kirigami.Theme.backgroundColor, 1.15) : Kirigami.Theme.backgroundColor
    Kirigami.Theme.colorSet: Kirigami.Theme.View
    Kirigami.Theme.inherit: false

    function shortDate(iso) {
        const d = new Date(iso);
        const now = new Date();
        if (d.toDateString() === now.toDateString()) return Qt.formatTime(d, "H:mm");
        if (d.getFullYear() === now.getFullYear()) return Qt.formatDate(d, i18nc("date of a message from this year, Qt format", "MMM d"));
        return Qt.formatDate(d, i18nc("date of a message from an earlier year, Qt format", "yyyy/M/d"));
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.largeSpacing
        anchors.rightMargin: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.smallSpacing
        opacity: card.message.read ? 0.55 : 1

        Rectangle { // unread dot
            visible: !card.message.read
            Layout.preferredWidth: Kirigami.Units.smallSpacing * 2
            Layout.preferredHeight: width
            radius: width / 2
            color: Kirigami.Theme.highlightColor
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: card.message.from
                font.bold: !card.message.read
                elide: Text.ElideRight
                textFormat: Text.PlainText
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: card.message.subject
                elide: Text.ElideRight
                textFormat: Text.PlainText
                opacity: 0.8
            }
        }
        PlasmaComponents.Label {
            Layout.alignment: Qt.AlignTop | Qt.AlignRight
            Layout.topMargin: Kirigami.Units.smallSpacing
            text: card.shortDate(card.message.date)
            font.bold: !card.message.read
        }
    }

    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: card.clicked() }
}
