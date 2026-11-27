import QtQuick 2.15
import QtMultimedia 5.15
import "../core"
import "../sound"
import "../ui"
import "../core/Discovery.js" as Discovery
import "../core/IGDB.js" as IGDB
import "../core/VideoControls.js" as VideoControls

FocusScope {
    id: page

    focus: true

    signal detailRequested(var game)
    signal launchRequested(var game)
    signal tabRequested(int index)
    signal chromeRequested()

    // Discover is Steam-only. SurpriseMePage embeds this same player with
    // localOnly=true, keeping local and external discovery in separate tabs.
    property bool localOnly: false
    property var gameList: []
    property int currentIndex: 0
    readonly property int mode: localOnly ? 0 : 1 // 0 local deck, 1 unowned Steam catalog
    property bool recommendationModeLoading: false
    property string recommendationStatus: ""
    property string recommendationTrailerSource: ""
    property string recommendationTrailerError: ""
    property bool recommendationTrailerLoading: false
    property bool recommendationDetailsOpen: false
    property var recommendationDetail: null
    property bool videoLoadFailed: false
    property bool waitingForRecommendationBatch: false
    property int deckCountBeforeBatch: 0
    property bool hasVideoLibrary: false
    property int localVideoCount: 0
    property string lastLocalGameKey: ""
    property bool videoFullscreen: false
    readonly property bool showQueue: width >= Theme.dp(1180)
    readonly property int upcomingCount: Math.min(4, Math.max(0, gameList.length - 1))
    readonly property string modeLabel: mode === 1 ? "DISCOVERY / NOT OWNED" : "SURPRISE ME / YOUR LIBRARY"

    readonly property var currentGame: gameList.length > 0 && currentIndex >= 0 && currentIndex < gameList.length
                                       ? gameList[currentIndex] : null
    // Steam trailers are resolved by the local helper to a Qt-friendly cached
    // file. Surprise Me reads the local Pegasus assets.video field directly.
    readonly property string videoSource: currentGame
        ? (mode === 1
            ? recommendationTrailerSource
            : (currentGame.assets && currentGame.assets.video ? currentGame.assets.video : ""))
        : ""
    readonly property bool videoFailed: videoSource === "" || videoLoadFailed
    readonly property var currentRating: Theme.showRatings && mode === 0 ? IGDB.ratingInfo(currentGame) : null
    readonly property real deckProgress: gameList.length > 0 ? (currentIndex + 1) / gameList.length : 0

    readonly property bool ownsBackdrop: true
    readonly property real backdropBlur: 0
    readonly property real chromeScrim: 0
    readonly property real scrimTop: 0
    readonly property real scrimMid: 0
    readonly property real scrimBottom: 0
    readonly property Item focusedArtItem: null
    readonly property Item menuAnchor: null
    // All controller guidance lives in the shell's HintBar; do not repeat it
    // as decorative on-screen buttons inside the discovery card.
    readonly property var hints: recommendationDetailsOpen
        ? (recommendationDetails.screenshotLightbox
            ? [ { glyph: "dpad", label: "Previous / next image" }, { glyph: "A", label: "Close image" }, { glyph: "B", label: "Close image" } ]
            : recommendationDetails.section === 2
                ? [ { glyph: "A", label: "View screenshot" }, { glyph: "dpad", label: "Browse images" }, { glyph: "B", label: "Back" } ]
                : [ { glyph: "A", label: "Open Steam Store" }, { glyph: "B", label: "Back" }, { glyph: "dpad", label: "Scroll sections" } ])
        : videoFullscreen
        ? [ { glyph: "A", label: videoPlayer.playbackState === MediaPlayer.PlayingState ? "Pause" : "Play" },
            { glyph: "Y", label: "Skip" }, { glyph: "dpad", label: "Seek ±5s" },
            { glyph: "X", label: "Exit fullscreen" }, { glyph: "B", label: "Home" } ]
        : !currentGame
        ? (mode === 1
            ? (recommendationModeLoading
                ? [ { glyph: "B", label: "Home" }, { glyph: "LB RB", label: "Tabs" } ]
                : [ { glyph: "A", label: "Retry" }, { glyph: "B", label: "Home" }, { glyph: "LB RB", label: "Tabs" } ])
            : [ { glyph: "Y", label: "New pick" }, { glyph: "B", label: "Home" }, { glyph: "LB RB", label: "Tabs" } ])
        : mode === 1
        ? (videoSource !== "" && !videoFailed
            ? [ { glyph: "A", label: "Details" }, { glyph: "X", label: "Fullscreen" },
                { glyph: "Y", label: "Skip" }, { glyph: "dpad", label: "Next pick" },
                { glyph: "B", label: "Home" }, { glyph: "LB RB", label: "Tabs" } ]
            : [ { glyph: "A", label: "Details" }, { glyph: "Y", label: "Skip" },
                { glyph: "dpad", label: "Next pick" }, { glyph: "B", label: "Home" }, { glyph: "LB RB", label: "Tabs" } ])
        : (videoSource !== "" && !videoFailed
            ? [ { glyph: "A", label: "Details" }, { glyph: "X", label: "Fullscreen" },
                { glyph: "Y", label: "Skip" }, { glyph: "dpad", label: "Next pick" },
                { glyph: "B", label: "Home" }, { glyph: "LB RB", label: "Tabs" } ]
            : [ { glyph: "A", label: "Details" }, { glyph: "Y", label: "Skip" },
                { glyph: "dpad", label: "Next pick" }, { glyph: "B", label: "Home" }, { glyph: "LB RB", label: "Tabs" } ])

    StoreRecommendationsClient {
        id: recommendationClient
        pageContext: "discover"
    }

    Connections {
        target: recommendationClient
        function onRecommendationsChanged() {
            if (page.mode !== 1) return;
            page.recommendationModeLoading = recommendationClient.loading;
            page.recommendationStatus = recommendationClient.status;
            var newCount = (recommendationClient.recommendations || []).length;
            page.syncRecommendationDeck();
            if (page.waitingForRecommendationBatch && newCount > 0) {
                // loadMore appends to the current deck; keep the cursor on its
                // former last item so the next D-pad press reveals the first
                // newly appended title. A full refresh replaces the deck and
                // should restart at index zero.
                if (newCount > page.deckCountBeforeBatch)
                    page.currentIndex = Math.max(0, Math.min(page.deckCountBeforeBatch - 1, newCount - 1));
                else
                    page.currentIndex = 0;
                page.waitingForRecommendationBatch = false;
            } else if (page.currentIndex >= page.gameList.length) {
                page.currentIndex = Math.max(0, page.gameList.length - 1);
            }
        }
        function onLoadingChanged() {
            page.recommendationModeLoading = recommendationClient.loading;
            page.recommendationStatus = recommendationClient.status;
            // A completed refresh can legitimately yield no new candidates;
            // clear the waiting flag while keeping the old deck usable.
            if (!recommendationClient.loading && page.waitingForRecommendationBatch
                    && page.gameList.length === page.deckCountBeforeBatch)
                page.waitingForRecommendationBatch = false;
        }
        function onStatusChanged() { page.recommendationStatus = recommendationClient.status; }
        function onTrailerReady(appid, url, error) {
            if (page.mode !== 1 || !page.currentGame) return;
            if (Number(page.currentGame.id) !== Number(appid)) return;
            page.recommendationTrailerSource = url || "";
            page.recommendationTrailerLoading = false;
            page.recommendationTrailerError = url ? "" : (error || "No playable Steam trailer is available for this game.");
            page.videoLoadFailed = false;
        }
    }

    function syncRecommendationDeck() {
        gameList = (recommendationClient.recommendations || []).slice(0);
        if (currentIndex >= gameList.length) currentIndex = Math.max(0, gameList.length - 1);
    }

    // The shell calls leave() when this tab is hidden or a game launches.
    // Keep the selected deck/cache, but release every transient focus/player state.
    function leave() {
        if (recommendationDetailsOpen) {
            recommendationDetailsOpen = false;
            recommendationDetail = null;
        }
        videoFullscreen = false;
        videoPlayer.pause();
    }

    // Native Pegasus Details is used for owned games. The shell calls these
    // hooks so the cinematic preview never plays underneath the Details player.
    function pausePreviewForDetails() {
        videoFullscreen = false;
        videoPlayer.pause();
    }

    function resumePreviewAfterDetails() {
        Qt.callLater(function() {
            if (page.activeFocus && !page.recommendationDetailsOpen && !page.videoFullscreen
                    && page.videoSource !== "" && !page.videoFailed)
                videoPlayer.play();
        });
    }

    function openRecommendationDetails() {
        if (mode !== 1 || !currentGame) { Sound.edge(); return; }
        // Fullscreen is a deck-preview state only. Clear it before activating
        // the Steam Details overlay so a pending fullscreen key/state cannot
        // reappear above the Details page.
        videoFullscreen = false;
        videoPlayer.pause();
        recommendationDetail = currentGame;
        recommendationDetailsOpen = true;
        Sound.enter();
        Qt.callLater(function() { if (recommendationDetailsOpen) recommendationDetails.forceActiveFocus(); });
    }

    function closeRecommendationDetails() {
        if (!recommendationDetailsOpen) return;
        recommendationDetailsOpen = false;
        recommendationDetail = null;
        Sound.cancel();
        Qt.callLater(function() {
            if (!recommendationDetailsOpen) {
                page.forceActiveFocus();
                if (videoSource !== "" && !videoFailed)
                    videoPlayer.play();
            }
        });
    }

    function openRecommendationStore() {
        var item = recommendationDetail || currentGame;
        if (!item || !item.storeUrl) { Sound.edge(); return; }
        Qt.openUrlExternally(item.storeUrl);
        Sound.enter();
    }

    function toggleVideoPlayback() {
        if (videoSource === "" || videoFailed) { Sound.edge(); return; }
        if (videoPlayer.playbackState === MediaPlayer.PlayingState) {
            videoPlayer.pause();
        } else {
            videoPlayer.play();
        }
        Sound.tick();
    }

    function requestNextRecommendationBatch() {
        if (mode !== 1 || recommendationClient.loading) { Sound.edge(); return; }
        deckCountBeforeBatch = gameList.length;
        waitingForRecommendationBatch = true;
        recommendationClient.loadMore();
    }

    function seekVideo(deltaMs) {
        if (!VideoControls.canSeek(videoPlayer)) {
            Sound.edge();
            return;
        }
        videoPlayer.seek(VideoControls.seekTarget(videoPlayer.position, videoPlayer.duration, deltaMs));
        Sound.tick();
    }

    function toggleVideoFullscreen() {
        if (videoSource === "" || videoFailed) {
            Sound.edge();
            return;
        }
        videoFullscreen = !videoFullscreen;
        Sound.enter();
    }

    function localGameKey(game) {
        if (!game) return "";
        return String(game.id !== undefined ? game.id : (game.title || game.name || ""));
    }

    function buildList(previousGame) {
        if (!localOnly) return;
        var games = api.allGames && typeof api.allGames.toVarArray === "function"
            ? api.allGames.toVarArray() : [];
        var selection = Discovery.reshuffleGameList(games, previousGame || currentGame, Math.random);
        hasVideoLibrary = selection.hasVideo;
        localVideoCount = selection.videoCount || 0;
        gameList = selection.games;
        currentIndex = 0;
        // Do not show the same Surprise Me pick on two consecutive visits,
        // even if the weighted shuffle happened to draw it first again.
        if (gameList.length > 1 && localGameKey(gameList[0]) === lastLocalGameKey) {
            var swapIndex = 1 + Math.floor(Math.random() * (gameList.length - 1));
            var first = gameList[0];
            gameList[0] = gameList[swapIndex];
            gameList[swapIndex] = first;
        }
        lastLocalGameKey = localGameKey(gameList.length > 0 ? gameList[0] : null);
    }

    function enter() {
        if (localOnly) {
            buildList(currentGame);
            if (activeFocus && videoSource !== "" && !videoFailed)
                videoPlayer.play();
        }
    }

    function pickPrevious(playSound) {
        if (gameList.length <= 1) { Sound.edge(); return; }
        if (currentIndex > 0) currentIndex--;
        else currentIndex = gameList.length - 1;
        if (playSound !== false) Sound.tick();
    }

    function skipCurrent() {
        if (!currentGame) { Sound.edge(); return; }
        // The recommendation client already records the published deck in its
        // persistent history. Skipping therefore advances without reintroducing
        // the title into later waves.
        pickNext(true);
    }

    function pickNext(playSound) {
        if (mode === 1) {
            if (gameList.length === 0) {
                if (!recommendationClient.loading) recommendationClient.load();
                else Sound.edge();
                return;
            }
            if (currentIndex < gameList.length - 1) {
                currentIndex++;
            } else if (!recommendationClient.loading) {
                // Discover is a rotating deck, not an endlessly growing list.
                // Start a completely fresh 20-title wave so old cards cannot
                // dominate after repeated skips.
                deckCountBeforeBatch = gameList.length;
                waitingForRecommendationBatch = true;
                recommendationClient.refresh();
            } else {
                Sound.edge();
            }
            if (playSound !== false) Sound.tick();
            return;
        }
        if (gameList.length === 0) {
            Sound.edge();
            return;
        }

        if (currentIndex < gameList.length - 1) {
            currentIndex = Discovery.nextIndex(gameList.length, currentIndex);
        } else if (gameList.length > 1) {
            // A fresh shuffled pass starts only after every title in this deck
            // has been shown. The previous pick is moved away from slot zero.
            buildList(currentGame);
        }

        if (playSound !== false)
            Sound.tick();
    }

    function previewGame(offset) {
        if (gameList.length <= 1)
            return null;
        return gameList[(currentIndex + offset) % gameList.length];
    }

    function previewArt(game) {
        if (!game) return "";
        if (mode === 1)
            return game.headerImage || (game.screenshots && game.screenshots.length > 0 ? (game.screenshots[0].path_full || game.screenshots[0].path_thumbnail || "") : "");
        if (!game.assets)
            return "";
        var shots = game.assets.screenshotList;
        if (shots && shots.length > 0)
            return shots[0];
        if (game.assets.screenshot)
            return game.assets.screenshot;
        return game.assets.background || game.assets.tile || game.assets.boxFront || "";
    }

    function fallbackSource(game) {
        if (!game) return "";
        if (mode === 1)
            return game.background || game.headerImage || (game.screenshots && game.screenshots.length > 0 ? (game.screenshots[0].path_full || game.screenshots[0].path_thumbnail || "") : "");
        if (!game.assets)
            return "";
        var shots = game.assets.screenshotList;
        if (shots && shots.length > 0) {
            var pick = Math.floor(Math.random() * shots.length);
            return shots[pick];
        }
        if (game.assets.screenshot)
            return game.assets.screenshot;
        return game.assets.background || game.assets.tile || game.assets.boxFront || "";
    }

    function collectionName(game) {
        if (mode === 1) return "Not in Orbit";
        return game && game.collections && game.collections.count > 0
                ? game.collections.get(0).name : "Your collection";
    }

    function titleForIndex(value) {
        return value < 10 ? "0" + String(value) : String(value);
    }

    function toggleFavourite() {
        // Y / Triangle is the same one-step skip as the D-pad in both decks.
        // Do not remove a Steam card from a live model: that changed its index
        // semantics and made controller skipping feel different from Surprise Me.
        pickNext();
    }

    onCurrentGameChanged: {
        if (localOnly && currentGame)
            recommendationClient.writeLog("surprise_me_pick", { page: "surprise_me", result: currentGame.title || currentGame.name || "selected" }, "DEBUG");
        recommendationTrailerSource = "";
        recommendationTrailerError = "";
        recommendationTrailerLoading = mode === 1 && !!currentGame;
        videoLoadFailed = false;
        if (recommendationDetailsOpen)
            recommendationDetail = currentGame;
        if (mode === 1 && currentGame)
            recommendationClient.requestTrailer(currentGame);
    }

    Component.onCompleted: {
        recommendationClient.writeLog(localOnly ? "surprise_me_page_entered" : "discover_page_entered",
            { page: localOnly ? "surprise_me" : "discover", candidateCount: gameList.length });
        if (!localOnly) {
            recommendationModeLoading = recommendationClient.loading;
            recommendationStatus = recommendationClient.status;
            if (recommendationClient.recommendations.length === 0 && !recommendationClient.loading)
                recommendationClient.load();
        }
    }

    onActiveFocusChanged: {
        if (activeFocus) {
            recommendationClient.writeLog(localOnly ? "surprise_me_page_focused" : "discover_page_focused",
                { page: localOnly ? "surprise_me" : "discover", resultCount: gameList.length,
                  generation: recommendationClient.generation }, "DEBUG");
            if (localOnly && gameList.length === 0 && api.allGames && api.allGames.count > 0)
                buildList();
            if (!localOnly && recommendationClient.recommendations.length === 0 && !recommendationClient.loading)
                recommendationClient.load();
            if (videoSource !== "" && !recommendationDetailsOpen)
                videoPlayer.play();
        } else {
            videoFullscreen = false;
            videoPlayer.pause();
        }
    }

    onRecommendationDetailsOpenChanged: {
        if (recommendationDetailsOpen) {
            videoFullscreen = false;
            videoPlayer.pause();
        }
    }

    Keys.onPressed: {
        // The child Details FocusScope owns its controls. Any otherwise
        // unhandled key must not fall through and toggle the deck fullscreen.
        if (recommendationDetailsOpen) {
            event.accepted = true;
            return;
        }
        if (event.isAutoRepeat && !(event.key === Qt.Key_Left || event.key === Qt.Key_Right
                                    || event.key === Qt.Key_Up || event.key === Qt.Key_Down))
            return;

        if (page.videoFullscreen) {
            event.accepted = true;
            if (api.keys.isDetails(event)) {
                page.videoFullscreen = false;
                Sound.cancel();
            } else if (api.keys.isCancel(event)) {
                page.videoFullscreen = false;
                Sound.cancel();
                page.tabRequested(0);
            } else if (api.keys.isAccept(event)) {
                page.toggleVideoPlayback();
            } else if (api.keys.isFilters(event)) {
                // Filters is Pegasus' configured Y / Triangle action. Keep it
                // consistent with the normal deck: exit fullscreen and skip.
                page.videoFullscreen = false;
                page.toggleFavourite();
            } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                page.seekVideo(-5000);
            } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                page.seekVideo(5000);
            }
            return;
        }

        if (event.isAutoRepeat)
            return;
        if (api.keys.isDetails(event)) {
            event.accepted = true;
            page.toggleVideoFullscreen();
            return;
        }
        if (api.keys.isAccept(event)) {
            event.accepted = true;
            if (mode === 1) {
                if (currentGame) {
                    page.openRecommendationDetails();
                } else if (!recommendationClient.loading) {
                    recommendationClient.load();
                    Sound.enter();
                } else {
                    Sound.edge();
                }
            } else if (currentGame) {
                detailRequested(currentGame);
            } else {
                Sound.edge();
            }
            return;
        }
        if (event.key === Qt.Key_Up) {
            event.accepted = true;
            chromeRequested();
            return;
        }
        if (event.key === Qt.Key_Left) {
            event.accepted = true;
            page.pickPrevious();
            return;
        }
        if (event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
            event.accepted = true;
            page.pickNext();
            return;
        }
        if (api.keys.isFilters(event)) {
            event.accepted = true;
            // Y / Triangle is deliberately a one-way "not this one" action.
            // D-pad left/right remains navigation, so the two controls are no
            // longer redundant.
            page.skipCurrent();
            return;
        }
        if (api.keys.isCancel(event)) {
            event.accepted = true;
            Sound.cancel();
            tabRequested(0);
        }
    }

    StoreRecommendationDetails {
        id: recommendationDetails
        anchors.fill: parent
        z: 40
        visible: page.recommendationDetailsOpen
        focus: page.recommendationDetailsOpen
        recommendation: page.recommendationDetail || page.currentGame
        trailerSource: page.recommendationTrailerSource
        loading: false
        statusText: page.recommendationTrailerError
        trailerLoading: page.recommendationTrailerLoading
        onCloseRequested: page.closeRecommendationDetails()
        onStoreRequested: page.openRecommendationStore()
    }

    Rectangle {
        anchors.fill: parent
        color: "#05070b"
    }

    Video {
        id: videoPlayer
        anchors.fill: parent
        // Set the media role before source, so the backend treats this as trailer audio.
        audioRole: MediaPlayer.VideoRole
        volume: Theme.trailerVolume
        muted: false
        source: page.videoSource
        fillMode: page.videoFullscreen ? VideoOutput.PreserveAspectFit : VideoOutput.PreserveAspectCrop
        autoPlay: false
        loops: 1
        visible: page.videoSource !== "" && !page.videoFailed

        onSourceChanged: {
            page.videoLoadFailed = false;
            stop();
            if (page.activeFocus && source !== "")
                play();
        }
        onErrorChanged: {
            if (error !== MediaPlayer.NoError)
                page.videoLoadFailed = true;
        }
        onStatusChanged: {
            if (status === MediaPlayer.EndOfMedia) {
                page.pickNext(false);
            } else if (status === MediaPlayer.Loaded || status === MediaPlayer.Buffered) {
                page.videoLoadFailed = false;
                if (page.activeFocus && source !== "" && playbackState !== MediaPlayer.PlayingState)
                    play();
            }
        }
        Component.onDestruction: stop()
    }

    Image {
        anchors.fill: parent
        visible: page.videoFailed
        source: page.fallbackSource(page.currentGame)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true
        sourceSize.width: page.width
        sourceSize.height: page.height
    }

    Rectangle {
        anchors.fill: parent
        visible: !page.videoFullscreen
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#92060910" }
            GradientStop { position: 0.38; color: "#55060910" }
            GradientStop { position: 0.68; color: "#a7060910" }
            GradientStop { position: 1.0; color: "#f2080a10" }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#071018"
        visible: !page.videoFullscreen
        opacity: 0.20
    }

    // Small, quiet signal header: a distinct visual identity without another
    // row of duplicate controller instructions.
    Row {
        id: masthead
        visible: !page.videoFullscreen
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.leftMargin: Theme.dp(72)
        anchors.topMargin: Theme.dp(40)
        spacing: Theme.dp(14)

        Item {
            width: Theme.dp(28)
            height: Theme.dp(28)
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                anchors.centerIn: parent
                width: Theme.dp(22)
                height: width
                radius: width / 2
                color: "transparent"
                border.width: Theme.dp(1)
                border.color: Theme.accent
            }
            Rectangle {
                anchors.centerIn: parent
                width: Theme.dp(6)
                height: width
                radius: width / 2
                color: Theme.accent
            }
            Rectangle {
                width: Theme.dp(4)
                height: width
                radius: width / 2
                color: Theme.accent
                anchors.horizontalCenter: parent.horizontalCenter
                y: 0
            }
        }

        Column {
            spacing: Theme.dp(3)
            Text {
                text: "ORBIT  /  " + page.modeLabel
                color: "#d7e7e4"
                font.family: Theme.sans
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(16)
                font.letterSpacing: Theme.dp(2.5)
            }
            Text {
                text: page.mode === 1 ? "STEAM DISCOVERY  ·  NOT IN YOUR LIBRARY" : (page.hasVideoLibrary ? "CINEMATIC PREVIEWS  ·  FULL LIBRARY" : "ARTWORK PREVIEWS  ·  FULL LIBRARY")
                color: "#a5b9b7"
                font.family: Theme.sans
                font.pixelSize: Theme.dp(12)
                font.letterSpacing: Theme.dp(1.1)
            }
        }
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: Theme.dp(72)
        anchors.top: parent.top
        anchors.topMargin: Theme.dp(48)
        spacing: Theme.dp(10)
        visible: !page.videoFullscreen && page.currentGame !== null

        Rectangle {
            width: Theme.dp(7)
            height: width
            radius: width / 2
            color: page.videoSource !== "" && !page.videoFailed ? Theme.accent : "#e9b879"
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            text: page.videoSource !== "" && !page.videoFailed ? "LIVE PREVIEW" : "ARTWORK MODE"
            color: "#dce7e4"
            font.family: Theme.sans
            font.weight: Font.DemiBold
            font.pixelSize: Theme.dp(13)
            font.letterSpacing: Theme.dp(1.6)
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // Main information surface. Gameplay/trailer remains visible around the
    // glass panel, while metadata is grouped into a few strong reading levels.
    Rectangle {
        id: infoPanel
        visible: !page.videoFullscreen
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.dp(72)
        anchors.bottomMargin: Theme.dp(72)
        width: page.showQueue
               ? Math.min(page.width * 0.58, Theme.dp(1060))
               : page.width - Theme.dp(144)
        height: Math.min(Theme.dp(358), page.height * 0.50)
        radius: Theme.dp(20)
        color: "#bf0c111a"
        border.width: 1
        border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.24)
        clip: true

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            width: Theme.dp(104)
            height: Theme.dp(3)
            color: Theme.accent
        }

        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Theme.dp(1)
            color: "#22ffffff"
        }

        Column {
            id: panelText
            anchors.fill: parent
            anchors.margins: Theme.dp(28)
            spacing: Theme.dp(13)

            // Deck swap: the text dips and rises so the new pick reads as one
            // motion rather than a hard re-layout. Translate, not y — anchors
            // own the position.
            property real swapPhase: 0.0
            opacity: 0.55 + 0.45 * (1.0 - Math.min(1.0, swapPhase))
            transform: Translate { y: Theme.dp(10) * Math.min(1.0, panelText.swapPhase) }

            Connections {
                target: page
                function onCurrentGameChanged() { panelSwap.restart(); }
            }

            SequentialAnimation {
                id: panelSwap
                running: false
                NumberAnimation { target: panelText; property: "swapPhase"; to: 1.0; duration: Theme.durQuick; easing.type: Theme.easeSoft }
                NumberAnimation { target: panelText; property: "swapPhase"; to: 0.0; duration: Theme.durBase; easing.type: Theme.easeSoft }
            }

            Row {
                width: parent.width
                spacing: Theme.dp(12)
                Text {
                    id: deckLeft
                    text: page.mode === 1 ? "STEAM DISCOVERY  /  " + page.titleForIndex(page.currentIndex + 1) : "SURPRISE PICK  /  " + page.titleForIndex(page.currentIndex + 1)
                    color: Theme.accent
                    font.family: Theme.sans
                    font.weight: Font.DemiBold
                    font.pixelSize: Theme.dp(13)
                    font.letterSpacing: Theme.dp(1.7)
                    anchors.verticalCenter: parent.verticalCenter
                }
                Item {
                    width: Math.max(0, parent.width - deckLeft.implicitWidth - deckRight.implicitWidth - Theme.dp(14))
                    height: 1
                }
                Text {
                    id: deckRight
                    text: page.gameList.length > 0 ? page.titleForIndex(page.gameList.length) + " IN DECK" : "NO GAMES"
                    color: "#a9b9c0"
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(12)
                    font.letterSpacing: Theme.dp(1)
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Text {
                width: parent.width
                text: page.currentGame ? page.currentGame.title : (page.mode === 1 ? "Finding a recommendation…" : "Your library is empty")
                color: "#ffffff"
                font.family: Theme.sans
                font.weight: Font.Bold
                font.pixelSize: Math.max(Theme.dp(32), Math.min(Theme.dp(52), page.width * 0.032))
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.WordWrap
            }

            Text {
                width: parent.width
                visible: page.currentGame !== null
                text: page.currentGame && (page.currentGame.description || page.currentGame.summary || page.currentGame.shortDescription)
                      ? (page.currentGame.description || page.currentGame.summary || page.currentGame.shortDescription)
                      : (page.mode === 1 ? (page.recommendationStatus || "A recommended game from your orbit, ready for a trailer preview.") : "A title from your library, ready when you are.")
                color: "#d4dfdf"
                font.family: Theme.sans
                font.pixelSize: Theme.dp(16)
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                opacity: 0.88
            }

            Row {
                spacing: Theme.dp(10)
                visible: page.currentGame !== null

                Rectangle {
                    radius: height / 2
                    height: Theme.dp(28)
                    width: collectionText.implicitWidth + Theme.dp(22)
                    color: "#23ffffff"
                    border.width: 1
                    border.color: "#32ffffff"
                    Text {
                        id: collectionText
                        anchors.centerIn: parent
                        text: page.collectionName(page.currentGame)
                        color: "#e4eeec"
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(12)
                        elide: Text.ElideRight
                    }
                }

                Rectangle {
                    radius: height / 2
                    height: Theme.dp(28)
                    width: yearText.implicitWidth + Theme.dp(22)
                    color: "#23ffffff"
                    border.width: 1
                    border.color: "#32ffffff"
                    visible: page.mode === 0 && page.currentGame && page.currentGame.releaseYear > 0
                    Text {
                        id: yearText
                        anchors.centerIn: parent
                        text: page.currentGame ? String(page.currentGame.releaseYear) : ""
                        color: "#e4eeec"
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(12)
                    }
                }

                Rectangle {
                    radius: height / 2
                    height: Theme.dp(28)
                    width: ratingText.implicitWidth + Theme.dp(22)
                    color: "#35e9b879"
                    border.width: 1
                    border.color: "#77e9b879"
                    visible: page.mode === 0 && page.currentRating !== null
                    Text {
                        id: ratingText
                        anchors.centerIn: parent
                        text: page.currentRating
                              ? "IGDB " + page.currentRating.kind + " " + page.currentRating.rounded + "/100" : ""
                        color: "#fff0dc"
                        font.family: Theme.sans
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.dp(12)
                    }
                }

                Rectangle {
                    radius: height / 2
                    height: Theme.dp(28)
                    width: statusText.implicitWidth + Theme.dp(22)
                    color: page.videoSource !== "" && !page.videoFailed ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.16) : "#26e9b879"
                    border.width: 1
                    border.color: page.videoSource !== "" && !page.videoFailed ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.40) : "#66e9b879"
                    Text {
                        id: statusText
                        anchors.centerIn: parent
                        text: page.mode === 1 ? (page.videoSource !== "" && !page.videoFailed ? "STEAM TRAILER" : "STEAM ARTWORK") : (page.videoSource !== "" && !page.videoFailed ? "TRAILER" : "SCREENSHOT")
                        color: "#e4eeec"
                        font.family: Theme.sans
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.dp(11)
                        font.letterSpacing: Theme.dp(0.8)
                    }
                }
            }

            Item {
                width: parent.width
                height: Theme.dp(30)
                anchors.topMargin: Theme.dp(2)

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.dp(3)
                    radius: height / 2
                    color: "#42ffffff"
                }
                Rectangle {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.dp(3)
                    width: parent.width * page.deckProgress
                    radius: height / 2
                    color: Theme.accent

                    Behavior on width { SpringBehavior { } }
                }
            }
        }
    }

    // Upcoming titles make the full deck visible at a glance. This queue is
    // generated from every remaining entry, not just the trailer subset.
    Column {
        id: orbitQueue
        anchors.right: parent.right
        anchors.rightMargin: Theme.dp(72)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.dp(78)
        width: Theme.dp(390)
        spacing: Theme.dp(12)
        // The Steam Discover view is intentionally uncluttered: trailer,
        // title and metadata only. The local Surprise Me deck keeps its queue.
        visible: !page.videoFullscreen && page.mode === 0 && page.showQueue && page.gameList.length > 1

        Row {
            width: parent.width
            spacing: Theme.dp(12)
            Column {
                spacing: Theme.dp(3)
                Text {
                    text: "IN YOUR LIBRARY"
                    color: "#e0ebe8"
                    font.family: Theme.sans
                    font.weight: Font.DemiBold
                    font.pixelSize: Theme.dp(14)
                    font.letterSpacing: Theme.dp(1.8)
                }
                Text {
                    text: "NEXT " + page.titleForIndex(page.upcomingCount) + " PICKS"
                    color: "#9eafac"
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(11)
                    font.letterSpacing: Theme.dp(1.2)
                }
            }
            Item { width: 1; height: 1 }
            Item {
                id: orbitMark
                width: Theme.dp(70)
                height: Theme.dp(70)
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    anchors.centerIn: parent
                    width: Theme.dp(62)
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: 1
                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.31)
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: Theme.dp(42)
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: 1
                    border.color: "#3fe9b879"
                }
                Item {
                    anchors.fill: parent
                    RotationAnimation on rotation {
                        running: Theme.ambientMotion
                        from: 0
                        to: 360
                        duration: Theme.durOrbitalSpin
                        loops: Animation.Infinite
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Theme.dp(1)
                        width: Theme.dp(5)
                        height: width
                        radius: width / 2
                        color: Theme.accent
                    }
                }
                Text {
                    anchors.centerIn: parent
                    text: page.titleForIndex(page.currentIndex + 1)
                    color: "#ffffff"
                    font.family: Theme.sans
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(17)
                }
            }
        }

        Repeater {
            model: page.upcomingCount

            delegate: Item {
                id: queueEntry
                width: orbitQueue.width
                height: Theme.dp(82)
                property var game: page.previewGame(index + 1)

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.dp(12)
                    color: "#790b1219"
                    border.width: 1
                    border.color: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.19)
                }

                Item {
                    x: Theme.dp(7)
                    y: Theme.dp(7)
                    width: Theme.dp(104)
                    height: parent.height - Theme.dp(14)
                    clip: true

                    Image {
                        anchors.fill: parent
                        source: page.previewArt(queueEntry.game)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                        smooth: true
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: "#18060910"
                    }
                }

                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.dp(124)
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.dp(14)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(6)

                    Text {
                        width: parent.width
                        text: queueEntry.game ? queueEntry.game.title : ""
                        color: "#f2f6f4"
                        font.family: Theme.sans
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.dp(14)
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: queueEntry.game
                              ? (page.mode === 1 ? "NOT IN ORBIT" : (Number(queueEntry.game.playCount || 0) === 0 ? "UNPLAYED" : "PLAYED"))
                                + (page.mode === 1 ? (queueEntry.game.movies && queueEntry.game.movies.length ? "  ·  TRAILER" : "  ·  ARTWORK") : (queueEntry.game.assets && queueEntry.game.assets.video ? "  ·  TRAILER" : ""))
                              : ""
                        color: "#9eafac"
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(10)
                        font.letterSpacing: Theme.dp(1.1)
                        elide: Text.ElideRight
                    }
                }
            }
        }

        Text {
            width: parent.width
            visible: page.gameList.length > 0
            text: "EVERY GAME IN THE LIBRARY  ·  NO SHORT TRAILER-ONLY LOOP"
            color: "#8ea19e"
            font.family: Theme.sans
            font.pixelSize: Theme.dp(9)
            font.letterSpacing: Theme.dp(0.7)
            wrapMode: Text.WordWrap
            opacity: 0.85
        }
    }

    Text {
        anchors.left: infoPanel.left
        anchors.bottom: infoPanel.top
        anchors.bottomMargin: Theme.dp(14)
        text: page.currentGame && page.currentGame.favorite ? "SAVED TO FAVOURITES" : ""
        color: "#a9c9bf"
        font.family: Theme.sans
        font.weight: Font.DemiBold
        font.pixelSize: Theme.dp(11)
        font.letterSpacing: Theme.dp(1.1)
        visible: !page.videoFullscreen && text !== ""
    }
}
