import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property alias cfg_size: size.currentIndex
    property alias cfg_interval: interval.value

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
        QQC2.SpinBox {
            id: interval
            Kirigami.FormData.label: i18n("Refresh every (seconds):")
            from: 2
            to: 120
        }
    }
}
