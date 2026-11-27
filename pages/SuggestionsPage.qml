import QtQuick 2.15
import QtMultimedia 5.15
import "../core"
import "../sound"
import "../ui"

FocusScope {
    id: page
    focus: true

    signal detailRequested(var game)
    signal chromeRequested()

    property bool recommendationOpen: false
    property var selectedRecommendation: null
    property var recommendationDetail: null
    property bool recommendationLoading: false
    property string recommendationError: ""
    property string recommendationTrailerSource: ""
    property string recommendationTrailerError: ""
    property bool recommendationTrailerLoading: false

    readonly property bool ownsBackdrop: false
    readonly property real backdropBlur: 22
    readonly property real chromeScrim: 0
    readonly property real scrimTop: 0.68
    readonly property real scrimMid: 0.82
    readonly property real scrimBottom: 0.96
    readonly property Item focusedArtItem: grid.focusedArtItem
    readonly property Item menuAnchor: refreshControl.activeFocus ? null : grid.focusedArtItem
    readonly property bool ownsAccept: refreshControl.activeFocus
    readonly property var recommendedGames: recommendationClient.recommendations || []
    readonly property int activeCount: recommendedGames && typeof recommendedGames.length === "number" ? recommendedGames.length : 0
    readonly property var currentGame: grid.currentIndex >= 0 && grid.currentIndex < activeCount
        ? (recommendedGames[grid.currentIndex] || null) : null

    readonly property var hints: recommendationOpen
        ? (recommendationOverlay.screenshotLightbox
            ? [ { glyph: "dpad", label: "Previous / next image" }, { glyph: "A", label: "Close image" }, { glyph: "B", label: "Close image" } ]
            : recommendationOverlay.section === 2
                ? [ { glyph: "A", label: "View screenshot" }, { glyph: "dpad", label: "Browse images" }, { glyph: "B", label: "Back" } ]
                : [ { glyph: "dpad", label: "Scroll sections" }, { glyph: "A", label: "Open Steam Store" }, { glyph: "B", label: "Back" } ])
        : refreshControl.activeFocus
        ? [ { glyph: "A", label: "Refresh 20 picks" }, { glyph: "B", label: "Back to games" }, { glyph: "dpad", label: "Navigate" } ]
        : [ { glyph: "A", label: activeCount > 0 ? "View game" : "Retry" },
            { glyph: "Y", label: "Refresh picks" }, { glyph: "LB RB", label: "Tabs" }, { glyph: "dpad", label: "Navigate" } ]

    readonly property real sideMargin: Theme.dp(80)
    readonly property real gridMargin: sideMargin - Theme.dp(14)
    readonly property real gap: Theme.dp(26)
    readonly property int columns: 5
    readonly property real cellWidth: Math.max(1, (width - 2 * gridMargin) / columns)

    function activeAt(index) {
        return index >= 0 && index < activeCount ? recommendedGames[index] : null;
    }

    function refreshPicks() {
        if (recommendationClient.loading) { Sound.edge(); return; }
        if (recommendationClient.refresh()) {
            grid.currentIndex = 0;
            grid.contentY = 0;
            Sound.collection();
        }
    }

    function leave() {
        recommendationOpen = false;
        recommendationDetail = null;
        recommendationLoading = false;
        recommendationTrailerSource = "";
        recommendationTrailerError = "";
        recommendationTrailerLoading = false;
    }

    function openRecommendation(item) {
        if (!item) return;
        selectedRecommendation = item;
        recommendationDetail = null;
        recommendationError = "";
        recommendationTrailerSource = "";
        recommendationTrailerError = "";
        recommendationTrailerLoading = false;
        recommendationLoading = true;
        recommendationOpen = true;
        Sound.enter();
        recommendationClient.requestDetails(item);
        Qt.callLater(function() { if (recommendationOpen) recommendationOverlay.forceActiveFocus(); });
    }

    // The shell routes a stray A/X on a Steam card here: the native Details
    // page cannot render catalog records, so open the Store overlay instead.
    function openRecommendationFromShell(item) {
        if (item && grid.activeFocus)
            openRecommendation(item);
        else
            Sound.edge();
    }

    function closeRecommendation() {
        if (!recommendationOpen) return;
        recommendationOpen = false;
        recommendationDetail = null;
        recommendationLoading = false;
        recommendationTrailerSource = "";
        recommendationTrailerError = "";
        recommendationTrailerLoading = false;
        Sound.cancel();
        Qt.callLater(function() { if (!recommendationOpen) grid.forceActiveFocus(); });
    }

    function openStore() {
        var item = recommendationDetail || selectedRecommendation;
        if (!item || !item.storeUrl) { Sound.edge(); return; }
        Qt.openUrlExternally(item.storeUrl);
        Sound.enter();
    }

    Component.onCompleted: {
        if (recommendedGames.length === 0 && !recommendationClient.loading)
            recommendationClient.load();
    }

    onActiveFocusChanged: {
        if (activeFocus) {
            recommendationClient.writeLog("suggestions_page_focused", {
                page: "suggestions", resultCount: recommendedGames.length,
                generation: recommendationClient.generation, loading: recommendationClient.loading
            }, "DEBUG");
            if (recommendedGames.length === 0 && !recommendationClient.loading)
                recommendationClient.load();
        }
    }

    Connections {
        target: recommendationClient
        function onDetailReady(item) {
            if (!page.recommendationOpen) return;
            page.recommendationDetail = item;
            page.recommendationLoading = false;
            page.recommendationError = item && item.id ? "" : "Full store details are unavailable; showing the available catalog information.";
            if (item && item.id) {
                page.recommendationTrailerLoading = true;
                recommendationClient.requestTrailer(item);
            } else {
                page.recommendationTrailerLoading = false;
            }
        }
        function onTrailerReady(appid, url, error) {
            if (!page.recommendationOpen || !page.selectedRecommendation) return;
            if (Number(page.selectedRecommendation.id) !== Number(appid)) return;
            page.recommendationTrailerSource = url || "";
            page.recommendationTrailerLoading = false;
            page.recommendationTrailerError = url ? "" : (error || "No playable Steam trailer is available for this game.");
        }
        function onRecommendationsChanged() {
            if (page.grid.currentIndex >= page.recommendedGames.length)
                page.grid.currentIndex = page.recommendedGames.length > 0 ? 0 : -1;
        }
    }

    StoreRecommendationsClient {
        id: recommendationClient
        pageContext: "suggestions"
    }

    Item {
        id: header
        z: 2
        anchors.top: parent.top
        anchors.topMargin: Theme.dp(34)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: page.sideMargin
        anchors.rightMargin: page.sideMargin
        height: Math.max(titleBlock.implicitHeight, refreshControl.height)

        Column {
            id: titleBlock
            anchors.left: parent.left
            anchors.right: refreshControl.left
            anchors.rightMargin: Theme.dp(32)
            spacing: Theme.dp(8)

            CapsLabel {
                text: "CURATED FROM YOUR LIBRARY"
                color: Theme.accent
                size: Theme.dp(13)
                tracking: 0.18
            }
            Text {
                text: "Suggestions"
                color: Theme.text
                font.family: Theme.sans
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(48)
            }
            Text {
                width: parent.width
                text: recommendationClient.loading
                    ? (recommendationClient.status || "Finding fresh Steam games that fit your taste…")
                    : (recommendationClient.status || "A fresh selection of games matched to the genres, studios and worlds in your library.")
                color: Theme.textSecondary
                font.family: Theme.sans
                font.pixelSize: Theme.dp(16)
                elide: Text.ElideRight
            }
        }

        FocusScope {
            id: refreshControl
            anchors.right: parent.right
            anchors.verticalCenter: titleBlock.verticalCenter
            width: refreshButton.width
            height: refreshButton.height
            focus: false

            PillButton {
                id: refreshButton
                label: recommendationClient.loading ? "Refreshing…" : "Refresh picks"
                icon: "refresh"
                ghost: true
                focused: refreshControl.activeFocus
                dimmed: recommendationClient.loading
            }
            MouseArea {
                anchors.fill: refreshButton
                enabled: !recommendationClient.loading
                onClicked: {
                    refreshControl.forceActiveFocus();
                    page.refreshPicks();
                }
            }
            Keys.onPressed: {
                if (event.isAutoRepeat) return;
                if (api.keys.isAccept(event)) {
                    event.accepted = true;
                    page.refreshPicks();
                } else if (api.keys.isCancel(event) || event.key === Qt.Key_Down
                           || event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                    event.accepted = true;
                    grid.forceActiveFocus();
                } else if (event.key === Qt.Key_Up) {
                    event.accepted = true;
                    page.chromeRequested();
                }
            }
        }
    }

    GridView {
        id: grid
        anchors.top: header.bottom
        anchors.topMargin: Theme.dp(34)
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: page.gridMargin
        anchors.rightMargin: page.gridMargin
        focus: true
        model: page.recommendedGames
        cellWidth: page.cellWidth
        cellHeight: Math.max(1, (page.cellWidth - page.gap) * 1.5 + page.gap)
        readonly property Item focusedArtItem: currentItem ? currentItem.artItem : null
        topMargin: Theme.dp(12)
        bottomMargin: Theme.dp(28)
        interactive: false
        keyNavigationEnabled: false
        clip: true

        // A refresh swaps the whole deck: dip and return so the new picks
        // arrive as one motion instead of a hard relayout flicker. The dip is
        // a transform, not y — anchors own the position.
        property real swapPhase: 0.0
        opacity: 0.35 + 0.65 * (1.0 - Math.min(1.0, swapPhase))
        transform: Translate { y: Theme.dp(14) * Math.min(1.0, grid.swapPhase) }

        Connections {
            target: recommendationClient
            function onRecommendationsChanged() {
                deckSwap.restart();
            }
        }

        SequentialAnimation {
            id: deckSwap
            running: false
            NumberAnimation { target: grid; property: "swapPhase"; to: 1.0; duration: Theme.durDismiss; easing.type: Theme.easeSoft }
            NumberAnimation { target: grid; property: "swapPhase"; to: 0.0; duration: Theme.durView; easing.type: Theme.easeSoft }
        }

        onCountChanged: {
            if (count > 0 && currentIndex < 0) currentIndex = 0;
            else if (count === 0) currentIndex = -1;
        }
        onModelChanged: {
            if (count > 0) currentIndex = 0;
        }

        function move(delta) {
            var next = Math.max(0, Math.min(count - 1, currentIndex + delta));
            if (next === currentIndex || count === 0) { Sound.edge(); return; }
            Sound.tick();
            // Snap the view first so the new row's geometry is real, then
            // animate the scroll back to it on the shared spring.
            var from = contentY;
            positionViewAtIndex(next, GridView.Contain);
            var to = contentY;
            if (Math.abs(to - from) >= 0.5) {
                contentY = from;
                rowScroller.from = from;
                rowScroller.to = to;
                rowScroller.start();
            }
            currentIndex = next;
        }

        SpringAnimation {
            id: rowScroller
            target: grid
            property: "contentY"
            mass: Theme.springSpec(false).mass
            spring: Theme.springSpec(false).spring
            damping: Theme.springSpec(false).damping
            epsilon: Theme.springSpec(false).epsilon
            maximumFlick: 4000
        }

        Keys.onDownPressed: { event.accepted = true; move(page.columns); }
        Keys.onUpPressed: {
            event.accepted = true;
            if (currentIndex >= page.columns) move(-page.columns);
            else refreshControl.forceActiveFocus();
        }
        Keys.onLeftPressed: { event.accepted = true; if (currentIndex > 0) move(-1); else Sound.edge(); }
        Keys.onRightPressed: { event.accepted = true; if (currentIndex < count - 1) move(1); else Sound.edge(); }
        Keys.onPressed: {
            if (event.isAutoRepeat) return;
            if (api.keys.isAccept(event)) {
                event.accepted = true;
                if (page.currentGame) page.openRecommendation(page.currentGame);
                else if (!recommendationClient.loading) recommendationClient.load();
                else Sound.edge();
            } else if (api.keys.isFilters(event)) {
                event.accepted = true;
                page.refreshPicks();
            }
        }

        delegate: Item {
            width: grid.cellWidth
            height: grid.cellHeight
            readonly property bool selected: GridView.isCurrentItem
            readonly property Item artItem: recommendationCard

            RecommendationCard {
                id: recommendationCard
                anchors.centerIn: parent
                width: Math.max(1, grid.cellWidth - page.gap)
                height: Math.max(1, (grid.cellWidth - page.gap) * 1.5)
                recommendation: page.activeAt(index)
                selected: parent.selected
            }
        }
    }

    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.dp(100), Theme.dp(760))
        spacing: Theme.dp(12)
        visible: page.activeCount === 0 && !recommendationClient.loading
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "No recommendations available right now."
            color: Theme.text
            font.family: Theme.sans
            font.weight: Font.DemiBold
            font.pixelSize: Theme.dp(28)
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: (recommendationClient.status || "Orbit could not find recommendations right now.") + " Press A to retry, or use Refresh picks."
            color: Theme.textSecondary
            font.family: Theme.sans
            font.pixelSize: Theme.dp(17)
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: recommendationClient.loading && page.recommendedGames.length === 0
        color: Qt.rgba(0.02, 0.04, 0.07, 0.72)
        Column {
            anchors.centerIn: parent
            spacing: Theme.dp(12)
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "CURATING YOUR ORBIT"
                color: Theme.accent
                font.family: Theme.sans
                font.weight: Font.Bold
                font.pixelSize: Theme.dp(20)
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: recommendationClient.status
                color: Theme.textSecondary
                font.family: Theme.sans
                font.pixelSize: Theme.dp(14)
            }
        }
    }

    StoreRecommendationDetails {
        id: recommendationOverlay
        anchors.fill: parent
        z: 50
        visible: page.recommendationOpen
        focus: page.recommendationOpen
        recommendation: page.recommendationDetail || page.selectedRecommendation
        trailerSource: page.recommendationTrailerSource
        loading: page.recommendationLoading
        trailerLoading: page.recommendationTrailerLoading
        statusText: page.recommendationTrailerError !== "" ? page.recommendationTrailerError : page.recommendationError
        onCloseRequested: page.closeRecommendation()
        onStoreRequested: page.openStore()
    }

    Keys.onPressed: {
        if (event.isAutoRepeat) return;
        if (api.keys.isCancel(event) && !recommendationOpen) {
            event.accepted = true;
            Sound.cancel();
            chromeRequested();
        }
    }
}
