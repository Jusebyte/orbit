import QtQuick 2.15
import QtGraphicalEffects 1.15
import "../core"

Item {
    id: root

    property var game: null
    property bool selected: false
    property url artSource: game ? game.assets.boxFront : ""
    property int imageFillMode: Image.PreserveAspectCrop
    property real cornerRadius: Theme.dp(Theme.radiusCover)
    property real selectedScale: Theme.focusScale
    property real idleScale: 1.0
    property bool showHeart: true
    property int focusOrigin: Item.Center
    property int focusDuration: Theme.durBase
    property real ringOpacity: 1.0

    readonly property bool artMissing: String(artSource) === "" || cover.status === Image.Error

    // Only the selected card paints a ring, so only it needs to animate.
    Behavior on ringOpacity {
        enabled: root.selected
        NumberAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft }
    }

    Item {
        id: body

        anchors.fill: parent
        transformOrigin: root.focusOrigin
        opacity: root.selected ? 1.0 : Theme.idleOpacity
        scale: root.selected ? root.selectedScale : root.idleScale
        y: root.selected ? -Theme.focusLift : 0

        Behavior on opacity {
            NumberAnimation { duration: root.focusDuration; easing.type: Theme.easeSoft }
        }
        // The focus pop is the theme's most repeated move, so it gets the
        // spring: mass on a stiff damped spring settles with a subtle
        // overshoot instead of the flat deceleration of a curve.
        Behavior on scale { SpringBehavior { } }
        Behavior on y { SpringBehavior { quick: true } }

        // Behind the artwork: RectangularGlow paints its whole bounds, not just the halo.
        Loader {
            anchors.fill: parent
            active: root.selected
            opacity: root.ringOpacity
            sourceComponent: RectangularGlow {
                y: Theme.dp(18)
                glowRadius: Theme.dp(22)
                color: Qt.rgba(0, 0, 0, 0.55)
                cornerRadius: root.cornerRadius + glowRadius
            }
        }

        // clip:true would square the corners off — it ignores radius.
        Item {
            id: art

            anchors.fill: parent
            layer.enabled: true
            layer.smooth: true
            layer.effect: OpacityMask { maskSource: artMask }

            Rectangle {
                anchors.fill: parent
                color: Theme.cardBase
            }

            Image {
                id: cover

                anchors.fill: parent
                source: root.artSource
                fillMode: root.imageFillMode
                asynchronous: true
                mipmap: true
            }

            Loader {
                anchors.fill: parent
                active: root.artMissing

                sourceComponent: Rectangle {
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.lighter(Theme.cardBase, 1.5) }
                        GradientStop { position: 1.0; color: Theme.cardBase }
                    }

                    Text {
                        anchors.centerIn: parent
                        width: parent.width - Theme.dp(24) * 2
                        text: root.game ? root.game.title : ""
                        color: Theme.text
                        font.family: Theme.sans
                        font.weight: Font.DemiBold
                        font.pixelSize: Math.max(Theme.dp(13), parent.width * 0.1)
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        maximumLineCount: 5
                        elide: Text.ElideRight
                    }
                }
            }
        }

        Rectangle {
            id: artMask

            anchors.fill: art
            radius: root.cornerRadius
            color: "white"
            antialiasing: true
            visible: false
        }

        Rectangle {
            anchors.left: art.left
            anchors.top: art.top
            anchors.leftMargin: Theme.dp(10)
            anchors.topMargin: Theme.dp(10)
            height: Theme.dp(28)
            width: ratingText.implicitWidth + Theme.dp(18)
            radius: height / 2
            color: Qt.rgba(0.025, 0.055, 0.09, 0.88)
            border.width: 1
            border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.38)
            visible: Theme.showRatings && root.game !== null && Number(root.game.rating) > 0

            Text {
                id: ratingText
                anchors.centerIn: parent
                text: "★ " + (Number(root.game && root.game.rating) * 10).toFixed(1)
                color: Theme.text
                font.family: Theme.sans
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(13)
            }
        }

        Rectangle {
            anchors.left: art.left
            anchors.right: art.right
            anchors.bottom: art.bottom
            height: Theme.dp(3)
            radius: height / 2
            color: Theme.accent
            opacity: root.selected ? 0.95 : 0.0
            scale: root.selected ? 1.0 : 0.6
            Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Theme.easeSoft } }
            Behavior on scale { NumberAnimation { duration: Theme.durBase; easing.type: Theme.easeFocus } }
        }

        Loader {
            active: root.showHeart && root.game !== null && root.game.favorite
            width: Theme.dp(24)
            height: Theme.dp(24)
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Theme.dp(12)

            sourceComponent: Canvas {
                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    var s = width / 24;
                    ctx.fillStyle = "#ffffff";
                    ctx.strokeStyle = Qt.rgba(0, 0, 0, 0.45);
                    ctx.lineWidth = 1.6 * s;
                    ctx.beginPath();
                    ctx.moveTo(12 * s, 21 * s);
                    ctx.bezierCurveTo(12 * s, 21 * s, 4 * s, 16 * s, 4 * s, 10.8 * s);
                    ctx.bezierCurveTo(4 * s, 7.4 * s, 9 * s, 5.6 * s, 12 * s, 8 * s);
                    ctx.bezierCurveTo(15 * s, 5.6 * s, 20 * s, 7.4 * s, 20 * s, 10.8 * s);
                    ctx.bezierCurveTo(20 * s, 16 * s, 12 * s, 21 * s, 12 * s, 21 * s);
                    ctx.closePath();
                    ctx.fill();
                    ctx.stroke();
                }
            }
        }

        // Outside the masked item, so the halo is not cut off.
        Loader {
            anchors.fill: parent
            active: root.selected
            opacity: root.ringOpacity
            sourceComponent: FocusRing { cornerRadius: root.cornerRadius; active: root.selected }
        }
    }
}
