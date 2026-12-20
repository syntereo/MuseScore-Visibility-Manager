import MuseScore 3.0
import FileIO 3.0
import QtQuick 2.15

MuseScore {
    title: "Dev Launcher: Visibility Manager (Beta 6_12)"
    description: "Hot-reloads Visibility_v6_12_beta.qml from disk via FileIO"
    version: "1.2"
    pluginType: "dialog"
    width: 1080
    height: 1080

    FileIO {
        id: qmlReader
        onError: function(msg) {
            errText.text = "FileIO Read Error:\n\n" + msg + "\n\nExpected path: " + source
            errBox.visible = true
            errText.selectAll()
            errText.copy()
        }
    }

    Rectangle {
        id: errBox
        width: 1080
        height: 1080
        color: "#1B1E24"
        visible: false

        TextEdit {
            id: errText
            anchors.fill: parent
            anchors.margins: 24
            color: "#FCA5A5"
            selectionColor: "#4F46E5"
            selectedTextColor: "#FFFFFF"
            font.family: "Consolas"
            font.pixelSize: 14
            wrapMode: TextEdit.Wrap
            readOnly: true
            selectByMouse: true
        }
    }

    onRun: {
        var dir = String(Qt.resolvedUrl(".")).replace(/^file:\/\/\//, "")
        var targetPath = dir + "Visibility_v6_12_beta.qml"
        qmlReader.source = targetPath
        var code = qmlReader.read()
        if (!code || code === "") {
            errText.text = "Could not read file (empty or missing):\n" + targetPath
            errBox.visible = true
            errText.selectAll()
            errText.copy()
            return
        }
        try {
            var dlg = Qt.createQmlObject(code, this, "Visibility_v6_12_beta.qml")
            if (dlg && dlg.onRun) dlg.onRun()
        } catch (e) {
            errText.text = "QML Compile Error in Visibility_v6_12_beta.qml:\n\n" + String(e)
            errBox.visible = true
            errText.selectAll()
            errText.copy()
        }
    }
}
