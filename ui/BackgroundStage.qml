import QtQuick 2.15
import QtGraphicalEffects 1.15
import "../core"

Item {
    id: root

    property var game: null
    readonly property var art: {
        if (!game)
            return { source: "", cropped: false };
        // Steam recommendation records and other plain catalog objects have no
        // Pegasus assets tree; keep the last backdrop instead of throwing.
        var assets = game.assets;
        if (!assets) {
            var header = game.headerImage || game.background || "";
            var fallback = String(header) !== ""
                ? header
                : (game.screenshots && game.screenshots.length > 0
                   ? (game.screenshots[0].path_full || game.screenshots[0].path_thumbnail || "") : "");
            return { source: fallback, cropped: false };
        }
        if (String(assets.background) !== "")
            return { source: assets.background, cropped: false };
        var shots = assets.screenshotList;
        if (shots && shots.length > 0)
            return { source: shots[0], cropped: false };
        return { source: assets.boxFront, cropped: true };
    }

    property url source: art.source
    // 0 paints the art directly; anything above routes it through one blur pass.
    property real blurRadius: 18
    // FastBlur caps near 64, short of hiding a cover's lettering; dark finishes it.
    property real darkAmount: art.cropped ? 0.45 : 0.0
    property bool ambientEnabled: true
    property bool zoomEnabled: true
    // How far the art is oversized past the frame, giving the drift room to run.
    property real overscan: 1.2

    readonly property real zoomLow: zoomEnabled ? 1.018 : 1.0
    readonly property real zoomHigh: zoomEnabled ? 1.062 : 1.0

    // At the shallowest zoom the overscan still has to cover the excursion, or
    // the drift walks an edge into frame.
    readonly property real driftRangeX: Math.min(Theme.dp(48), Math.max(0, (overscan * zoomLow - 1) * width / 2))
    readonly property real driftRangeY: zoomEnabled
        ? Math.min(Theme.dp(28), Math.max(0, (overscan * zoomLow - 1) * height / 2))
        : 0

    // Which of the two layers is currently the visible one.
    property bool showA: true
    property url pending

    onSourceChanged: {
        if (source == "") {
            pending = "";
            a.source = "";
            b.source = "";
            return;
        }
        pending = source;
        var incoming = showA ? b : a;
        incoming.source = source;
        // Going back to a game the hidden layer still holds changes nothing,
        // so no statusChanged arrives to commit the crossfade.
        if (incoming.status === Image.Ready)
            _commit(incoming);
    }

    function _commit(layer) {
        if (layer.source != pending || pending == "")
            return;
        // The incoming layer is the hidden one; flip only once it has decoded,
        // so a slow disk never shows a half-painted crossfade.
        if ((showA && layer === b) || (!showA && layer === a))
            showA = !showA;
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.ground
    }

    Item {
        id: motionSource
        anchors.fill: parent

        Item {
            id: motion
            anchors.centerIn: parent
            width: parent.width * root.overscan
            height: parent.height * root.overscan
            scale: root.zoomLow

            transform: Translate {
                id: bgTranslate
                x: -root.driftRangeX
                y: -root.driftRangeY
            }

            Image {
                id: a
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                smooth: true
                mipmap: true
                opacity: root.showA ? 1.0 : 0.0
                onStatusChanged: if (status === Image.Ready) root._commit(a)

                Behavior on opacity {
                    NumberAnimation { duration: Theme.durScene; easing.type: Theme.easeSoft }
                }
            }

            Image {
                id: b
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                smooth: true
                mipmap: true
                opacity: root.showA ? 0.0 : 1.0
                onStatusChanged: if (status === Image.Ready) root._commit(b)

                Behavior on opacity {
                    NumberAnimation { duration: Theme.durScene; easing.type: Theme.easeSoft }
                }
            }

            // Three loops on coprime-ish periods, so the pair never resynchronises
            // into an obvious cycle. The shared InOutCubic curve keeps the
            // drift continuous through each turnaround.
            SequentialAnimation {
                running: root.ambientEnabled && Theme.ambientMotion && root.zoomEnabled
                // Off-screen it stops ticking; paused rather than stopped keeps the phase.
                paused: running && !root.visible
                loops: Animation.Infinite

                NumberAnimation {
                    target: motion; property: "scale"
                    from: root.zoomLow; to: root.zoomHigh
                    duration: Theme.durZoom; easing.type: Theme.easeCinematic
                }
                NumberAnimation {
                    target: motion; property: "scale"
                    from: root.zoomHigh; to: root.zoomLow
                    duration: Theme.durZoom; easing.type: Theme.easeCinematic
                }
            }

            SequentialAnimation {
                running: root.ambientEnabled && Theme.ambientMotion
                paused: running && !root.visible
                loops: Animation.Infinite

                NumberAnimation {
                    target: bgTranslate; property: "x"
                    from: -root.driftRangeX; to: root.driftRangeX
                    duration: Theme.durDriftX; easing.type: Theme.easeCinematic
                }
                NumberAnimation {
                    target: bgTranslate; property: "x"
                    from: root.driftRangeX; to: -root.driftRangeX
                    duration: Theme.durDriftX; easing.type: Theme.easeCinematic
                }
            }

            SequentialAnimation {
                running: root.ambientEnabled && Theme.ambientMotion && root.zoomEnabled
                paused: running && !root.visible
                loops: Animation.Infinite

                NumberAnimation {
                    target: bgTranslate; property: "y"
                    from: -root.driftRangeY; to: root.driftRangeY
                    duration: Theme.durDriftY; easing.type: Theme.easeCinematic
                }
                NumberAnimation {
                    target: bgTranslate; property: "y"
                    from: root.driftRangeY; to: -root.driftRangeY
                    duration: Theme.durDriftY; easing.type: Theme.easeCinematic
                }
            }
        }
    }

    // One texture, one blur, for the whole backdrop — never one per delegate.
    Loader {
        id: blur
        anchors.fill: parent
        active: root.blurRadius > 0

        sourceComponent: Item {
            ShaderEffectSource {
                id: motionTexture
                anchors.fill: parent
                sourceItem: motionSource
                live: true
                hideSource: true
            }

            FastBlur {
                anchors.fill: parent
                source: motionTexture
                radius: Math.min(64, Theme.dp(root.blurRadius))
                transparentBorder: true
            }
        }
    }


    // Orbit's signature: two fine orbital tracks and a small satellite accent.
    // It sits above the one shared blur pass, not on every page delegate.
    Item {
        id: orbitalMotif
        anchors.fill: parent
        opacity: root.ambientEnabled ? 0.30 : 0.0
        visible: opacity > 0.001

        Item {
            id: orbitGroup
            width: Math.min(parent.width * 0.42, parent.height * 0.82)
            height: width
            x: parent.width * 0.66
            y: -height * 0.24
            rotation: -22

            Rectangle {
                anchors.centerIn: parent
                width: parent.width
                height: parent.height * 0.58
                radius: height / 2
                color: "transparent"
                border.width: Theme.dp(1)
                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.26)
            }

            Rectangle {
                anchors.centerIn: parent
                width: parent.width * 0.70
                height: parent.height
                radius: width / 2
                color: "transparent"
                border.width: Theme.dp(1)
                border.color: Qt.rgba(1, 1, 1, 0.095)
            }

            Rectangle {
                anchors.centerIn: parent
                width: parent.width * 0.88
                height: parent.height * 0.31
                radius: height / 2
                color: "transparent"
                border.width: Theme.dp(1)
                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.20)
                rotation: 48
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height * 0.17
                width: Theme.dp(8)
                height: width
                radius: width / 2
                color: Theme.accent
                opacity: 0.8
            }

            Rectangle {
                x: parent.width * 0.18
                y: parent.height * 0.72
                width: Theme.dp(4)
                height: width
                radius: width / 2
                color: Theme.text
                opacity: 0.48
            }

            SequentialAnimation on rotation {
                running: root.visible && root.ambientEnabled && Theme.ambientMotion
                loops: Animation.Infinite
                NumberAnimation { to: -10; duration: Theme.durAmbientSpin; easing.type: Theme.easeAmbient }
                NumberAnimation { to: -22; duration: Theme.durAmbientSpin; easing.type: Theme.easeAmbient }
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: root.darkAmount > 0
        color: Qt.rgba(0.055, 0.059, 0.075, root.darkAmount)
    }
}
