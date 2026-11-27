import QtQuick 2.15
import "../core"

// Keys only: the sheet around it owns the panel, the field and the padding.
Item {
    id: keyboard

    signal charEntered(string value)
    signal backspaced()
    signal cleared()
    signal pasted(string value)
    signal pasteUnavailable()

    property real keyHeight: Theme.dp(58)
    property real keyGap: Theme.dp(10)

    readonly property real keyUnit: (width - keyGap * 9) / 10
    readonly property real indent: (keyUnit + keyGap) / 2

    property int rowIndex: 1
    property int colIndex: 0

    implicitHeight: keyHeight * 5 + keyGap * 4

    function chars(s) {
        return s.split("").map(function(c) { return { label: c, value: c }; });
    }

    readonly property var rows: [
        { indent: 0, keys: chars("1234567890") },
        { indent: 0, keys: chars("qwertyuiop") },
        { indent: 1, keys: chars("asdfghjkl") },
        { indent: 1, keys: chars("zxcvbnm").concat([{ label: "⌫", value: "", action: "backspace" }]) },
        { indent: 0, keys: [
            { label: "space", value: " ", action: "space" },
            { label: "paste", value: "", action: "paste" },
            { label: "clear", value: "", action: "clear" } ] }
    ]

    readonly property real actionWidth: keyUnit * 2 + keyGap

    function keyWidth(key) {
        if (key.action === "backspace")
            return width - indent - keyUnit * 7 - keyGap * 7;
        if (key.action === "clear" || key.action === "paste")
            return actionWidth;
        if (key.action === "space")
            return width - actionWidth * 2 - keyGap * 2;
        return keyUnit;
    }

    function press() {
        var key = rows[rowIndex].keys[colIndex];
        if (!key)
            return;
        if (key.action === "backspace")
            backspaced();
        else if (key.action === "clear")
            cleared();
        else if (key.action === "paste")
            pasteClipboard();
        else
            charEntered(key.value);
    }

    // TextInput.paste() reads the system clipboard through Qt. Keeping this
    // buffer hidden avoids requiring a platform-specific clipboard plugin.
    function pasteClipboard() {
        clipboardBuffer.clear();
        clipboardBuffer.cursorPosition = 0;
        if (!clipboardBuffer.canPaste) {
            pasteUnavailable();
            return;
        }
        clipboardBuffer.paste();
        var value = clipboardBuffer.text;
        clipboardBuffer.clear();
        if (value.length > 0)
            pasted(value);
        else
            pasteUnavailable();
    }

    function move(dRow, dCol) {
        if (dRow !== 0) {
            var nextRow = rowIndex + dRow;
            if (nextRow < 0 || nextRow >= rows.length)
                return false;
            var ratio = colIndex / Math.max(1, rows[rowIndex].keys.length - 1);
            rowIndex = nextRow;
            colIndex = Math.round(ratio * (rows[nextRow].keys.length - 1));
            return true;
        }
        var nextCol = Math.max(0, Math.min(rows[rowIndex].keys.length - 1, colIndex + dCol));
        if (nextCol === colIndex)
            return false;
        colIndex = nextCol;
        return true;
    }

    Column {
        anchors.fill: parent
        spacing: keyboard.keyGap

        Repeater {
            model: keyboard.rows

            Row {
                readonly property int rowNo: index

                x: modelData.indent * keyboard.indent
                spacing: keyboard.keyGap

                Repeater {
                    model: modelData.keys

                    Rectangle {
                        id: key

                        readonly property bool selected: rowNo === keyboard.rowIndex
                                                         && index === keyboard.colIndex

                        width: keyboard.keyWidth(modelData)
                        height: keyboard.keyHeight
                        radius: Theme.dp(12)
                        color: selected ? Theme.text : Theme.surface
                        // A soft pop when the cursor lands on a key; the ring
                        // below scales with it so the two never separate.
                        scale: selected ? 1.06 : 1.0

                        Behavior on scale { SpringBehavior { quick: true } }
                        Behavior on color {
                            ColorAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft }
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -Theme.dp(4)
                            radius: parent.radius + Theme.dp(4)
                            visible: key.selected
                            color: "transparent"
                            border.width: Theme.dp(4)
                            border.color: "#ffffff"
                            antialiasing: true
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: modelData.action !== "backspace"
                            text: modelData.label.length === 1 ? modelData.label.toUpperCase() : modelData.label
                            color: key.selected ? Theme.onLight : Theme.text
                            font.family: Theme.sans
                            font.weight: key.selected ? Font.DemiBold : Font.Medium
                            font.pixelSize: modelData.label.length > 3 ? Theme.dp(15) : (modelData.label.length > 1 ? Theme.dp(20) : Theme.dp(27))
                        }

                        Loader {
                            anchors.centerIn: parent
                            active: modelData.action === "backspace"
                            width: Theme.dp(30)
                            height: Theme.dp(24)

                            sourceComponent: Canvas {
                                readonly property color stroke: key.selected ? Theme.onLight : Theme.text
                                onStrokeChanged: requestPaint()

                                onPaint: {
                                    var ctx = getContext("2d");
                                    ctx.reset();
                                    var s = width / 30;
                                    ctx.strokeStyle = stroke;
                                    ctx.lineWidth = 2 * s;
                                    ctx.lineJoin = "round";
                                    ctx.lineCap = "round";
                                    ctx.beginPath();
                                    ctx.moveTo(10 * s, 3 * s);
                                    ctx.lineTo(27 * s, 3 * s);
                                    ctx.lineTo(27 * s, 21 * s);
                                    ctx.lineTo(10 * s, 21 * s);
                                    ctx.lineTo(2 * s, 12 * s);
                                    ctx.closePath();
                                    ctx.stroke();
                                    ctx.beginPath();
                                    ctx.moveTo(15 * s, 9 * s);
                                    ctx.lineTo(22 * s, 15 * s);
                                    ctx.moveTo(22 * s, 9 * s);
                                    ctx.lineTo(15 * s, 15 * s);
                                    ctx.stroke();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    TextInput {
        id: clipboardBuffer
        visible: false
        width: 1
        height: 1
        text: ""
        selectByMouse: false
    }

}
