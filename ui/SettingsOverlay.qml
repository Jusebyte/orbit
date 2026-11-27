import QtQuick 2.15
import "../core"
import "../core/Shortcuts.js" as Shortcuts
import "../sound"

FocusScope {
    id: root
    // `open` is parent-controlled (`theme.qml` binds it to settingsOpen).
    // Never assign to it here: an imperative assignment would remove that QML
    // binding and could leave the shell believing the hidden overlay is open.
    property bool open: false
    signal closeRequested()
    visible: open
    focus: open

    onOpenChanged: {
        if (open)
            forceActiveFocus();
    }

    readonly property var rows: [
        { key: "accent", label: "Accent", value: Theme.accentName === "mint" ? "Mint" : Theme.accentName === "violet" ? "Violet" : Theme.accentName === "amber" ? "Amber" : "Cyan" },
        { key: "motion", label: "Motion", value: Theme.motionLevel === 2 ? "Full" : Theme.motionLevel === 1 ? "Reduced" : "Off" },
        { key: "homeart", label: "Home tiles", value: Theme.homeArtMode === 0 ? "Mix" : Theme.homeArtMode === 1 ? "Screenshots" : "Banners" },
        { key: "volume", label: "Discovery volume", value: Math.round(Theme.trailerVolume * 100) + "%" },
        { key: "detailvideo", label: "Details trailer", value: Theme.detailTrailer ? "On · muted" : "Off" },
        { key: "ratings", label: "Rating badges", value: Theme.showRatings ? "On" : "Off" },
        { key: "reset", label: "Reset Orbit settings", value: "Defaults" }
    ]
    property int index: 0

    readonly property var hints: root.open
        ? [ { glyph: "A", label: "Change" }, { glyph: "B", label: "Close" }, { glyph: "dpad", label: "Navigate" } ]
        : []

    function change(step) {
        var key = rows[index].key;
        if (key === "accent") {
            var names = ["mint", "violet", "amber", "cyan"];
            var i = names.indexOf(Theme.accentName);
            Theme.setAccent(names[(i + step + names.length) % names.length]);
        } else if (key === "motion") {
            Theme.motionLevel = (Theme.motionLevel + step + 3) % 3;
            Theme.saveSettings();
        } else if (key === "homeart") {
            Theme.homeArtMode = (Theme.homeArtMode + step + 3) % 3;
            Theme.saveSettings();
        } else if (key === "volume") {
            Theme.trailerVolume = Math.max(0, Math.min(1, Theme.trailerVolume + step * 0.10));
            Theme.saveSettings();
        } else if (key === "detailvideo") {
            Theme.detailTrailer = !Theme.detailTrailer;
            Theme.saveSettings();
        } else if (key === "ratings") {
            Theme.showRatings = !Theme.showRatings;
            Theme.saveSettings();
        } else if (key === "reset") {
            Theme.resetSettings();
        }
        Sound.tick();
    }

    function move(step) {
        var next = Math.max(0, Math.min(rows.length - 1, index + step));
        if (next === index) Sound.edge();
        else { index = next; Sound.tick(); }
    }

    Keys.onPressed: {
        if (!root.open) return;
        if (event.isAutoRepeat) return;
        if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
            event.accepted = true;
            change(event.key === Qt.Key_Left ? -1 : 1);
            return;
        }
        if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            event.accepted = true;
            move(event.key === Qt.Key_Up ? -1 : 1);
            return;
        }
        if (api.keys.isAccept(event)) {
            event.accepted = true;
            change(1);
            return;
        }
        if (api.keys.isCancel(event) || Shortcuts.isCustomizeShortcut(event)) {
            event.accepted = true;
            Sound.cancel();
            // Ask the shell to change its single source of truth. Do not write
            // root.open here; it is bound to theme.qml's settingsOpen property.
            root.closeRequested();
            return;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.025, 0.028, 0.038, 0.94)
        visible: root.open
        opacity: root.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durView; easing.type: Theme.easeSoft } }

        Rectangle {
            anchors.fill: parent
            anchors.margins: Theme.dp(54)
            radius: Theme.dp(28)
            color: Qt.rgba(1, 1, 1, 0.045)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.12)

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Theme.dp(7)
                radius: Theme.dp(4)
                color: Theme.accent
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: Theme.dp(58)
                anchors.top: parent.top
                anchors.topMargin: Theme.dp(48)
                width: parent.width - Theme.dp(116)
                spacing: Theme.dp(22)

                Row {
                    spacing: Theme.dp(18)
                    Text {
                        text: "ORBIT / CUSTOMIZE"
                        color: Theme.text
                        font.family: Theme.sans
                        font.weight: Font.Bold
                        font.pixelSize: Theme.dp(36)
                    }
                    Rectangle {
                        width: Theme.dp(10); height: width; radius: width / 2
                        color: Theme.accent
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: "saved locally in Pegasus memory"
                        color: Theme.textMuted
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(15)
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                Text {
                    width: parent.width
                    text: "Tune the parts that affect feel, media and presentation. Changes apply immediately."
                    color: Theme.textSecondary
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(18)
                    wrapMode: Text.WordWrap
                }

                Column {
                    width: parent.width
                    spacing: Theme.dp(9)

                    Repeater {
                        model: root.rows
                        delegate: Rectangle {
                            width: parent.width
                            height: Theme.dp(62)
                            radius: Theme.dp(14)
                            color: index === root.index ? Theme.accentWash : Qt.rgba(1,1,1,0.035)
                            border.width: index === root.index ? 2 : 1
                            border.color: index === root.index ? Theme.accent : Qt.rgba(1,1,1,0.08)
                            Behavior on color { ColorAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft } }
                            Behavior on border.color { ColorAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft } }
                            Behavior on border.width { NumberAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft } }

                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: index === root.index ? Theme.dp(4) : 0
                                radius: width / 2
                                color: Theme.accent
                                Behavior on width { NumberAnimation { duration: Theme.durQuick; easing.type: Theme.easeFocus } }
                            }

                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.dp(22)
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                color: Theme.text
                                font.family: Theme.sans
                                font.weight: index === root.index ? Font.DemiBold : Font.Medium
                                font.pixelSize: Theme.dp(18)
                            }
                            Text {
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.dp(22)
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.value
                                color: index === root.index ? Theme.accent : Theme.textSecondary
                                font.family: Theme.sans
                                font.weight: Font.DemiBold
                                font.pixelSize: Theme.dp(16)
                            }
                        }
                    }
                }
            }
        }
    }
}
