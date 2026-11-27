import QtQuick 2.15
import QtGraphicalEffects 1.15
import "../core"

// Xbox-style Home tile: wide media first, with the game identity layered on top.
// This component is intentionally Home-only; library/favourites cover art is
// rendered by CoverCard and is not affected by this layout.
Item {
    id: root

    property var game: null
    property url artSource: ""
    property bool selected: false
    property real idleScale: 0.85
    property real ringOpacity: 1.0
    property real cornerRadius: Theme.dp(Theme.radiusTile)

    readonly property string logoSource: game && game.assets && game.assets.logo
                                        ? String(game.assets.logo) : ""
    readonly property bool hasLogo: logo.status === Image.Ready

    onSelectedChanged: {
        if (selected && Theme.ambientMotion)
            sheenSweep.restart();
    }

    Connections {
        target: Theme
        function onAmbientMotionChanged() {
            if (!Theme.ambientMotion) {
                sheenSweep.stop();
                sheen.opacity = 0;
            }
        }
    }

    Item {
        id: body
        anchors.fill: parent
        transformOrigin: Item.Bottom
        scale: root.selected ? 1.0 : root.idleScale
        y: root.selected ? -Theme.focusLift : 0
        opacity: root.selected ? 1.0 : Theme.idleOpacity

        Behavior on scale { SpringBehavior { } }
        Behavior on y { SpringBehavior { quick: true } }
        Behavior on opacity {
            NumberAnimation { duration: Theme.durBase; easing.type: Theme.easeSoft }
        }

        // A quiet shadow anchors every tile; the active tile gets a separate
        // accent aura from FocusRing, avoiding expensive glow effects per card.
        RectangularGlow {
            anchors.fill: frame
            glowRadius: Theme.dp(8)
            spread: 0.02
            color: Qt.rgba(0, 0, 0, 0.32)
            cornerRadius: root.cornerRadius + glowRadius
        }

        Item {
            id: frame
            anchors.fill: parent
            layer.enabled: true
            layer.smooth: true
            layer.effect: OpacityMask { maskSource: roundedMask }

            Rectangle {
                anchors.fill: parent
                color: "#20242b"
            }

            // Keep the complete screenshot/banner visible. The 16:9 frame matches
            // standard screenshot and banner assets, so normal artwork fills it.
            Image {
                id: artwork
                anchors.fill: parent
                source: root.artSource
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                mipmap: true
                smooth: true
                sourceSize.width: Math.max(1, Math.round(width * 1.6))
                sourceSize.height: Math.max(1, Math.round(height * 1.6))
            }

            // A diagonal glass glint runs once when focus arrives. It is clipped
            // with the media frame and disabled entirely outside Full motion mode.
            Rectangle {
                id: sheen
                width: parent.width * 0.30
                height: parent.height * 1.65
                y: -parent.height * 0.30
                x: -width
                rotation: 18
                opacity: 0
                visible: opacity > 0.01
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#00ffffff" }
                    GradientStop { position: 0.5; color: "#28ffffff" }
                    GradientStop { position: 1.0; color: "#00ffffff" }
                }
            }

            // Bottom contrast ramp keeps the overlaid logo/title readable without
            // changing the page background or obscuring the actual screenshot.
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: parent.height * 0.58
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#00000000" }
                    GradientStop { position: 0.42; color: "#64000000" }
                    GradientStop { position: 1.0; color: "#dc000000" }
                }
            }

            Image {
                id: logo
                anchors.left: parent.left
                anchors.leftMargin: Theme.dp(22)
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.dp(17)
                width: parent.width * 0.56
                height: parent.height * 0.38
                source: root.logoSource
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                verticalAlignment: Image.AlignBottom
                asynchronous: true
                smooth: true
                sourceSize.width: Math.max(1, Math.round(width * 2))
                sourceSize.height: Math.max(1, Math.round(height * 2))
            }

            Text {
                anchors.left: parent.left
                anchors.leftMargin: Theme.dp(22)
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(58)
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.dp(19)
                visible: !root.hasLogo
                text: root.game ? root.game.title : ""
                color: "white"
                font.family: Theme.sans
                font.weight: Font.Bold
                font.pixelSize: Math.max(Theme.dp(18), parent.height * 0.115)
                maximumLineCount: 2
                wrapMode: Text.WordWrap
                elide: Text.ElideRight
                style: Text.Outline
                styleColor: "#a8000000"
            }

            Text {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.dp(16)
                visible: root.game && root.game.favorite
                text: "♥"
                color: "white"
                font.pixelSize: Theme.dp(21)
                style: Text.Outline
                styleColor: "#85000000"
            }

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: Theme.dp(14)
                width: newLabel.implicitWidth + Theme.dp(18)
                height: Theme.dp(25)
                radius: height / 2
                color: Qt.rgba(0.025, 0.035, 0.045, 0.66)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.18)
                visible: root.game && Number(root.game.playCount) === 0

                Text {
                    id: newLabel
                    anchors.centerIn: parent
                    text: "NOT PLAYED"
                    color: "white"
                    font.family: Theme.sans
                    font.weight: Font.DemiBold
                    font.pixelSize: Theme.dp(10)
                    font.letterSpacing: 0.7
                }
            }
        }

        Rectangle {
            id: roundedMask
            anchors.fill: frame
            radius: root.cornerRadius
            color: "white"
            antialiasing: true
            visible: false
        }

        Rectangle {
            anchors.fill: frame
            radius: root.cornerRadius
            color: "transparent"
            border.width: root.selected ? Theme.dp(2) : 1
            border.color: root.selected ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.9)
                                        : Qt.rgba(1, 1, 1, 0.12)
            antialiasing: true
        }

        // Selected accent underline, matching the library cover card: a thin
        // accent base that wipes in from the tile's own centre line.
        Rectangle {
            anchors.left: frame.left
            anchors.right: frame.right
            anchors.bottom: frame.bottom
            height: Theme.dp(3)
            radius: height / 2
            color: Theme.accent
            opacity: root.selected ? 0.9 : 0.0
            scale: root.selected ? 1.0 : 0.6
            Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Theme.easeSoft } }
            Behavior on scale { SpringBehavior { quick: true } }
        }
    }

    SequentialAnimation {
        id: sheenSweep
        running: false
        ParallelAnimation {
            NumberAnimation {
                target: sheen; property: "x"
                from: -sheen.width; to: frame.width
                duration: Theme.durSweep
                easing.type: Theme.easeFocus
            }
            SequentialAnimation {
                NumberAnimation { target: sheen; property: "opacity"; from: 0; to: 0.9; duration: Theme.durTracerIn; easing.type: Theme.easeSoft }
                PauseAnimation { duration: Math.max(0, Theme.durSweep - 420) }
                NumberAnimation { target: sheen; property: "opacity"; to: 0; duration: Theme.durTracerOut; easing.type: Theme.easeSoft }
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: root.selected
        opacity: root.ringOpacity
        sourceComponent: FocusRing { cornerRadius: root.cornerRadius; active: root.selected }
    }
}
