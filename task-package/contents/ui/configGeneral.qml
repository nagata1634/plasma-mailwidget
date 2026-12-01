import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM
import org.kde.plasma.plasma5support as P5Support

KCM.SimpleKCM {
    id: page
    property string cfg_addList: ""
    property var lists: []

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            const token = (data.stdout || "").trim();
            disconnectSource(source);
            const x = new XMLHttpRequest();
            x.open("GET", "http://127.0.0.1:47819/tasks");
            x.setRequestHeader("X-Mailbridge-Token", token);
            x.onreadystatechange = () => {
                if (x.readyState === XMLHttpRequest.DONE && x.status === 200) page.lists = JSON.parse(x.responseText).lists || [];
            };
            x.send();
        }
    }
    Component.onCompleted: exec.connectSource("sh -c 'cat \"$HOME/.config/mailbridge/token\" 2>/dev/null'")

    Kirigami.FormLayout {
        QQC2.ComboBox {
            Kirigami.FormData.label: i18n("Add new tasks to:")
            model: page.lists.map(l => l.name)
            currentIndex: Math.max(0, page.lists.findIndex(l => l.id === page.cfg_addList))
            onActivated: (i) => page.cfg_addList = page.lists[i].id
            enabled: page.lists.length > 0
        }
        QQC2.Label {
            text: i18n("The lists come from the widget's Thunderbird. For Google Tasks, install the add-on “Provider for Google Calendar” there and add your Google account's task lists.")
            wrapMode: Text.WordWrap
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            opacity: 0.7
        }
    }
}
