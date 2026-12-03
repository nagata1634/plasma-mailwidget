import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_size: size.currentIndex
    property alias cfg_interval: interval.value
    property string cfg_label
    property string cfg_labelName
    property alias cfg_unreadOnly: unreadOnly.checked
    property string cfg_labelChoices
    readonly property var choices: {
        let list = [];
        try { list = JSON.parse(cfg_labelChoices); } catch (e) {}
        if (!list.some(l => l.id === "INBOX")) list.unshift({ id: "INBOX", name: i18n("Inbox") });
        if (!list.some(l => l.id === cfg_label)) list.push({ id: cfg_label, name: cfg_labelName || cfg_label });
        return list;
    }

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
        QQC2.Label {
            text: i18n("Labels appear here after Gmail is connected. Choosing a label or unread only works with Gmail directly (not through Thunderbird).")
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
    }
}
