import QtQuick 2.15
import QtMultimedia 5.15
import "../core"
import "../core/IGDB.js" as IGDB
import "../core/VideoControls.js" as VideoControls
import "../core/AWNext.js" as AWNext
import "../sound"
import "../ui"

FocusScope {
    id: page

    focus: true

    property var game: null
    property var awNextClient: null
    property var cheevosData: null
    property var raRequestedGame: null
    property int raGameIdForDetails: 0
    property string raLookupTitle: ""
    property bool waitingForRARecentGames: false
    property string raLookupError: ""
    property string achievementFilter: "all"
    property int achievementIndex: 0
    property var awRequestedGame: null

    signal launchRequested(var game)
    signal closeRequested()
    signal previewFullscreenRequested()
    signal mediaLightboxChanged(bool open)

    // The shell's hero reads this to pull its art up and dim it as the page scrolls.
    readonly property real scrollY: flick.contentY

    readonly property var screenshots: game && game.assets.screenshotList ? game.assets.screenshotList : []
    readonly property string videoSource: game && game.assets && game.assets.video ? game.assets.video : ""
    readonly property var mediaItems: {
        var out = [];
        if (videoSource !== "")
            out.push({ kind: "video", source: videoSource });
        for (var i = 0; i < screenshots.length; i++)
            out.push({ kind: "image", source: screenshots[i] });
        return out;
    }
    readonly property string description: game ? (game.description || game.summary || "") : ""
    readonly property var facts: {
        if (!game)
            return [];
        var out = [];
        if (game.developerList.length > 0)
            out.push({ label: "DEVELOPER", value: game.developerList.join(", ") });
        if (game.publisherList.length > 0)
            out.push({ label: "PUBLISHER", value: game.publisherList.join(", ") });
        if (game.extra["metacritic"] !== undefined)
            out.push({ label: "METACRITIC", value: String(game.extra["metacritic"][0]) });
        var igdb = Theme.showRatings ? IGDB.ratingInfo(game) : null;
        if (igdb) {
            var igdbValue = igdb.rounded + " / 100";
            if (igdb.count > 0)
                igdbValue += "  ·  " + igdb.count + " ratings";
            out.push({ label: igdb.kind === "CRITIC" ? "IGDB CRITIC RATING" : igdb.kind === "COMMUNITY" ? "IGDB COMMUNITY RATING" : "RATING", value: igdb.kind === "RATING" ? (igdb.score / 10).toFixed(1) + " / 10" : igdbValue });
        }
        var hltb = [];
        var hours = function(v) { return (Number(v) >= 10 ? Math.round(Number(v)) : Number(v).toFixed(1)) + " h"; };
        if (game.extra["hltb-main"] !== undefined)
            hltb.push("Main " + hours(game.extra["hltb-main"][0]));
        if (game.extra["hltb-extra"] !== undefined)
            hltb.push("Extra " + hours(game.extra["hltb-extra"][0]));
        if (game.extra["hltb-completionist"] !== undefined)
            hltb.push("100% " + hours(game.extra["hltb-completionist"][0]));
        if (hltb.length > 0)
            out.push({ label: "HOW LONG TO BEAT", value: hltb.join("  ·  ") });
        return out;
    }

    readonly property bool hasAWNextMatch: awNextClient !== null
        && awNextClient.selectedPegasusGame === game && awNextClient.gameData !== null
    readonly property bool hasRAMatch: cheevosData !== null && raGameIdForDetails > 0
        && cheevosData.currentGameID === raGameIdForDetails
        && cheevosData.achievementLoadInProgress !== true
    readonly property string achievementProvider: hasAWNextMatch ? "awnext" : (hasRAMatch ? "ra" : "")
    readonly property var allAchievements: {
        var out = [];
        if (page.achievementProvider === "awnext") {
            var source = awNextClient.gameData.achievements || [];
            for (var i = 0; i < source.length; i++)
                out.push(source[i]);
        } else if (page.achievementProvider === "ra" && cheevosData) {
            for (var j = 0; j < cheevosData.raGameCheevos.count; j++) {
                var a = cheevosData.raGameCheevos.get(j);
                out.push({
                    name: a.Title,
                    description: a.Description,
                    icon: a.BadgeName ? "https://media.retroachievements.org/Badge/" + a.BadgeName + ".png" : "",
                    unlocked: Number(a.DateEarned) > 0,
                    unlockedAt: Number(a.DateEarned) > 0 ? Math.floor(Number(a.DateEarned) / 1000) : 0,
                    rarity: a.Rarity,
                    points: a.Points,
                    hidden: false
                });
            }
        }
        return out;
    }
    readonly property var visibleAchievements: AWNext.filterAchievements(allAchievements, achievementFilter)
    readonly property var featuredAchievements: {
        var list = allAchievements.slice(0);
        var unlocked = list.filter(function(a) { return a && a.unlocked === true; });
        if (unlocked.length > 0) {
            unlocked.sort(function(a, b) {
                var ar = Number(a.rarity); var br = Number(b.rarity);
                if (isFinite(ar) && isFinite(br) && ar !== br) return ar - br;
                if (isFinite(ar) && !isFinite(br)) return -1;
                if (!isFinite(ar) && isFinite(br)) return 1;
                return String(a.name || "").localeCompare(String(b.name || ""));
            });
            return unlocked.slice(0, 5);
        }
        var locked = list.filter(function(a) { return a && a.unlocked !== true; });
        if (locked.length <= 5) return locked;
        var seed = 0;
        var title = String(game && game.title || "Orbit");
        for (var i = 0; i < title.length; i++) seed = ((seed * 31) + title.charCodeAt(i)) >>> 0;
        var out = [];
        var used = {};
        while (out.length < 5 && out.length < locked.length) {
            seed = (seed * 1664525 + 1013904223) >>> 0;
            var index = seed % locked.length;
            if (!used[index]) {
                used[index] = true;
                out.push(locked[index]);
            }
        }
        return out;
    }
    readonly property int achievementTotal: achievementProvider === "awnext" && awNextClient.gameData
        ? Number(awNextClient.gameData.total) || allAchievements.length
        : achievementProvider === "ra" && cheevosData ? Number(cheevosData.currentGameDetails.NumAchievements) || allAchievements.length : 0
    readonly property int achievementUnlocked: achievementProvider === "awnext" && awNextClient.gameData
        ? Number(awNextClient.gameData.unlocked) || 0
        : achievementProvider === "ra" && cheevosData ? Number(cheevosData.currentGameDetails.NumAwardedToUser) || 0 : 0
    readonly property int achievementPercent: AWNext.completionPercent(achievementTotal, achievementUnlocked)
    readonly property string achievementSourceLabel: achievementProvider === "awnext" ? "ACHIEVEMENT WATCHER NEXT"
        : achievementProvider === "ra" ? "RETROACHIEVEMENTS" : "ACHIEVEMENT DATA"
    readonly property string achievementStatus: {
        if (page.achievementProvider !== "")
            return page.achievementTotal > 0 ? "" : "This game has no achievement set in the selected source.";
        if (page.awNextClient && page.awNextClient.selectedPegasusGame === page.game
                && page.awNextClient.requestInFlight)
            return "Fetching achievements for this game…";
        if (page.cheevosData && page.cheevosData.currentGameID === page.raGameIdForDetails
                && page.cheevosData.achievementLoadInProgress)
            return "Loading RetroAchievements…";
        if (page.raRequestedGame === page.game && cheevosData && cheevosData.lookupInProgress)
            return "Checking RetroAchievements…";
        if (page.waitingForRARecentGames)
            return "Checking your RetroAchievements activity for this title…";
        if (page.cheevosData && page.cheevosData.currentGameID === page.raGameIdForDetails
                && page.cheevosData.statusText !== "" && page.cheevosData.statusText !== "Loading...")
            return page.cheevosData.statusText;
        if (page.awNextClient && !page.awNextClient.helperAvailable)
            return "Orbit's local achievement helper is not running. On Linux, run tools/install-orbit-aw-bridge.sh once to enable automatic startup.";
        if (page.awNextClient && page.awNextClient.helperAvailable && !page.awNextClient.connected)
            return "Orbit's bridge is running and waiting for Achievement Watcher Next…";
        if (page.raLookupError !== "")
            return page.raLookupError;
        if (page.awNextClient && page.awNextClient.selectedPegasusGame === page.game
                && page.awNextClient.statusMessage.toLowerCase().indexOf("did not find") >= 0)
            return "AW Next has no matching achievement set for this entry. Check that its source is enabled and the game has been indexed.";
        if (page.cheevosData && !page.cheevosData.hasCredentials())
            return "Configure RetroAchievements in Pegasus theme settings to use it for supported retro games.";
        return page.awNextClient ? page.awNextClient.statusMessage : "Achievement bridge is unavailable.";
    }

    // 0 hero actions, 1 about, 2 screenshots, 3 achievements
    property int section: 0
    property int actionIndex: 0
    property int shotIndex: 0
    property bool lightbox: false
    property bool videoFullscreen: false
    property var lightboxVideoPlayer: null
    property bool achievementsOverlay: false

    readonly property real sideMargin: Theme.dp(90)
    readonly property real heroHeight: Theme.dp(Theme.heroDetail)
    // What stays of the hero above a section once it has been scrolled to.
    readonly property real ledge: Theme.dp(150)

    readonly property bool hasAbout: description !== "" || facts.length > 0
    readonly property bool hasAchievements: !isSwitchGame() && achievementProvider !== "" && achievementTotal > 0
    readonly property bool hasShots: mediaItems.length > 0

    readonly property var hints: lightbox
        ? (videoFullscreen
           ? [ { glyph: "dpad", label: "Seek ±5s" }, { glyph: "B", label: "Exit video" } ]
           : [ { glyph: "dpad", label: "Previous / next" }, { glyph: "B", label: "Close" } ])
        : section === 3
        ? [ { glyph: "A", label: "Open achievements" }, { glyph: "Y", label: favouriteLabel }, { glyph: "dpad", label: "Navigate" }, { glyph: "B", label: "Back" } ]
        : section === 2
        ? [ { glyph: "A", label: "View" }, { glyph: "Y", label: favouriteLabel }, { glyph: "dpad", label: "Navigate" }, { glyph: "B", label: "Back" } ]
        : section === 1
        ? [ { glyph: "A", label: "Play" }, { glyph: "dpad", label: "Scroll" }, { glyph: "Y", label: favouriteLabel }, { glyph: "B", label: "Back" } ]
        : [ { glyph: "A", label: actionIndex === 0 ? "Play" : favouriteLabel }, { glyph: "Y", label: favouriteLabel }, { glyph: "dpad", label: videoSource !== "" && Theme.detailTrailer ? "Navigate / Preview" : "Navigate" }, { glyph: "B", label: "Back" } ]

    readonly property string favouriteLabel: game && game.favorite ? "Remove from favourites" : "Add to favourites"

    onGameChanged: {
        reset();
        awRequestedGame = null;
        raRequestedGame = null;
        raGameIdForDetails = 0;
        waitingForRARecentGames = false;
        raLookupError = "";
        Qt.callLater(function() {
            page.requestAWNextForGame();
            page.requestRetroAchievementsForGame();
        });
    }
    onAwNextClientChanged: Qt.callLater(requestAWNextForGame)
    onCheevosDataChanged: Qt.callLater(requestRetroAchievementsForGame)
    onHasAchievementsChanged: {
        if (!hasAchievements && section === 3)
            goTo(hasShots ? 2 : (hasAbout ? 1 : 0));
    }
    onLightboxChanged: mediaLightboxChanged(lightbox)

    function reset() {
        section = 0;
        actionIndex = 0;
        shotIndex = 0;
        achievementIndex = 0;
        achievementFilter = "all";
        lightbox = false;
        achievementsOverlay = false;
        videoFullscreen = false;
        lightboxVideoPlayer = null;
        flick.contentY = 0;
        Qt.callLater(function() {
            page.requestAWNextForGame();
            page.requestRetroAchievementsForGame();
        });
    }

    function requestAWNextForGame(refresh) {
        if (!game || !awNextClient || (awRequestedGame === game && refresh !== true))
            return;
        awRequestedGame = game;
        awNextClient.requestGame(game, refresh === true);
    }


    function refreshAchievements() {
        if (hasAWNextMatch) {
            requestAWNextForGame(true);
        } else if (hasRAMatch && raGameIdForDetails > 0) {
            cheevosData.loadGameAchievements(raGameIdForDetails);
        } else {
            requestAWNextForGame(true);
            if (raRequestedGame !== game) {
                raRequestedGame = null;
                requestRetroAchievementsForGame();
            }
        }
        Sound.enter();
    }

    function raConsoleShortName() {
        if (!game)
            return "";
        var extra = game.extra || {};
        var override = extra["ra-console"] || extra["raConsole"] || extra["ra_console"];
        if (override)
            return String(override).toLowerCase();
        if (game.collections && game.collections.count > 0)
            return String(game.collections.get(0).shortName || "").toLowerCase();
        return "";
    }

    function isSwitchGame() {
        if (!game || !game.collections)
            return false;
        for (var i = 0; i < game.collections.count; i++) {
            var c = game.collections.get(i);
            var name = String(c.name || "").toLowerCase();
            var shortName = String(c.shortName || "").toLowerCase();
            if (name.indexOf("switch") >= 0 || shortName === "switch" || shortName === "nsw")
                return true;
        }
        return false;
    }

    function requestRetroAchievementsForGame() {
        if (!game || !cheevosData || !cheevosData.hasCredentials() || raRequestedGame === game)
            return;
        raRequestedGame = game;
        raLookupTitle = String(game.title || "");
        raGameIdForDetails = 0;
        raLookupError = "";

        var shortName = raConsoleShortName();
        var mappedConsole = cheevosData.consoleMappings[String(shortName).toLowerCase()] || 0;
        // An entry from an unsupported collection (notably Nintendo Switch)
        // can still be one of the games this RA account actually played. Load
        // recent activity first so lookupGame can perform its exact-title fast path.
        if (!mappedConsole && cheevosData.raRecentGames.count === 0) {
            waitingForRARecentGames = true;
            cheevosData.loadRecentGames();
            return;
        }
        waitingForRARecentGames = false;
        cheevosData.lookupGame(raLookupTitle, shortName);
        resolveRetroAchievementsLookup();
    }

    function resolveRetroAchievementsLookup() {
        if (!game || !cheevosData || raRequestedGame !== game || raLookupTitle !== String(game.title || "")
                || cheevosData.lookupInProgress)
            return;
        var foundId = Number(cheevosData.pendingGameID) || 0;
        if (foundId > 0 && foundId !== raGameIdForDetails) {
            raLookupError = "";
            raGameIdForDetails = foundId;
            cheevosData.loadGameAchievements(foundId);
        } else if (foundId === 0 && cheevosData.lookupStatusMsg) {
            raLookupError = isSwitchGame()
                ? "No matching RetroAchievements entry was found in your recent activity. Native Switch titles do not have a shared trophy API."
                : cheevosData.lookupStatusMsg;
        }
    }

    function openAchievementsOverlay() {
        if (achievementProvider === "" || achievementTotal <= 0) {
            Sound.edge();
            return;
        }
        achievementsOverlay = true;
        achievementFilter = "all";
        achievementIndex = 0;
        Sound.enter();
        Qt.callLater(function() {
            if (achievementsOverlay)
                achievementList.forceActiveFocus();
        });
    }

    function closeAchievementsOverlay() {
        if (!achievementsOverlay) return;
        achievementsOverlay = false;
        Sound.cancel();
        Qt.callLater(function() {
            if (!achievementsOverlay)
                page.forceActiveFocus();
        });
    }

    function cycleAchievementFilter(step) {
        var modes = ["all", "unlocked", "locked"];
        var at = modes.indexOf(achievementFilter);
        achievementFilter = modes[(at + modes.length + step) % modes.length];
        achievementIndex = 0;
        achievementList.currentIndex = 0;
        Sound.tick();
    }

    function moveAchievement(step) {
        if (visibleAchievements.length === 0)
            return false;
        var next = Math.max(0, Math.min(visibleAchievements.length - 1, achievementIndex + step));
        if (next === achievementIndex)
            return false;
        achievementIndex = next;
        achievementList.currentIndex = next;
        achievementList.positionViewAtIndex(next, ListView.Contain);
        return true;
    }

    function sectionTop(which) {
        if (which === 1)
            return body.y + about.y - page.ledge;
        if (which === 2)
            return body.y + shots.y - page.ledge;
        if (which === 3)
            return body.y + trophies.y - page.ledge;
        return 0;
    }

    function maxScroll() {
        return Math.max(0, flick.contentHeight - flick.height);
    }

    function scrollTo(y) {
        flick.contentY = Math.max(0, Math.min(y, maxScroll()));
    }

    function goTo(which) {
        section = which;
        scrollTo(sectionTop(which));
    }

    // Both return what moved: "section", "scroll" or "" — the sound follows it.
    function stepDown() {
        if (section === 0) {
            if (hasAbout) { goTo(1); return "section"; }
            if (hasShots) { goTo(2); return "section"; }
            if (hasAchievements) { goTo(3); return "section"; }
            return "";
        }
        if (section === 1) {
            var aboutBottom = body.y + about.y + about.height + Theme.dp(40);
            var viewBottom = flick.contentY + flick.height - hintBar.height;
            if (aboutBottom > viewBottom + 1) {
                scrollTo(Math.min(flick.contentY + Theme.dp(320), aboutBottom - flick.height + hintBar.height));
                return "scroll";
            }
            if (hasShots) { goTo(2); return "section"; }
            if (hasAchievements) { goTo(3); return "section"; }
        }
        if (section === 2) {
            if (hasAchievements) { goTo(3); return "section"; }
        }
        return "";
    }

    function stepUp() {
        if (section === 3) {
            goTo(hasShots ? 2 : (hasAbout ? 1 : 0));
            return "section";
        }
        if (section === 2) {
            goTo(hasAbout ? 1 : 0);
            return "section";
        }
        if (section === 0 && actionIndex === 0 && videoSource !== "" && Theme.detailTrailer) {
            previewFullscreenRequested();
            return "fullscreen";
        }
        if (section === 1) {
            if (flick.contentY > sectionTop(1) + 1) {
                scrollTo(Math.max(sectionTop(1), flick.contentY - Theme.dp(320)));
                return "scroll";
            }
            goTo(0);
            return "section";
        }
        return "";
    }

    function stepSound(moved) {
        if (moved === "section") Sound.panel();
        else if (moved === "scroll" || moved === "item") Sound.tick();
        else if (moved === "fullscreen") Sound.enter();
        else Sound.edge();
    }

    function seekLightboxVideo(deltaMs) {
        if (!VideoControls.canSeek(lightboxVideoPlayer)) {
            Sound.edge();
            return;
        }
        lightboxVideoPlayer.seek(VideoControls.seekTarget(lightboxVideoPlayer.position,
                                                          lightboxVideoPlayer.duration, deltaMs));
        Sound.tick();
    }

    function toggleFavourite() {
        game.favorite = !game.favorite;
        Sound.favourite(game.favorite);
    }

    function stepShot(step) {
        var next = Math.max(0, Math.min(mediaItems.length - 1, shotIndex + step));
        next === shotIndex ? Sound.edge() : Sound.tick();
        shotIndex = next;
        if (lightbox)
            videoFullscreen = next >= 0 && next < mediaItems.length && mediaItems[next].kind === "video";
    }

    Flickable {
        id: flick

        anchors.fill: parent
        contentWidth: width
        contentHeight: content.height
        interactive: false
        // The default overshoot fixup fights the contentY Behavior.
        boundsBehavior: Flickable.StopAtBounds

        Behavior on contentY {
            NumberAnimation { duration: Theme.durView; easing.type: Theme.easeSoft }
        }

        Item {
            id: content

            width: flick.width
            height: body.y + body.height + hintBar.height + Theme.dp(50)

            Item {
                id: heroContent

                anchors.left: parent.left
                anchors.leftMargin: page.sideMargin
                y: page.heroHeight - Theme.dp(52) - height
                width: Theme.dp(1000)
                height: actions.y + actions.height
                // Leaves with the hero rather than lingering over the collapsed art.
                opacity: Math.max(0, 1 - flick.contentY / Theme.dp(300))

                Row {
                    id: chips
                    spacing: Theme.dp(14)

                    Rectangle {
                        visible: page.game !== null && page.game.collections.count > 0
                        height: Theme.dp(41)
                        width: platformIcon.width + Theme.dp(36)
                        radius: height / 2
                        color: Qt.rgba(1, 1, 1, 0.10)
                        border.width: 1
                        border.color: Theme.surfaceBorder

                        PlatformIcon {
                            id: platformIcon
                            anchors.centerIn: parent
                            game: page.game
                            size: Theme.dp(24)
                            labelSize: Theme.dp(20)
                        }
                    }

                    Repeater {
                        model: page.game
                            ? page.game.genreList.slice(0, 3).concat(
                                  page.game.players > 1 ? [ page.game.players + " players" ] : [])
                            : []

                        Rectangle {
                            height: Theme.dp(41)
                            width: chipText.width + Theme.dp(40)
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.10)
                            border.width: 1
                            border.color: Theme.surfaceBorder

                            Text {
                                id: chipText
                                anchors.centerIn: parent
                                text: modelData
                                color: Theme.text
                                font.family: Theme.sans
                                font.weight: Font.Medium
                                font.pixelSize: Theme.dp(20)
                            }
                        }
                    }
                }

                HeroLogo {
                    id: heroLogo
                    anchors.top: chips.bottom
                    anchors.topMargin: Theme.dp(24)
                    game: page.game
                    logoWidth: Theme.dp(460)
                    logoHeight: Theme.dp(160)
                    titleWidth: parent.width
                }

                Row {
                    id: actions
                    anchors.top: heroLogo.bottom
                    anchors.topMargin: Theme.dp(34)
                    // Clears the focused pill's ring, which reaches 20 past its edge.
                    spacing: Theme.dp(36)

                    readonly property bool active: page.section === 0 && !page.lightbox

                    PillButton {
                        label: page.game && page.game.playTime > 0 ? "Continue" : "Play"
                        focused: actions.active && page.actionIndex === 0
                        dimmed: actions.active && page.actionIndex !== 0
                    }

                    Rectangle {
                        id: heart

                        readonly property bool focused: actions.active && page.actionIndex === 1

                        width: Theme.dp(78)
                        height: Theme.dp(78)
                        radius: width / 2
                        color: Theme.surface
                        border.width: Math.max(1, Theme.dp(2))
                        border.color: Theme.surfaceBorder
                        opacity: actions.active && !focused ? 0.5 : 1.0
                        scale: focused ? 1.06 : 1.0

                        Behavior on opacity {
                            NumberAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft }
                        }
                        Behavior on scale {
                            SpringBehavior { quick: true }
                        }

                        Loader {
                            anchors.fill: parent
                            active: heart.focused
                            sourceComponent: FocusRing {
                                cornerRadius: heart.radius
                                gapWidth: Theme.dp(6)
                                active: heart.focused
                            }
                        }

                        Canvas {
                            anchors.centerIn: parent
                            width: Theme.dp(28)
                            height: Theme.dp(28)

                            readonly property bool filled: page.game ? page.game.favorite : false
                            onFilledChanged: requestPaint()

                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.reset();
                                var s = width / 24;
                                ctx.strokeStyle = "#f2f3f5";
                                ctx.fillStyle = "#f2f3f5";
                                ctx.lineWidth = 2 * s;
                                ctx.lineJoin = "round";
                                ctx.beginPath();
                                ctx.moveTo(12 * s, 20 * s);
                                ctx.bezierCurveTo(12 * s, 20 * s, 4.5 * s, 15.3 * s, 4.5 * s, 10.4 * s);
                                ctx.bezierCurveTo(4.5 * s, 7.2 * s, 9.2 * s, 5.4 * s, 12 * s, 7.6 * s);
                                ctx.bezierCurveTo(14.8 * s, 5.4 * s, 19.5 * s, 7.2 * s, 19.5 * s, 10.4 * s);
                                ctx.bezierCurveTo(19.5 * s, 15.3 * s, 12 * s, 20 * s, 12 * s, 20 * s);
                                ctx.closePath();
                                if (filled)
                                    ctx.fill();
                                else
                                    ctx.stroke();
                            }
                        }
                    }
                }
            }

            Column {
                id: body

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: page.sideMargin
                anchors.rightMargin: page.sideMargin
                y: page.heroHeight + Theme.dp(44)
                spacing: Theme.dp(48)

                StatRow {
                    spacing: Theme.dp(74)
                    game: page.game
                }

                Item {
                    id: about

                    width: parent.width
                    height: Math.max(aboutText.height, factsColumn.height)
                    visible: page.hasAbout

                    readonly property bool focused: page.section === 1 && !page.lightbox

                    Column {
                        id: aboutText
                        width: Theme.dp(1080)
                        spacing: Theme.dp(16)
                        visible: page.description !== ""

                        CapsLabel {
                            text: "ABOUT"
                            tracking: 0.11
                            color: about.focused ? Theme.textSecondary : Theme.textMuted
                        }

                        Text {
                            width: parent.width
                            text: page.description
                            color: about.focused ? Theme.text : Theme.textSecondary
                            font.family: Theme.sans
                            font.pixelSize: Theme.dp(24)
                            lineHeight: 1.5
                            wrapMode: Text.WordWrap

                            Behavior on color {
                                ColorAnimation { duration: Theme.durBase; easing.type: Theme.easeSoft }
                            }
                        }
                    }

                    Column {
                        id: factsColumn
                        anchors.right: parent.right
                        width: Theme.dp(520)
                        spacing: Theme.dp(28)

                        Repeater {
                            model: page.facts

                            Column {
                                width: factsColumn.width
                                spacing: Theme.dp(8)

                                CapsLabel {
                                    text: modelData.label
                                    tracking: 0.11
                                }
                                Text {
                                    width: parent.width
                                    text: modelData.value
                                    color: Theme.text
                                    font.family: Theme.sans
                                    font.weight: Font.DemiBold
                                    font.pixelSize: Theme.dp(26)
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }

                Column {
                    id: shots

                    width: parent.width
                    spacing: Theme.dp(18)
                    visible: page.hasShots

                    readonly property bool focused: page.section === 2 && !page.lightbox
                    readonly property real shotWidth: Theme.dp(336)
                    readonly property real shotHeight: Theme.dp(189)

                    CapsLabel {
                        text: "SCREENSHOTS"
                        tracking: 0.11
                        color: shots.focused ? Theme.textSecondary : Theme.textMuted
                    }

                    ListView {
                        id: shotStrip

                        // Room for the focus ring's halo inside the clip on every side.
                        readonly property real inset: Theme.dp(24)

                        x: -inset
                        width: parent.width + page.sideMargin + inset
                        height: shots.shotHeight + inset * 2
                        leftMargin: inset
                        orientation: ListView.Horizontal
                        spacing: Theme.dp(20)
                        model: page.mediaItems
                        interactive: false
                        clip: true
                        currentIndex: page.shotIndex
                        boundsBehavior: Flickable.StopAtBounds
                        highlightFollowsCurrentItem: false

                        onCurrentIndexChanged: slide()
                        onWidthChanged: slide()

                        function slide() {
                            var pitch = shots.shotWidth + spacing;
                            var target = currentIndex * pitch - (width - page.sideMargin) * 0.5 + shots.shotWidth * 0.5;
                            contentX = Math.max(-inset, Math.min(target, Math.max(-inset, contentWidth - width + inset)));
                        }

                        Behavior on contentX { SpringBehavior { } }

                        delegate: Item {
                            width: shots.shotWidth
                            height: shotStrip.height

                            readonly property bool current: index === page.shotIndex && shots.focused

                            Rectangle {
                                id: shotCard
                                width: shots.shotWidth
                                height: shots.shotHeight
                                anchors.verticalCenter: parent.verticalCenter
                                radius: Theme.dp(10)
                                color: Theme.cardBase
                                clip: true
                                opacity: shots.focused && !current ? 0.6 : 1.0
                                scale: current ? 1.03 : 1.0

                                Behavior on opacity {
                                    NumberAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft }
                                }
                                Behavior on scale {
                                    SpringBehavior { quick: true }
                                }

                                Image {
                                    anchors.fill: parent
                                    source: modelData.kind === "image" ? modelData.source : (page.game && page.game.assets ? (page.game.assets.background || page.game.assets.banner || page.game.assets.screenshot) : "")
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    mipmap: true
                                }

                                Rectangle {
                                    visible: modelData.kind === "video"
                                    anchors.left: parent.left
                                    anchors.bottom: parent.bottom
                                    anchors.margins: Theme.dp(12)
                                    width: Theme.dp(92)
                                    height: Theme.dp(30)
                                    radius: height / 2
                                    color: Qt.rgba(0.02, 0.03, 0.04, 0.78)
                                    border.width: 1
                                    border.color: Theme.accent
                                    Text {
                                        anchors.centerIn: parent
                                        text: "▶  VIDEO"
                                        color: Theme.accent
                                        font.family: Theme.sans
                                        font.weight: Font.Bold
                                        font.pixelSize: Theme.dp(11)
                                    }
                                }
                            }

                            Loader {
                                anchors.fill: shotCard
                                active: current
                                sourceComponent: FocusRing {
                                    cornerRadius: shotCard.radius
                                    gapWidth: Theme.dp(4)
                                    active: current
                                }
                            }
                        }
                    }
                }

                Column {
                    id: trophies

                    width: parent.width
                    spacing: Theme.dp(16)
                    visible: page.hasAchievements
                    readonly property bool focused: page.section === 3 && !page.lightbox

                    Rectangle {
                        id: achievementSummary
                        width: parent.width
                        height: Theme.dp(310)
                        radius: Theme.dp(22)
                        color: trophies.focused ? Qt.rgba(0.045, 0.095, 0.145, 0.97) : Theme.glassSurface
                        border.width: trophies.focused ? Theme.dp(2) : 1
                        border.color: trophies.focused ? Theme.accentLine : Theme.surfaceBorder

                        Behavior on border.color { ColorAnimation { duration: Theme.durBase; easing.type: Theme.easeSoft } }

                        MouseArea {
                            anchors.fill: parent
                            enabled: page.achievementProvider !== ""
                            onClicked: page.openAchievementsOverlay()
                        }

                        Row {
                            anchors.fill: parent
                            anchors.margins: Theme.dp(28)
                            spacing: Theme.dp(28)

                            Item {
                                width: Theme.dp(220)
                                height: parent.height

                                Canvas {
                                    anchors.centerIn: parent
                                    width: Theme.dp(178)
                                    height: Theme.dp(178)
                                    property real value: page.achievementPercent
                                    onValueChanged: requestPaint()
                                    onPaint: {
                                        var ctx = getContext("2d");
                                        ctx.reset();
                                        var cx = width / 2;
                                        var cy = height / 2;
                                        var radius = Math.min(width, height) * 0.41;
                                        ctx.lineWidth = Theme.dp(10);
                                        ctx.lineCap = "round";
                                        ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.11);
                                        ctx.beginPath();
                                        ctx.arc(cx, cy, radius, 0, Math.PI * 2, false);
                                        ctx.stroke();
                                        if (value > 0) {
                                            ctx.strokeStyle = Theme.accent;
                                            ctx.shadowColor = Theme.accentHalo;
                                            ctx.shadowBlur = Theme.dp(14);
                                            ctx.beginPath();
                                            ctx.arc(cx, cy, radius, -Math.PI / 2,
                                                    -Math.PI / 2 + Math.PI * 2 * value / 100, false);
                                            ctx.stroke();
                                        }
                                    }
                                }

                                Column {
                                    anchors.centerIn: parent
                                    spacing: Theme.dp(2)
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: page.achievementPercent + "%"
                                        color: Theme.text
                                        font.family: Theme.sans
                                        font.pixelSize: Theme.dp(42)
                                        font.weight: Font.Bold
                                    }
                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: "COMPLETE"
                                        color: Theme.textMuted
                                        font.family: Theme.sans
                                        font.pixelSize: Theme.dp(11)
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: Theme.dp(0.8)
                                    }
                                }
                            }

                            Column {
                                width: parent.width - Theme.dp(248)
                                spacing: Theme.dp(13)

                                Row {
                                    width: parent.width
                                    spacing: Theme.dp(12)
                                    CapsLabel { text: "ACHIEVEMENTS"; color: trophies.focused ? Theme.text : Theme.textMuted; tracking: 0.12 }
                                    Rectangle {
                                        height: Theme.dp(28)
                                        width: sourceText.implicitWidth + Theme.dp(20)
                                        radius: height / 2
                                        color: Theme.accentWash
                                        border.width: 1
                                        border.color: Theme.accentLine
                                        visible: page.achievementProvider !== ""
                                        Text {
                                            id: sourceText
                                            anchors.centerIn: parent
                                            text: page.achievementSourceLabel
                                            color: Theme.accent
                                            font.family: Theme.sans
                                            font.pixelSize: Theme.dp(11)
                                            font.weight: Font.Bold
                                            font.letterSpacing: Theme.dp(0.5)
                                        }
                                    }
                                }

                                Row {
                                    spacing: Theme.dp(30)
                                    Text { text: page.achievementUnlocked + " UNLOCKED"; color: Theme.accent; font.family: Theme.sans; font.pixelSize: Theme.dp(19); font.weight: Font.DemiBold }
                                    Text { text: Math.max(0, page.achievementTotal - page.achievementUnlocked) + " REMAINING"; color: Theme.textSecondary; font.family: Theme.sans; font.pixelSize: Theme.dp(19); font.weight: Font.DemiBold }
                                }

                                Text {
                                    text: page.achievementUnlocked > 0 ? "YOUR RAREST UNLOCKS" : "A FEW TO CHASE NEXT"
                                    color: Theme.textMuted
                                    font.family: Theme.sans
                                    font.pixelSize: Theme.dp(11)
                                    font.weight: Font.Bold
                                    font.letterSpacing: Theme.dp(1.0)
                                }

                                Row {
                                    width: parent.width
                                    height: Theme.dp(122)
                                    spacing: Theme.dp(10)

                                    Repeater {
                                        model: page.featuredAchievements
                                        delegate: Rectangle {
                                            width: Math.max(Theme.dp(110), (parent.width - Theme.dp(40)) / 5)
                                            height: parent.height
                                            radius: Theme.dp(14)
                                            color: Qt.rgba(1,1,1, modelData.unlocked ? 0.075 : 0.035)
                                            border.width: 1
                                            border.color: modelData.unlocked ? Theme.accentLine : Theme.surfaceBorder

                                            Column {
                                                anchors.fill: parent
                                                anchors.margins: Theme.dp(10)
                                                spacing: Theme.dp(7)
                                                Image {
                                                    width: Theme.dp(48)
                                                    height: Theme.dp(48)
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    source: modelData.icon || modelData.iconLocked || ""
                                                    fillMode: Image.PreserveAspectFit
                                                    asynchronous: true
                                                    opacity: modelData.unlocked ? 1.0 : 0.52
                                                }
                                                Text {
                                                    width: parent.width
                                                    text: modelData.hidden && !modelData.unlocked ? "Hidden achievement" : (modelData.name || "Achievement")
                                                    color: modelData.unlocked ? Theme.text : Theme.textSecondary
                                                    font.family: Theme.sans
                                                    font.pixelSize: Theme.dp(12)
                                                    font.weight: Font.DemiBold
                                                    maximumLineCount: 2
                                                    wrapMode: Text.WordWrap
                                                    elide: Text.ElideRight
                                                    horizontalAlignment: Text.AlignHCenter
                                                }
                                                Text {
                                                    width: parent.width
                                                    text: modelData.unlocked ? (AWNext.rarityLabel(modelData) || "UNLOCKED") : "LOCKED"
                                                    color: modelData.unlocked ? Theme.accent : Theme.textMuted
                                                    font.family: Theme.sans
                                                    font.pixelSize: Theme.dp(10)
                                                    horizontalAlignment: Text.AlignHCenter
                                                }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    width: parent.width
                                    text: page.achievementProvider !== "" ? "Press A anywhere on this panel to open the full trophy list." : page.achievementStatus
                                    color: Theme.textSecondary
                                    font.family: Theme.sans
                                    font.pixelSize: Theme.dp(14)
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        Loader {
                            anchors.fill: parent
                            active: trophies.focused && page.achievementProvider !== ""
                            sourceComponent: FocusRing { cornerRadius: achievementSummary.radius; active: trophies.focused }
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: Theme.dp(90)
                        radius: Theme.dp(16)
                        color: Theme.glassSurface
                        border.width: 1
                        border.color: Theme.surfaceBorder
                        visible: page.achievementProvider === ""
                        Text {
                            anchors.centerIn: parent
                            width: parent.width - Theme.dp(40)
                            text: page.achievementStatus
                            color: Theme.textSecondary
                            font.family: Theme.sans
                            font.pixelSize: Theme.dp(16)
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                        }
                    }
                }

            }
        }
    }

    // Scrolled content runs out under the hint bar rather than into it.
    Rectangle {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: hintBar.height + Theme.dp(70)
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.055, 0.059, 0.075, 0.0) }
            GradientStop { position: 0.45; color: Qt.rgba(0.055, 0.059, 0.075, 0.92) }
            GradientStop { position: 1.0; color: Theme.ground }
        }
    }

    HintBar {
        id: hintBar

        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        sideMargin: page.sideMargin
        showClock: true
        hints: page.hints
    }

    FocusScope {
        id: achievementOverlay
        anchors.fill: parent
        z: 1500
        // Fades in/out over its content rise; stays mounted while animating out.
        visible: opacity > 0.01
        focus: page.achievementsOverlay
        opacity: page.achievementsOverlay ? 1.0 : 0.0

        Behavior on opacity {
            NumberAnimation { duration: Theme.durView; easing.type: Theme.easeSoft }
        }

        Rectangle { anchors.fill: parent; color: Qt.rgba(0.018, 0.035, 0.06, 0.985) }

        Column {
            id: overlayColumn
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(82)
            anchors.rightMargin: Theme.dp(82)
            anchors.topMargin: Theme.dp(52)
            anchors.bottomMargin: Theme.dp(78)
            spacing: Theme.dp(22)
            // Rise-in: the content settles up on the shared spring while the
            // backdrop fades. Translate, not y — anchors own the position.
            opacity: page.achievementsOverlay ? 1.0 : 0.0
            transform: Translate {
                y: page.achievementsOverlay ? 0 : Theme.dp(28)
                Behavior on y { SpringBehavior { } }
            }

            Behavior on opacity {
                NumberAnimation { duration: Theme.durQuick; easing.type: Theme.easeSoft }
            }

            Row {
                id: achievementHeaderRow
                width: parent.width
                spacing: Theme.dp(20)
                Column {
                    width: parent.width - Theme.dp(360)
                    spacing: Theme.dp(6)
                    CapsLabel { text: "TROPHY CONSTELLATION"; color: Theme.accent; tracking: 0.14 }
                    Text { width: parent.width; text: "Achievements"; color: Theme.text; font.family: Theme.sans; font.weight: Font.Bold; font.pixelSize: Theme.dp(44) }
                    Text { width: parent.width; text: page.game ? page.game.title : ""; color: Theme.textSecondary; font.family: Theme.sans; font.pixelSize: Theme.dp(16); elide: Text.ElideRight }
                }
                Row {
                    spacing: Theme.dp(12)
                    Rectangle { width: Theme.dp(116); height: Theme.dp(74); radius: Theme.dp(14); color: Theme.glassSurface; border.width: 1; border.color: Theme.surfaceBorder
                        Column { anchors.centerIn: parent; spacing: Theme.dp(2); Text { anchors.horizontalCenter: parent.horizontalCenter; text: page.achievementPercent + "%"; color: Theme.accent; font.family: Theme.sans; font.pixelSize: Theme.dp(26); font.weight: Font.Bold } Text { anchors.horizontalCenter: parent.horizontalCenter; text: "COMPLETE"; color: Theme.textMuted; font.family: Theme.sans; font.pixelSize: Theme.dp(10); font.weight: Font.Bold } }
                    }
                    Rectangle { width: Theme.dp(116); height: Theme.dp(74); radius: Theme.dp(14); color: Theme.glassSurface; border.width: 1; border.color: Theme.surfaceBorder
                        Column { anchors.centerIn: parent; spacing: Theme.dp(2); Text { anchors.horizontalCenter: parent.horizontalCenter; text: page.achievementUnlocked; color: Theme.text; font.family: Theme.sans; font.pixelSize: Theme.dp(26); font.weight: Font.Bold } Text { anchors.horizontalCenter: parent.horizontalCenter; text: "UNLOCKED"; color: Theme.textMuted; font.family: Theme.sans; font.pixelSize: Theme.dp(10); font.weight: Font.Bold } }
                    }
                }
            }

            Row {
                id: achievementFilterRow
                width: parent.width
                height: Theme.dp(44)
                spacing: Theme.dp(10)
                Repeater {
                    model: [ { key: "all", label: "ALL" }, { key: "unlocked", label: "UNLOCKED" }, { key: "locked", label: "LOCKED" } ]
                    delegate: Rectangle {
                        width: Theme.dp(122); height: Theme.dp(40); radius: Theme.dp(20)
                        color: page.achievementFilter === modelData.key ? Theme.accentWash : Theme.glassSurface
                        border.width: 1; border.color: page.achievementFilter === modelData.key ? Theme.accentLine : Theme.surfaceBorder
                        Text { anchors.centerIn: parent; text: modelData.label; color: page.achievementFilter === modelData.key ? Theme.accent : Theme.textSecondary; font.family: Theme.sans; font.pixelSize: Theme.dp(11); font.weight: Font.Bold; font.letterSpacing: Theme.dp(0.7) }
                    }
                }
                Item { width: Math.max(0, parent.width - Theme.dp(400)); height: 1 }
                Text { anchors.verticalCenter: parent.verticalCenter; text: page.visibleAchievements.length + " shown  ·  " + page.achievementTotal + " total  ·  " + page.achievementSourceLabel; color: Theme.textMuted; font.family: Theme.sans; font.pixelSize: Theme.dp(12); elide: Text.ElideRight }
            }

            ListView {
                id: achievementList
                width: parent.width
                height: Math.max(0, parent.height - achievementHeaderRow.implicitHeight - achievementFilterRow.height - parent.spacing * 2)
                model: page.visibleAchievements
                focus: page.achievementsOverlay
                interactive: true
                clip: true
                spacing: Theme.dp(9)
                currentIndex: page.achievementIndex
                boundsBehavior: Flickable.StopAtBounds
                highlightFollowsCurrentItem: false
                // The overlay may be instantiated before its parent has a final
                // size. Never pass a negative initial cache buffer to Qt 5.15.
                cacheBuffer: Math.max(0, height * 2)

                onCurrentIndexChanged: page.achievementIndex = currentIndex

                delegate: Item {
                    width: achievementList.width
                    height: Theme.dp(108)
                    readonly property bool selected: index === page.achievementIndex

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.dp(16)
                        color: parent.selected ? Theme.accentWash : Theme.glassSurface
                        border.width: parent.selected ? Theme.dp(2) : 1
                        border.color: parent.selected ? Theme.accentLine : Theme.surfaceBorder
                    }

                    Rectangle {
                        x: Theme.dp(16); anchors.verticalCenter: parent.verticalCenter
                        width: Theme.dp(78); height: Theme.dp(78); radius: Theme.dp(13)
                        color: Qt.rgba(1,1,1, modelData.unlocked ? 0.09 : 0.035)
                        border.width: 1; border.color: modelData.unlocked ? Theme.accentLine : Theme.surfaceBorder
                        Image { anchors.fill: parent; anchors.margins: Theme.dp(7); source: modelData.unlocked ? (modelData.icon || modelData.iconLocked || "") : (modelData.iconLocked || modelData.icon || ""); fillMode: Image.PreserveAspectFit; asynchronous: true; opacity: modelData.unlocked ? 1.0 : 0.52 }
                        Text { anchors.centerIn: parent; visible: modelData.icon === "" && modelData.iconLocked === ""; text: "◇"; color: Theme.textMuted; font.pixelSize: Theme.dp(32) }
                    }

                    Column {
                        x: Theme.dp(118); anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - Theme.dp(430); spacing: Theme.dp(5)
                        Text { width: parent.width; text: modelData.hidden && !modelData.unlocked ? "Hidden achievement" : (modelData.name || "Achievement"); color: modelData.unlocked ? Theme.text : Theme.textSecondary; font.family: Theme.sans; font.pixelSize: Theme.dp(20); font.weight: Font.DemiBold; elide: Text.ElideRight }
                        Text { width: parent.width; text: modelData.hidden && !modelData.unlocked ? "Unlock this achievement to reveal its details." : (modelData.description || ""); color: Theme.textMuted; font.family: Theme.sans; font.pixelSize: Theme.dp(14); maximumLineCount: 2; wrapMode: Text.WordWrap; elide: Text.ElideRight }
                    }

                    Column {
                        anchors.right: parent.right; anchors.rightMargin: Theme.dp(22); anchors.verticalCenter: parent.verticalCenter
                        width: Theme.dp(250); spacing: Theme.dp(5)
                        Text { width: parent.width; text: modelData.unlocked ? "UNLOCKED" : "LOCKED"; color: modelData.unlocked ? Theme.accent : Theme.textMuted; font.family: Theme.sans; font.pixelSize: Theme.dp(12); font.weight: Font.Bold; horizontalAlignment: Text.AlignRight }
                        Text { width: parent.width; text: AWNext.rarityLabel(modelData) || AWNext.progressLabel(modelData) || (modelData.points ? modelData.points + " points" : ""); color: Theme.textSecondary; font.family: Theme.sans; font.pixelSize: Theme.dp(14); horizontalAlignment: Text.AlignRight; elide: Text.ElideRight }
                        Text { width: parent.width; text: modelData.unlockedAt ? AWNext.unlockDate(modelData.unlockedAt) : (modelData.points ? modelData.points + " points" : ""); color: Theme.textMuted; font.family: Theme.sans; font.pixelSize: Theme.dp(12); horizontalAlignment: Text.AlignRight }
                    }
                }

                Keys.onPressed: {
                    if (event.isAutoRepeat && !(event.key === Qt.Key_Up || event.key === Qt.Key_Down || event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown)) return;
                    if (api.keys.isCancel(event)) { event.accepted = true; page.closeAchievementsOverlay(); return; }
                    if (api.keys.isFilters(event)) { event.accepted = true; page.cycleAchievementFilter(1); return; }
                    if (event.key === Qt.Key_Down) { event.accepted = true; if (currentIndex < count - 1) { currentIndex += 1; positionViewAtIndex(currentIndex, ListView.Contain); Sound.tick(); } else Sound.edge(); return; }
                    if (event.key === Qt.Key_Up) { event.accepted = true; if (currentIndex > 0) { currentIndex -= 1; positionViewAtIndex(currentIndex, ListView.Contain); Sound.tick(); } else Sound.edge(); return; }
                    if (event.key === Qt.Key_PageDown || api.keys.isPageDown(event)) { event.accepted = true; currentIndex = Math.min(count - 1, currentIndex + 6); positionViewAtIndex(currentIndex, ListView.Contain); Sound.tick(); return; }
                    if (event.key === Qt.Key_PageUp || api.keys.isPageUp(event)) { event.accepted = true; currentIndex = Math.max(0, currentIndex - 6); positionViewAtIndex(currentIndex, ListView.Contain); Sound.tick(); return; }
                }
            }
        }

        HintBar { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; hints: [ { glyph: "dpad", label: "Browse" }, { glyph: "Y", label: "Filter" }, { glyph: "B", label: "Close" } ] }
    }

    Rectangle {
        id: lightboxView

        anchors.fill: parent
        color: Qt.rgba(0.02, 0.02, 0.03, 0.94)
        opacity: page.lightbox ? 1.0 : 0.0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation { duration: Theme.durBase; easing.type: Theme.easeSoft }
        }

        Item {
            id: lightStage

            anchors.fill: parent
            anchors.margins: page.videoFullscreen ? 0 : Theme.dp(48)
            anchors.bottomMargin: page.videoFullscreen ? 0 : Theme.dp(96)
            clip: true
            scale: page.lightbox ? 1.0 : 0.96

            readonly property real pitch: width + Theme.dp(64)

            Behavior on scale {
                NumberAnimation { duration: Theme.durScene; easing.type: Theme.easeSoft }
            }

            Item {
                id: lightStrip

                width: parent.width
                height: parent.height
                x: -page.shotIndex * lightStage.pitch

                Behavior on x {
                    // Off while closed: opening lands on the shot, it does not slide to it.
                    enabled: page.lightbox
                    NumberAnimation { duration: Theme.durView; easing.type: Theme.easeSoft }
                }

                // Three slots keyed by residue, as the home logos are: the slot that
                // just left the screen picks up the shot two steps ahead.
                Repeater {
                    model: 3

                    Item {
                        readonly property int base: page.shotIndex - 1
                        readonly property int at: base + (((index - base) % 3) + 3) % 3
                        x: at * lightStage.pitch
                        width: lightStage.width
                        height: lightStage.height
                        opacity: at === page.shotIndex ? 1.0 : 0.4

                        Loader {
                            anchors.fill: parent
                            active: at >= 0 && at < page.mediaItems.length && page.mediaItems[at].kind === "video"
                            sourceComponent: Video {
                                id: mediaVideo
                                property bool armed: false
                                anchors.fill: parent
                                source: at >= 0 && at < page.mediaItems.length ? page.mediaItems[at].source : ""
                                fillMode: VideoOutput.PreserveAspectFit
                                audioRole: MediaPlayer.VideoRole
                                volume: Theme.trailerVolume
                                muted: false
                                autoPlay: page.lightbox && at === page.shotIndex
                                loops: 1
                                Component.onCompleted: {
                                    if (page.lightbox && at === page.shotIndex)
                                        page.lightboxVideoPlayer = mediaVideo;
                                }
                                onStatusChanged: {
                                    if (page.lightbox && at === page.shotIndex && (status === MediaPlayer.Loaded || status === MediaPlayer.Buffered))
                                        play();
                                }
                                Connections {
                                    target: page
                                    function onShotIndexChanged() {
                                        if (at === page.shotIndex && page.lightbox) {
                                            page.lightboxVideoPlayer = mediaVideo;
                                            play();
                                        } else {
                                            if (page.lightboxVideoPlayer === mediaVideo)
                                                page.lightboxVideoPlayer = null;
                                            stop();
                                        }
                                    }
                                    function onLightboxChanged() {
                                        if (page.lightbox && at === page.shotIndex) {
                                            page.lightboxVideoPlayer = mediaVideo;
                                            play();
                                        } else {
                                            if (page.lightboxVideoPlayer === mediaVideo)
                                                page.lightboxVideoPlayer = null;
                                            stop();
                                        }
                                    }
                                }
                            }
                        }

                        Image {
                            anchors.fill: parent
                            visible: at >= 0 && at < page.mediaItems.length && page.mediaItems[at].kind === "image"
                            source: at >= 0 && at < page.mediaItems.length && page.mediaItems[at].kind === "image" ? page.mediaItems[at].source : ""
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            mipmap: true
                        }

                        Behavior on opacity {
                            NumberAnimation { duration: Theme.durView; easing.type: Theme.easeSoft }
                        }
                    }
                }
            }
        }

        Text {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.dp(34)
            anchors.horizontalCenter: parent.horizontalCenter
            text: (page.shotIndex + 1) + " / " + page.mediaItems.length
            visible: !page.videoFullscreen
            color: Theme.textSecondary
            font.family: Theme.sans
            font.weight: Font.Medium
            font.pixelSize: Theme.dp(22)
        }
    }

    Connections {
        target: page.cheevosData
        ignoreUnknownSignals: true
        function onPendingGameIDChanged() { page.resolveRetroAchievementsLookup(); }
        function onLookupInProgressChanged() { page.resolveRetroAchievementsLookup(); }
        function onStatusTextChanged() {
            if (page.waitingForRARecentGames && page.cheevosData.statusText !== "Loading..."
                    && page.cheevosData.raRecentGames.count === 0) {
                page.waitingForRARecentGames = false;
                page.raLookupError = page.cheevosData.statusText || "No recently played RetroAchievements games were found.";
            }
        }
    }

    Connections {
        target: page.cheevosData ? page.cheevosData.raRecentGames : null
        ignoreUnknownSignals: true
        function onCountChanged() {
            if (page.waitingForRARecentGames && page.cheevosData.raRecentGames.count > 0) {
                page.waitingForRARecentGames = false;
                page.cheevosData.lookupGame(page.raLookupTitle, page.raConsoleShortName());
                page.resolveRetroAchievementsLookup();
            }
        }
    }

    Keys.onPressed: {
        if (event.isAutoRepeat && !(event.key === Qt.Key_Up || event.key === Qt.Key_Down
                                    || event.key === Qt.Key_Left || event.key === Qt.Key_Right))
            return;

        if (page.achievementsOverlay) {
            event.accepted = true;
            if (api.keys.isCancel(event))
                page.closeAchievementsOverlay();
            return;
        }

        if (page.lightbox) {
            event.accepted = true;
            if (api.keys.isCancel(event) || api.keys.isAccept(event)) {
                Sound.cancel();
                page.lightbox = false;
                page.videoFullscreen = false;
                page.lightboxVideoPlayer = null;
            } else if (page.videoFullscreen
                       && (event.key === Qt.Key_Left || event.key === Qt.Key_Right
                           || event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
                page.seekLightboxVideo((event.key === Qt.Key_Left || event.key === Qt.Key_Up) ? -5000 : 5000);
            } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                page.stepShot(event.key === Qt.Key_Left ? -1 : 1);
            }
            return;
        }

        if (api.keys.isAccept(event)) {
            event.accepted = true;
            if (!page.game)
                return;
            if (page.section === 2) {
                Sound.enter();
                page.videoFullscreen = page.shotIndex >= 0 && page.shotIndex < page.mediaItems.length
                                          && page.mediaItems[page.shotIndex].kind === "video";
                page.lightbox = true;
            } else if (page.section === 3) {
                page.openAchievementsOverlay();
            } else if (page.section === 0 && page.actionIndex === 1) {
                page.toggleFavourite();
            } else {
                page.launchRequested(page.game);
            }
            return;
        }
        if (api.keys.isFilters(event)) {
            event.accepted = true;
            if (page.game)
                page.toggleFavourite();
            return;
        }
        if (api.keys.isCancel(event)) {
            event.accepted = true;
            page.closeRequested();
            return;
        }
        if (event.key === Qt.Key_Down) {
            event.accepted = true;
            page.stepSound(page.stepDown());
            return;
        }
        if (event.key === Qt.Key_Up) {
            event.accepted = true;
            page.stepSound(page.stepUp());
            return;
        }
        if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
            event.accepted = true;
            var step = event.key === Qt.Key_Left ? -1 : 1;
            if (page.section === 0) {
                var next = Math.max(0, Math.min(1, page.actionIndex + step));
                next === page.actionIndex ? Sound.edge() : Sound.tick();
                page.actionIndex = next;
            } else if (page.section === 2) {
                page.stepShot(step);
            } else if (page.section === 3) {
                page.cycleAchievementFilter(step);
            } else {
                Sound.edge();
            }
            return;
        }
        // Menu key must reach Pegasus's own main menu.
        if (!api.keys.isMenu(event))
            event.accepted = true;
    }
}
