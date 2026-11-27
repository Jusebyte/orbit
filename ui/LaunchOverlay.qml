import QtQuick 2.15
import "../core"
import "../sound"

Item {
    id: overlay

    property var game: null
    readonly property bool running: sequence.running
    readonly property int countdownMs: 2000
    readonly property int gameTakeoverSlackMs: 1500
    readonly property int dipMs: Math.round(260 * Theme.motionFactor)

    signal finished()

    function begin(targetGame) {
        if (sequence.running || !targetGame)
            return;
        game = targetGame;
        frame.heroSource = targetGame.assets.background;
        frame.boxSource = targetGame.assets.boxFront;
        frame.logoSource = targetGame.assets.logo;
        frame.title = targetGame.title;
        frame.opacity = 0.0;
        frame.artOpacity = 1.0;
        frame.artScale = 1.06;
        sequence.start();
    }

    function cancel() {
        if (!sequence.running)
            return;
        sequence.stop();
        resetTimer.stop();
        reset();
        Sound.cancel();
        finished();
    }

    function reset() {
        frame.opacity = 0.0;
        frame.heroSource = "";
        frame.boxSource = "";
        frame.logoSource = "";
        frame.title = "";
        game = null;
    }

    LaunchFrame {
        id: frame
        anchors.fill: parent
        opacity: 0.0
        visible: opacity > 0.001
    }

    // The first two seconds are a real cancel window. Nothing launches until the
    // countdown finishes, so a mistaken press can be safely undone.
    SequentialAnimation {
        id: sequence

        ParallelAnimation {
            NumberAnimation {
                target: frame
                property: "opacity"
                to: 1.0
                duration: Theme.durLaunch
                easing.type: Theme.easeCinematic
            }
            NumberAnimation {
                target: frame
                property: "artScale"
                to: 1.0
                duration: Theme.durLaunch
                easing.type: Theme.easeSoft
            }
        }

        PauseAnimation { duration: overlay.countdownMs }

        NumberAnimation {
            target: frame
            property: "artOpacity"
            to: 0.0
            duration: overlay.dipMs
            easing.type: Theme.easeCinematic
        }

        PauseAnimation { duration: Math.round(120 * Theme.motionFactor) }

        ScriptAction {
            script: {
                resetTimer.restart();
                if (overlay.game)
                    overlay.game.launch();
            }
        }
    }

    Timer {
        id: resetTimer
        interval: overlay.gameTakeoverSlackMs
        onTriggered: {
            overlay.reset();
            overlay.finished();
        }
    }

    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.dp(76)
        width: Theme.dp(520)
        height: Theme.dp(76)
        radius: height / 2
        color: Qt.rgba(0.03, 0.04, 0.055, 0.86)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.16)
        visible: sequence.running

        Row {
            anchors.centerIn: parent
            spacing: Theme.dp(16)

            Rectangle {
                width: Theme.dp(12); height: width; radius: width / 2
                color: Theme.accent
                anchors.verticalCenter: parent.verticalCenter
                SequentialAnimation on opacity {
                    running: Theme.ambientMotion
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.32; duration: Theme.durLaunchPulse; easing.type: Theme.easeAmbient }
                    NumberAnimation { to: 1.0; duration: Theme.durLaunchPulse; easing.type: Theme.easeAmbient }
                }
            }

            Text {
                text: "LAUNCHING  ·  B TO CANCEL"
                color: Theme.text
                font.family: Theme.sans
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(17)
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
