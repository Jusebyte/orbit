import QtQuick 2.15
import "../core"

Item {
    id: root

    property real cornerRadius: Theme.dp(Theme.radiusCover)
    property real gapWidth: 0
    property bool active: false
    property real pulse: 0

    readonly property real ringWidth: Theme.dp(3)
    readonly property real haloWidth: Theme.dp(9)

    function replayTracer() {
        tracerSweep.stop();
        tracer.opacity = 0;
        if (active && Theme.ambientMotion)
            tracerSweep.start();
    }

    onActiveChanged: {
        if (active)
            replayTracer();
        else {
            tracerSweep.stop();
            tracer.opacity = 0;
            pulse = 0;
        }
    }

    Component.onCompleted: if (active) replayTracer()

    Connections {
        target: Theme
        function onAmbientMotionChanged() {
            if (!Theme.ambientMotion) {
                tracerSweep.stop();
                tracer.opacity = 0;
                root.pulse = 0;
            }
        }
    }

    SequentialAnimation {
        running: root.active && Theme.ambientMotion
        loops: Animation.Infinite
        NumberAnimation { target: root; property: "pulse"; from: 0; to: 1; duration: Theme.durPulse; easing.type: Theme.easeAmbient }
        NumberAnimation { target: root; property: "pulse"; from: 1; to: 0; duration: Theme.durPulse; easing.type: Theme.easeAmbient }
    }

    SequentialAnimation {
        id: tracerSweep
        running: false
        ParallelAnimation {
            NumberAnimation {
                target: tracer; property: "x"
                from: -tracer.width; to: root.width
                duration: Theme.durSweep
                easing.type: Theme.easeFocus
            }
            SequentialAnimation {
                NumberAnimation { target: tracer; property: "opacity"; from: 0; to: 0.82; duration: Theme.durTracerIn; easing.type: Theme.easeSoft }
                PauseAnimation { duration: Math.max(0, Theme.durSweep - 360) }
                NumberAnimation { target: tracer; property: "opacity"; to: 0; duration: Theme.durTracerOut; easing.type: Theme.easeSoft }
            }
        }
    }

    // Broad, low-alpha accent halo. It only breathes on the actively focused
    // element, never on every card in a scrolling collection.
    Rectangle {
        anchors.fill: parent
        anchors.margins: -(root.gapWidth + root.ringWidth + root.haloWidth)
        radius: root.cornerRadius + root.gapWidth + root.ringWidth + root.haloWidth
        color: "transparent"
        border.width: root.haloWidth
        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b,
                               0.10 + (root.active && Theme.ambientMotion ? root.pulse * 0.12 : 0.03))
        antialiasing: true
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: -(root.gapWidth + root.ringWidth)
        radius: root.cornerRadius + root.gapWidth + root.ringWidth
        color: "transparent"
        border.width: root.ringWidth
        border.color: Theme.accent
        antialiasing: true
    }

    // A single light pass gives the focus frame a premium, glass-like glint.
    Rectangle {
        id: tracer
        y: -(root.gapWidth + root.ringWidth + root.haloWidth / 2)
        width: Theme.dp(48)
        height: Theme.dp(3)
        radius: height / 2
        opacity: 0
        visible: opacity > 0.01
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "#00ffffff" }
            GradientStop { position: 0.5; color: "#eaffffff" }
            GradientStop { position: 1.0; color: "#00ffffff" }
        }
    }
}
