import QtQuick 2.15
import QtMultimedia 5.15
import "../core"
import "../sound"
import "."

// Steam's external-game Details page follows the same hierarchy as Pegasus
// Details: cinematic hero, compact facts, About, then a horizontal media strip.
// It deliberately has no preview-fullscreen action; fullscreen belongs only to
// the Discovery deck, never to this Details overlay.
FocusScope {
    id: root

    property var recommendation: null
    property string trailerSource: ""
    property string statusText: ""
    property bool loading: false
    property bool trailerLoading: false
    property bool videoFailed: false
    property int screenshotIndex: 0
    property int section: 0 // 0 hero, 1 about/facts, 2 screenshots
    property bool screenshotLightbox: false
    property bool aboutExpanded: false

    signal closeRequested()
    signal storeRequested()

    readonly property var screenshots: recommendation && Array.isArray(recommendation.screenshots)
        ? recommendation.screenshots : []
    readonly property string titleText: recommendation
        ? String(recommendation.name || recommendation.title || "Steam recommendation") : "Steam recommendation"
    readonly property string descriptionText: recommendation
        ? String(recommendation.description || recommendation.detailedDescription || recommendation.shortDescription || "") : ""
    readonly property var matchReasons: {
        var out = [];
        var rec = recommendation || {};
        if (Array.isArray(rec._orbitReasons))
            out = rec._orbitReasons.slice(0, 3);
        return out;
    }
    readonly property var statItems: {
        var out = [];
        var rec = recommendation || {};
        var release = rec.releaseDate && rec.releaseDate.date ? String(rec.releaseDate.date) : "";
        var price = rec.price && rec.price.final_formatted ? String(rec.price.final_formatted) : (rec.isFree ? "Free to Play" : "");
        var meta = rec.metacritic && Number(rec.metacritic.score) > 0 ? String(rec.metacritic.score) + " / 100" : "";
        var reviews = rec.recommendations && Number(rec.recommendations.total) > 0
            ? Number(rec.recommendations.total).toLocaleString() : "";
        if (release) out.push({ label: "RELEASE", value: release });
        if (price) out.push({ label: "PRICE", value: price });
        if (meta) out.push({ label: "METACRITIC", value: meta });
        if (reviews) out.push({ label: "STEAM RECOMMENDATIONS", value: reviews });
        return out;
    }
    readonly property var infoItems: {
        var out = [];
        var rec = recommendation || {};
        var dev = Array.isArray(rec.developers) ? rec.developers.join(", ") : "";
        var pub = Array.isArray(rec.publishers) ? rec.publishers.join(", ") : "";
        var genres = Array.isArray(rec.genres) ? rec.genres.map(function(g) { return g && g.description ? g.description : ""; }).filter(function(v) { return v !== ""; }).join("  ·  ") : "";
        var categories = Array.isArray(rec.categories) ? rec.categories.map(function(c) { return c && c.description ? c.description : ""; }).filter(function(v) { return v !== ""; }).join("  ·  ") : "";
        var platforms = [];
        if (rec.platforms) {
            if (rec.platforms.windows) platforms.push("Windows");
            if (rec.platforms.mac) platforms.push("macOS");
            if (rec.platforms.linux) platforms.push("Linux");
        }
        if (dev) out.push({ label: "DEVELOPER", value: dev });
        if (pub) out.push({ label: "PUBLISHER", value: pub });
        if (genres) out.push({ label: "GENRES", value: genres });
        if (categories) out.push({ label: "CATEGORIES", value: categories });
        if (platforms.length) out.push({ label: "PLATFORMS", value: platforms.join("  ·  ") });
        return out;
    }
    readonly property string heroImage: recommendation
        ? String(recommendation.background || recommendation.headerImage || recommendation.portraitImage
                 || (screenshots.length ? (screenshots[0].path_full || screenshots[0].path_thumbnail || "") : ""))
        : ""

    function scrollToSection(which) {
        var next = Math.max(0, Math.min(2, which));
        if (next === 2 && screenshots.length === 0) next = 1;
        section = next;
        var target = 0;
        if (section === 1) target = aboutSection.y - Theme.dp(56);
        else if (section === 2) target = screenshotSection.y - Theme.dp(72);
        content.contentY = Math.max(0, Math.min(content.contentHeight - content.height, target));
        Sound.panel();
    }

    function scrollBy(delta) {
        var maxY = Math.max(0, content.contentHeight - content.height);
        content.contentY = Math.max(0, Math.min(maxY, content.contentY + delta));
        Sound.tick();
    }

    function stepScreenshot(delta) {
        if (!screenshots.length) { Sound.edge(); return; }
        var next = Math.max(0, Math.min(screenshots.length - 1, screenshotIndex + delta));
        if (next === screenshotIndex) { Sound.edge(); return; }
        screenshotIndex = next;
        shots.positionViewAtIndex(next, ListView.Contain);
        Sound.tick();
    }

    onRecommendationChanged: {
        screenshotIndex = 0;
        section = 0;
        screenshotLightbox = false;
        aboutExpanded = false;
        content.contentY = 0;
        videoFailed = false;
    }
    onTrailerSourceChanged: {
        videoFailed = false;
        trailer.stop();
        if (root.visible && trailerSource !== "")
            Qt.callLater(function() { if (root.visible && trailerSource !== "") trailer.play(); });
    }
    onVisibleChanged: {
        if (!visible) {
            screenshotLightbox = false;
            trailer.stop();
        } else if (trailerSource !== "" && !videoFailed) {
            Qt.callLater(function() { if (root.visible && trailerSource !== "" && !videoFailed) trailer.play(); });
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.ground
    }

    Flickable {
        id: content
        anchors.fill: parent
        clip: true
        interactive: false
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: contentColumn.implicitHeight + Theme.dp(72)

        Column {
            id: contentColumn
            width: content.width
            spacing: Theme.dp(28)

            Item {
                id: hero
                width: parent.width
                height: Math.min(Theme.dp(500), Math.max(Theme.dp(400), root.height * 0.47))

                Image {
                    anchors.fill: parent
                    source: root.heroImage
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    mipmap: true
                    smooth: true
                }
                Video {
                    id: trailer
                    anchors.fill: parent
                    source: root.trailerSource
                    visible: root.trailerSource !== "" && !root.videoFailed && error === MediaPlayer.NoError
                    fillMode: VideoOutput.PreserveAspectCrop
                    audioRole: MediaPlayer.VideoRole
                    muted: true
                    volume: 0
                    autoPlay: false
                    loops: MediaPlayer.Infinite
                    onSourceChanged: {
                        stop();
                        root.videoFailed = false;
                        if (root.visible && source !== "") play();
                    }
                    onStatusChanged: {
                        if (root.visible && (status === MediaPlayer.Loaded || status === MediaPlayer.Buffered)
                                && playbackState !== MediaPlayer.PlayingState)
                            play();
                    }
                    onErrorChanged: {
                        if (error !== MediaPlayer.NoError) root.videoFailed = true;
                    }
                    Component.onDestruction: stop()
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(0.015, 0.025, 0.04, 0.32) }
                        GradientStop { position: 0.42; color: Qt.rgba(0.015, 0.025, 0.04, 0.34) }
                        GradientStop { position: 1.0; color: Qt.rgba(0.015, 0.025, 0.04, 0.98) }
                    }
                }
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: Theme.dp(1)
                    color: Qt.rgba(1, 1, 1, 0.08)
                }

                Row {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(52)
                    spacing: Theme.dp(16)
                    CapsLabel { text: "STEAM STORE"; color: Theme.accent; tracking: 0.16; size: Theme.dp(13) }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.trailerLoading ? "TRAILER LOADING" : (trailer.visible ? "TRAILER PREVIEW" : "GAME DETAILS")
                        color: Theme.textSecondary
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(11)
                        font.weight: Font.DemiBold
                        font.letterSpacing: Theme.dp(1.0)
                    }
                    Item { width: Math.max(0, parent.width - Theme.dp(300)); height: 1 }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "B  BACK"
                        color: Theme.text
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.DemiBold
                    }
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: Theme.dp(72)
                    anchors.rightMargin: Theme.dp(72)
                    anchors.bottomMargin: Theme.dp(42)
                    spacing: Theme.dp(14)

                    Row {
                        width: parent.width
                        spacing: Theme.dp(10)
                        Repeater {
                            model: root.recommendation && Array.isArray(root.recommendation.genres)
                                ? root.recommendation.genres.slice(0, 4) : []
                            Rectangle {
                                width: genreLabel.implicitWidth + Theme.dp(24)
                                height: Theme.dp(34)
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, 0.12)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.18)
                                Text {
                                    id: genreLabel
                                    anchors.centerIn: parent
                                    text: modelData && modelData.description ? modelData.description : ""
                                    color: Theme.text
                                    font.family: Theme.sans
                                    font.pixelSize: Theme.dp(13)
                                    font.weight: Font.Medium
                                }
                            }
                        }
                    }
                    Text {
                        width: parent.width
                        text: root.titleText
                        color: Theme.text
                        font.family: Theme.sans
                        font.weight: Font.Bold
                        font.pixelSize: Math.max(Theme.dp(40), Math.min(Theme.dp(66), root.width * 0.044))
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Text {
                        width: Math.min(parent.width, Theme.dp(1160))
                        text: root.recommendation
                            ? String(root.recommendation.shortDescription || "No short description is available from the Steam catalog.")
                            : (root.loading ? "Loading game information…" : "")
                        color: Theme.textSecondary
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(17)
                        lineHeight: 1.25
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Row {
                        spacing: Theme.dp(22)
                        Item {
                            id: storeAction
                            width: storeButton.width
                            height: storeButton.height
                            PillButton {
                                id: storeButton
                                label: root.loading ? "Loading…" : "Open Steam Store"
                                icon: "info"
                                focused: root.section === 0 && !root.screenshotLightbox
                                dimmed: root.section !== 0
                                ghost: false
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: root.storeRequested()
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, root.width * 0.30)
                            text: root.statusText !== "" ? root.statusText : (root.trailerLoading ? "Preparing trailer preview…" : (trailer.visible ? "TRAILER AVAILABLE" : "STORE MEDIA"))
                            color: Theme.textMuted
                            font.family: Theme.sans
                            font.pixelSize: Theme.dp(12)
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // Why Orbit surfaced this title: the library signals behind the
            // pick, straight from the recommendation scorer.
            Row {
                id: reasonsRow
                width: parent.width - Theme.dp(152)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.dp(12)
                visible: root.matchReasons.length > 0

                Repeater {
                    model: root.matchReasons
                    Rectangle {
                        width: reasonText.implicitWidth + Theme.dp(28)
                        height: Theme.dp(38)
                        radius: height / 2
                        color: Theme.accentWash
                        border.width: 1
                        border.color: Theme.accentLine
                        Text {
                            id: reasonText
                            anchors.centerIn: parent
                            text: modelData
                            color: Theme.accent
                            font.family: Theme.sans
                            font.pixelSize: Theme.dp(13)
                            font.weight: Font.DemiBold
                            wrapMode: Text.NoWrap
                        }
                    }
                }
            }

            Row {
                id: statsRow
                width: parent.width - Theme.dp(152)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.dp(18)
                visible: root.statItems.length > 0

                Repeater {
                    model: root.statItems
                    Rectangle {
                        width: (statsRow.width - statsRow.spacing * Math.max(0, root.statItems.length - 1)) / Math.max(1, root.statItems.length)
                        height: Theme.dp(78)
                        radius: Theme.dp(14)
                        color: Theme.glassSurface
                        border.width: 1
                        border.color: Theme.surfaceBorder
                        Column {
                            anchors.fill: parent
                            anchors.margins: Theme.dp(14)
                            spacing: Theme.dp(8)
                            CapsLabel { text: modelData.label; color: Theme.textMuted; tracking: 0.10; size: Theme.dp(11) }
                            Text {
                                width: parent.width
                                text: modelData.value
                                color: Theme.text
                                font.family: Theme.sans
                                font.weight: Font.Bold
                                font.pixelSize: Theme.dp(19)
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }

            Row {
                id: aboutSection
                width: parent.width - Theme.dp(152)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.dp(36)

                Column {
                    width: parent.width * 0.62
                    spacing: Theme.dp(10)
                    CapsLabel { text: "ABOUT"; color: root.section === 1 ? Theme.textSecondary : Theme.textMuted; tracking: 0.12; size: Theme.dp(13) }
                    Text {
                        width: parent.width
                        text: root.descriptionText !== "" ? root.descriptionText : "No description is available for this game in the Steam catalog."
                        color: Theme.text
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(18)
                        lineHeight: 1.34
                        wrapMode: Text.WordWrap
                        maximumLineCount: root.aboutExpanded ? 999 : 4
                        elide: root.aboutExpanded ? Text.ElideNone : Text.ElideRight
                    }
                    Text {
                        visible: root.descriptionText.length > 420
                        text: root.aboutExpanded ? "A  COLLAPSE ABOUT" : "A  EXPAND ABOUT"
                        color: Theme.accent
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(11)
                        font.weight: Font.DemiBold
                        font.letterSpacing: Theme.dp(0.7)
                    }
                }

                Column {
                    width: parent.width - parent.width * 0.62 - Theme.dp(36)
                    spacing: Theme.dp(22)
                    Repeater {
                        model: root.infoItems
                        Column {
                            width: parent.width
                            spacing: Theme.dp(7)
                            CapsLabel { text: modelData.label; color: Theme.textMuted; tracking: 0.11; size: Theme.dp(11) }
                            Text {
                                width: parent.width
                                text: modelData.value
                                color: Theme.text
                                font.family: Theme.sans
                                font.pixelSize: Theme.dp(15)
                                font.weight: Font.DemiBold
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
            }

            Column {
                id: screenshotSection
                width: parent.width - Theme.dp(152)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.dp(10)
                visible: root.screenshots.length > 0

                Row {
                    width: parent.width
                    spacing: Theme.dp(18)
                    CapsLabel { text: "SCREENSHOTS"; color: root.section === 2 ? Theme.textSecondary : Theme.textMuted; tracking: 0.12; size: Theme.dp(13) }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: (root.screenshotIndex + 1) + " / " + root.screenshots.length
                        color: Theme.textMuted
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(12)
                    }
                }
                ListView {
                    id: shots
                    width: parent.width
                    height: Theme.dp(190)
                    orientation: ListView.Horizontal
                    spacing: Theme.dp(14)
                    interactive: false
                    clip: true
                    model: root.screenshots
                    currentIndex: root.screenshotIndex
                    delegate: Item {
                        width: Theme.dp(330)
                        height: Theme.dp(190)
                        readonly property bool current: index === root.screenshotIndex && root.section === 2

                        Rectangle {
                            id: screenshotCard
                            anchors.centerIn: parent
                            width: Theme.dp(330)
                            height: Theme.dp(176)
                            radius: Theme.dp(12)
                            color: Theme.cardBase
                            border.width: current ? Theme.dp(2) : 1
                            border.color: current ? Theme.accentLine : Theme.surfaceBorder
                            clip: true
                            scale: current ? 1.035 : 1.0
                            Behavior on scale { SpringBehavior { quick: true } }
                            Image {
                                anchors.fill: parent
                                anchors.margins: Theme.dp(5)
                                source: String(modelData.path_full || modelData.path_thumbnail || "")
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: true
                                mipmap: true
                                smooth: true
                            }
                        }
                        Loader {
                            anchors.fill: screenshotCard
                            active: current
                            sourceComponent: FocusRing {
                                cornerRadius: screenshotCard.radius
                                gapWidth: Theme.dp(5)
                                active: current
                            }
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: screenshotViewer
        anchors.fill: parent
        z: 100
        visible: root.screenshotLightbox
        color: "#05070b"

        Image {
            anchors.fill: parent
            anchors.margins: Theme.dp(72)
            source: root.screenshots.length > root.screenshotIndex
                ? String(root.screenshots[root.screenshotIndex].path_full || root.screenshots[root.screenshotIndex].path_thumbnail || "")
                : ""
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: true
            mipmap: true
            smooth: true
        }
        Row {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.dp(46)
            spacing: Theme.dp(18)
            CapsLabel { text: "SCREENSHOT"; color: Theme.accent; tracking: 0.14; size: Theme.dp(12) }
            Text {
                text: root.screenshots.length > 0
                    ? (root.screenshotIndex + 1) + " / " + root.screenshots.length
                    : ""
                color: Theme.textSecondary
                font.family: Theme.sans
                font.pixelSize: Theme.dp(13)
            }
            Item { width: Math.max(0, parent.width - Theme.dp(350)); height: 1 }
            Text {
                text: "D-PAD  PREVIOUS / NEXT     A / B  CLOSE"
                color: Theme.text
                font.family: Theme.sans
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(12)
            }
        }
    }

    Keys.onPressed: {
        if (event.isAutoRepeat && !(event.key === Qt.Key_Up || event.key === Qt.Key_Down
                                    || event.key === Qt.Key_Left || event.key === Qt.Key_Right
                                    || event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown))
            return;

        if (root.screenshotLightbox) {
            if (api.keys.isCancel(event) || api.keys.isAccept(event)) {
                event.accepted = true;
                root.screenshotLightbox = false;
                Sound.cancel();
            } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                event.accepted = true;
                stepScreenshot(event.key === Qt.Key_Left ? -1 : 1);
            } else {
                event.accepted = true;
            }
            return;
        }

        // Never allow the shell/Discovery page to interpret a Details key as
        // the preview fullscreen shortcut.
        if (api.keys.isDetails(event)) {
            event.accepted = true;
        } else if (api.keys.isCancel(event)) {
            event.accepted = true;
            closeRequested();
        } else if (api.keys.isAccept(event)) {
            event.accepted = true;
            if (section === 2 && screenshots.length > 0) {
                root.screenshotLightbox = true;
                Sound.enter();
            } else if (section === 1) {
                root.aboutExpanded = !root.aboutExpanded;
                Sound.enter();
            } else if (recommendation && recommendation.storeUrl) {
                storeRequested();
            } else Sound.edge();
        } else if (event.key === Qt.Key_Down) {
            event.accepted = true;
            if (section === 0) scrollToSection(1);
            else if (section === 1 && screenshots.length > 0) scrollToSection(2);
            else scrollBy(Math.max(Theme.dp(220), content.height * 0.72));
        } else if (event.key === Qt.Key_Up) {
            event.accepted = true;
            if (section === 2) scrollToSection(1);
            else if (section === 1) scrollToSection(0);
            else scrollBy(-Math.max(Theme.dp(220), content.height * 0.72));
        } else if (event.key === Qt.Key_Right) {
            event.accepted = true;
            if (section === 2) stepScreenshot(1);
            else scrollBy(Theme.dp(100));
        } else if (event.key === Qt.Key_Left) {
            event.accepted = true;
            if (section === 2) stepScreenshot(-1);
            else scrollBy(-Theme.dp(100));
        } else if (event.key === Qt.Key_PageDown || api.keys.isPageDown(event)) {
            event.accepted = true;
            scrollBy(content.height * 0.9);
        } else if (event.key === Qt.Key_PageUp || api.keys.isPageUp(event)) {
            event.accepted = true;
            scrollBy(-content.height * 0.9);
        }
    }
}
