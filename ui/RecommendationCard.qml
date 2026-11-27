import QtQuick 2.15
import "../core"

Item {
    id: root
    property var recommendation: null
    property bool selected: false
    property real cornerRadius: Theme.dp(Theme.radiusCover)
    property int portraitCandidateIndex: 0
    signal activated()

    readonly property var portraitSources: {
        var out = [];
        var seen = {};
        function add(value, isPortrait) {
            var url = value === undefined || value === null ? "" : String(value).trim();
            if (url !== "" && !seen[url]) {
                seen[url] = true;
                out.push({ url: url, portrait: isPortrait === true });
            }
        }
        var rec = root.recommendation || {};
        var candidates = Array.isArray(rec.portraitCandidates) ? rec.portraitCandidates : [];
        for (var i = 0; i < candidates.length; i++) add(candidates[i], true);
        add(rec.portraitImage, true);
        add(rec.libraryCapsule, true);
        add(rec.libraryCapsule2x, true);
        // If Steam has no library capsule, use genuine in-game media rather
        // than immediately stretching a store header or blurred background.
        var shots = Array.isArray(rec.screenshots) ? rec.screenshots : [];
        for (var s = 0; s < Math.min(4, shots.length); s++)
            add(shots[s] && (shots[s].path_thumbnail || shots[s].path_full), false);
        var movies = Array.isArray(rec.movies) ? rec.movies : [];
        for (var m = 0; m < Math.min(3, movies.length); m++) add(movies[m] && movies[m].thumbnail, false);
        add(rec.headerImage, false);
        add(rec.background, false);
        return out;
    }
    readonly property var currentPortraitSource: portraitCandidateIndex >= 0 && portraitCandidateIndex < portraitSources.length
        ? portraitSources[portraitCandidateIndex] : null
    readonly property bool hasUsableArt: currentPortraitSource !== null && portraitArt.status === Image.Ready
    readonly property bool showingPlaceholder: currentPortraitSource === null

    function advancePortraitSource() {
        if (portraitCandidateIndex < portraitSources.length)
            portraitCandidateIndex++;
    }

    onRecommendationChanged: portraitCandidateIndex = 0
    onPortraitSourcesChanged: portraitCandidateIndex = 0

    Item {
        id: body
        anchors.fill: parent
        scale: root.selected ? Theme.focusScale : 1.0
        y: root.selected ? -Theme.focusLift : 0
        opacity: root.selected ? 1.0 : Theme.idleOpacity
        Behavior on scale { SpringBehavior { } }
        Behavior on y { SpringBehavior { quick: true } }
        Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Theme.easeSoft } }

        Rectangle {
            anchors.fill: parent
            radius: root.cornerRadius
            color: Theme.cardBase
            border.width: root.selected ? Theme.dp(2) : 1
            border.color: root.selected ? Theme.accentLine : Theme.surfaceBorder
            clip: true

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#122333" }
                    GradientStop { position: 0.56; color: "#0a111c" }
                    GradientStop { position: 1.0; color: "#05080e" }
                }
            }

            Image {
                id: portraitArt
                anchors.fill: parent
                source: root.currentPortraitSource ? root.currentPortraitSource.url : ""
                onStatusChanged: {
                    if (status === Image.Error) root.advancePortraitSource();
                }
                fillMode: root.currentPortraitSource && root.currentPortraitSource.portrait
                    ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                asynchronous: true
                mipmap: true
                cache: true
                smooth: true
                sourceSize.width: root.currentPortraitSource && root.currentPortraitSource.portrait ? 600 : 900
                sourceSize.height: root.currentPortraitSource && root.currentPortraitSource.portrait ? 900 : 540
            }

            Rectangle {
                anchors.fill: parent
                visible: root.showingPlaceholder
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#15243a" }
                    GradientStop { position: 0.58; color: "#0d1625" }
                    GradientStop { position: 1.0; color: "#070b13" }
                }
                Column {
                    anchors.centerIn: parent
                    width: parent.width - Theme.dp(32)
                    spacing: Theme.dp(12)
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.recommendation && root.recommendation.name
                            ? String(root.recommendation.name).charAt(0).toUpperCase() : "?"
                        color: Theme.accent
                        font.family: Theme.sans
                        font.weight: Font.Bold
                        font.pixelSize: Theme.dp(72)
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.recommendation ? String(root.recommendation.name || "Game artwork unavailable") : "Game artwork unavailable"
                        color: Theme.textSecondary
                        font.family: Theme.sans
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.dp(13)
                        wrapMode: Text.WordWrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                }
            }

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(0,0,0,0.02) }
                    GradientStop { position: 0.62; color: Qt.rgba(0,0,0,0.22) }
                    GradientStop { position: 1.0; color: Qt.rgba(0,0,0,0.88) }
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: Theme.dp(10)
                height: Theme.dp(28)
                width: installLabel.implicitWidth + Theme.dp(18)
                radius: height / 2
                color: Qt.rgba(0.03,0.08,0.12,0.88)
                border.width: 1
                border.color: Theme.accentLine
                Text {
                    id: installLabel
                    anchors.centerIn: parent
                    text: "NOT IN ORBIT"
                    color: Theme.accent
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(11)
                    font.weight: Font.Bold
                    font.letterSpacing: Theme.dp(0.7)
                }
            }

            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Theme.dp(14)
                spacing: Theme.dp(5)

                Text {
                    width: parent.width
                    text: root.recommendation
                        ? String(root.recommendation.name || root.recommendation.title || "Untitled recommendation") : ""
                    color: Theme.text
                    font.family: Theme.sans
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(18)
                    maximumLineCount: 2
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    // The strongest library signal this card carries: a real
                    // franchise/studio/genre match from the user's own library.
                    text: root.recommendation && root.recommendation._orbitReasons
                          && root.recommendation._orbitReasons.length > 0
                          ? root.recommendation._orbitReasons[0].toUpperCase() : "RECOMMENDED FOR YOU"
                    color: Theme.textSecondary
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(11)
                    font.weight: Font.DemiBold
                    font.letterSpacing: Theme.dp(0.8)
                    elide: Text.ElideRight
                }
            }
        }

        Loader {
            anchors.fill: parent
            active: root.selected
            sourceComponent: FocusRing { cornerRadius: root.cornerRadius; active: root.selected }
        }
    }
}
