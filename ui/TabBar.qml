import QtQuick 2.15
import "../core"
import "../sound"

FocusScope {
    id: root

    property var tabs: []
    property int currentIndex: 0
    // Runs one past the tabs: the last slot is the search glass.
    property int index: 0

    readonly property int searchIndex: tabs.length
    readonly property bool onSearch: index === searchIndex

    signal tabRequested(int index)
    signal searchRequested()
    signal entered()
    signal dismissed()

    readonly property var hints: [
        { glyph: "A", label: onSearch ? "Search" : "Open" },
        { glyph: "B", label: "Back" },
        { glyph: "dpad", label: "Navigate" }
    ]

    implicitHeight: Theme.dp(Theme.tabBarHeight)

    function enter() {
        index = Math.max(0, Math.min(searchIndex, currentIndex));
        forceActiveFocus();
    }

    function step(d) {
        var next = Math.max(0, Math.min(searchIndex, index + d));
        if (next === index) {
            Sound.edge();
            return;
        }
        index = next;
        if (next < searchIndex && next !== currentIndex) {
            Sound.space();
            tabRequested(next);
            return;
        }
        Sound.tick();
    }

    onIndexChanged: frame.retarget()
    onWidthChanged: frame.retarget()
    onCurrentIndexChanged: {
        underline.retarget();
        if (activeFocus && index < searchIndex)
            index = currentIndex;
    }

    Keys.onLeftPressed: root.step(-1)
    Keys.onRightPressed: root.step(1)
    Keys.onUpPressed: Sound.edge()
    Keys.onDownPressed: {
        Sound.panel();
        root.entered();
    }

    Keys.onPressed: {
        if (event.isAutoRepeat)
            return;
        if (api.keys.isAccept(event)) {
            event.accepted = true;
            if (root.onSearch)
                root.searchRequested();
            else {
                Sound.panel();
                root.entered();
            }
            return;
        }
        if (api.keys.isCancel(event)) {
            event.accepted = true;
            Sound.cancel();
            root.dismissed();
            return;
        }
        // Nothing up here owns a game, so the shell must not act on one.
        if (api.keys.isDetails(event) || api.keys.isFilters(event)) {
            event.accepted = true;
            Sound.edge();
            return;
        }
    }

    Item {
        id: frame

        // itemAt() is not a binding source, so the slot is picked by hand — but its
        // geometry stays bound, or the frame keeps whatever the first layout gave it.
        property Item target: null
        readonly property Item pane: root.index < root.searchIndex ? labels : rightSide
        // A circle on the glass, a pill on a label.
        readonly property real padX: root.onSearch ? padY : Theme.dp(20)
        readonly property real padY: Theme.dp(10)

        function retarget() {
            target = root.index < root.searchIndex ? tabRepeater.itemAt(root.index) : glass;
        }

        x: target ? pane.x + target.x - padX : 0
        y: target ? pane.y + target.y - padY : 0
        width: target ? target.width + padX * 2 : 0
        height: target ? target.height + padY * 2 : 0

        opacity: root.activeFocus ? 1.0 : 0.0
        visible: opacity > 0.01

        // The focus capsule springs between tabs; width/height grow with it so
        // a long label does not arrive before its pill does.
        Behavior on x { SpringBehavior { } }
        Behavior on y { SpringBehavior { quick: true } }
        Behavior on width { SpringBehavior { } }
        Behavior on height { SpringBehavior { quick: true } }
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft } }

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.14) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.045) }
            }
            border.width: 1
            border.color: Theme.accentLine

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.dp(2)
                height: 1
                radius: 1
                color: Theme.glassHighlight
            }
        }

        FocusRing {
            anchors.fill: parent
            cornerRadius: frame.height / 2
            active: root.activeFocus
        }
    }

    Item {
        id: orbitBrand
        anchors.left: parent.left
        anchors.leftMargin: Theme.dp(Theme.edgeMargin)
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.dp(122)
        height: Theme.dp(42)

        Item {
            id: brandMark
            width: Theme.dp(38)
            height: Theme.dp(38)
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                anchors.centerIn: parent
                width: parent.width * 0.94
                height: parent.height * 0.42
                radius: height / 2
                color: "transparent"
                border.width: Math.max(1, Theme.dp(1.2))
                border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.82)
                rotation: -28
            }
            Rectangle {
                anchors.centerIn: parent
                width: parent.width * 0.50
                height: parent.height * 0.92
                radius: width / 2
                color: "transparent"
                border.width: Math.max(1, Theme.dp(1.1))
                border.color: Qt.rgba(1, 1, 1, 0.38)
                rotation: 32
            }
            Rectangle {
                anchors.centerIn: parent
                width: Theme.dp(7)
                height: width
                radius: width / 2
                color: Theme.accent
            }
            Rectangle {
                x: parent.width * 0.80
                y: parent.height * 0.18
                width: Theme.dp(4)
                height: width
                radius: width / 2
                color: Theme.accent
            }
        }

        Text {
            anchors.left: brandMark.right
            anchors.leftMargin: Theme.dp(8)
            anchors.verticalCenter: parent.verticalCenter
            text: "ORBIT"
            color: Theme.text
            font.family: Theme.sans
            font.weight: Font.Bold
            font.letterSpacing: Theme.dp(2.2)
            font.pixelSize: Theme.dp(20)
        }
    }

    Row {
        id: labels
        anchors.left: parent.left
        anchors.leftMargin: Theme.dp(Theme.edgeMargin + 142)
        anchors.verticalCenter: parent.verticalCenter
        // The canvas centres the whole tab item — label, 8px gap and 3px bar.
        anchors.verticalCenterOffset: -Math.round(Theme.dp(11) / 2)
        spacing: Math.min(Theme.dp(44), Math.max(Theme.dp(14), (root.width - Theme.dp(680)) / Math.max(1, root.tabs.length - 1)))

        Repeater {
            id: tabRepeater
            model: root.tabs
            onCountChanged: { underline.retarget(); frame.retarget(); }
            onItemAdded: { underline.retarget(); frame.retarget(); }

            Text {
                readonly property bool active: index === root.currentIndex

                text: modelData
                color: active ? Theme.text : Theme.textTab
                font.family: Theme.sans
                font.weight: active ? Font.DemiBold : Font.Medium
                font.pixelSize: Theme.dp(25)

                Behavior on color {
                    ColorAnimation { duration: Theme.durBase; easing.type: Theme.easeSoft }
                }
            }
        }
    }

    Rectangle {
        id: underline

        // itemAt() is not a binding source, so this is retargeted by hand.
        property Item target: null
        readonly property real baseWidth: Theme.dp(100)

        function retarget() {
            target = (root.currentIndex >= 0 && root.currentIndex < tabRepeater.count)
                     ? tabRepeater.itemAt(root.currentIndex) : null;
        }

        Component.onCompleted: retarget()

        width: baseWidth
        height: Math.max(2, Theme.dp(3))
        color: Theme.accent
        antialiasing: true
        // The focus pill stands in for it while it sits on the same tab.
        opacity: root.activeFocus && root.index === root.currentIndex ? 0.0 : 1.0

        Behavior on opacity {
            NumberAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft }
        }

        anchors.top: labels.bottom
        anchors.topMargin: Theme.dp(8)

        x: target ? labels.x + target.x : labels.x
        transform: Scale {
            origin.x: 0
            xScale: underline.target ? underline.target.width / underline.baseWidth : 1

            Behavior on xScale { SpringBehavior { } }
        }

        Behavior on x { SpringBehavior { } }
    }

    Row {
        id: rightSide
        anchors.right: parent.right
        anchors.rightMargin: Theme.dp(Theme.edgeMargin)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.dp(34)

        Canvas {
            id: glass

            readonly property color stroke: root.activeFocus && root.onSearch ? Theme.text : Theme.textTab
            onStrokeChanged: requestPaint()
            onWidthChanged: frame.retarget()

            anchors.verticalCenter: parent.verticalCenter
            width: Theme.dp(26)
            height: Theme.dp(26)

            onPaint: {
                var ctx = getContext("2d");
                ctx.reset();
                var s = width / 24;
                ctx.strokeStyle = stroke;
                ctx.lineWidth = 2 * s;
                ctx.lineCap = "round";
                ctx.beginPath();
                ctx.arc(11 * s, 11 * s, 7 * s, 0, Math.PI * 2);
                ctx.stroke();
                ctx.beginPath();
                ctx.moveTo(16.5 * s, 16.5 * s);
                ctx.lineTo(21 * s, 21 * s);
                ctx.stroke();
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: Theme.clock
            color: Theme.textSecondary
            font.family: Theme.sans
            font.weight: Font.Medium
            font.pixelSize: Theme.dp(22)
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: !isNaN(api.device.batteryPercent)
            text: (api.device.batteryCharging ? "⚡ " : "") + Math.round(api.device.batteryPercent * 100) + "%"
            color: Theme.textSecondary
            font.family: Theme.sans
            font.weight: Font.Medium
            font.pixelSize: Theme.dp(17)
        }
    }

    Component.onCompleted: frame.retarget()
}
