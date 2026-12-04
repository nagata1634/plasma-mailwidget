import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

// One message: sender (bold if unread), subject, date on the right. Read mail is dimmed.
Rectangle {
    id: card
    required property var message
    signal clicked()
    signal markRead()

    radius: Kirigami.Units.cornerRadius * 2
    clip: true   // 何があっても文字をカードの外へ出さない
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
            // 長い件名の幅で広がらないように（広がると右へはみ出し、… で切れない。2026-12-04）
            Layout.preferredWidth: 0
            Layout.minimumWidth: 0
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
            visible: !readButton.visible
            text: card.shortDate(card.message.date)
            font.bold: !card.message.read
        }
        PlasmaComponents.ToolButton { // open nothing: just remove "unread" in Gmail
            id: readButton
            visible: hover.hovered && !card.message.read
            Layout.alignment: Qt.AlignVCenter
            icon.name: "mail-mark-read"
            text: i18n("Mark as read")
            display: PlasmaComponents.AbstractButton.IconOnly
            onClicked: card.markRead()
            PlasmaComponents.ToolTip { text: readButton.text }
        }
    }

    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: card.clicked() }
}
