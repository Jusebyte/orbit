import QtQuick 2.15
import SortFilterProxyModel 0.2
import "../core"
import "../core/Clipboard.js" as Clipboard
import "../core/AWNext.js" as AWNext
import "../sound"
import "../ui"

FocusScope {
    id: page

    focus: true

    property var cheevosData: null
    property var awNextClient: null
    property string providerMode: "awnext"
    property int providerIndex: 0
    property bool sourceTabFocus: true
    property int awGameIndex: 0
    property bool setupRequested: false
    property bool viewingGame: false
    property bool recentRequestStarted: false
    property int recentIndex: 0
    property int focusRegion: 0 // setup: username, key, keyboard, save, disconnect
    property int activeField: 0 // 0 username, 1 API key
    property string usernameDraft: ""
    property string keyDraft: ""
    property bool shiftOn: false
    property string localMessage: ""

    readonly property bool hasCredentials: cheevosData !== null && cheevosData.hasCredentials()
    readonly property bool showSetup: setupRequested || !hasCredentials
    readonly property var selectedRecent: cheevosData && recentIndex >= 0
                                           && recentIndex < cheevosData.raRecentGames.count
                                           ? cheevosData.raRecentGames.get(recentIndex) : null
    readonly property var awSelectedGame: awSortedGames.count > 0 && awGameIndex >= 0
                                           && awGameIndex < awSortedGames.count
                                           ? awSortedGames.get(awGameIndex).modelData : null
    readonly property var hints: page.sourceTabFocus
        ? [ { glyph: "dpad", label: "Choose achievement provider" },
            { glyph: "A", label: "Open provider" },
            { glyph: "LB RB", label: "Tabs" } ]
        : page.providerMode === "awnext"
        ? [ { glyph: "A", label: "Load achievements" },
            { glyph: "Y", label: "RetroAchievements" },
            { glyph: "dpad", label: "Choose game" },
            { glyph: "LB RB", label: "Tabs" } ]
        : showSetup
        ? [ { glyph: "A", label: focusRegion === 2 ? "Type" : (focusRegion === 4 ? "Disconnect" : (focusRegion === 3 ? "Connect" : "Select field")) },
            { glyph: "Y", label: "Shift" },
            { glyph: "dpad", label: "Navigate" },
            { glyph: "B", label: "Back" } ]
        : viewingGame
        ? [ { glyph: "B", label: "Recent games" },
            { glyph: "Y", label: "Filter: " + filterLabel },
            { glyph: "X", label: "Sort: " + sortLabel },
            { glyph: "dpad", label: "Browse achievements" } ]
        : [ { glyph: "A", label: "View achievements" },
            { glyph: "Y", label: "Account settings" },
            { glyph: "X", label: "Refresh" },
            { glyph: "dpad", label: "Choose game" },
            { glyph: "LB RB", label: "Tabs" } ]

    signal tabRequested(int index)

    readonly property string filterLabel: !cheevosData ? "All"
        : cheevosData.filterMode === "earned" ? "Earned"
        : cheevosData.filterMode === "locked" ? "Locked" : "All"
    readonly property string sortLabel: !cheevosData ? "Default"
        : cheevosData.sortMode === "points" ? "Points"
        : cheevosData.sortMode === "rarity" ? "Rarity"
        : cheevosData.sortMode === "date" ? "Date" : "Default"

    function setProvider(index) {
        providerIndex = Math.max(0, Math.min(1, index));
        providerMode = providerIndex === 0 ? "awnext" : "ra";
        sourceTabFocus = false;
        Sound.panel();
    }

    function loadAWGame(game) {
        if (!game || !awNextClient) {
            Sound.edge();
            return;
        }
        awNextClient.requestGame(game, false);
        Sound.enter();
    }

    function cycleFilter() {
        if (!cheevosData)
            return;
        var modes = ["all", "earned", "locked"];
        var at = modes.indexOf(cheevosData.filterMode);
        cheevosData.filterMode = modes[(at + 1) % modes.length];
        achievementList.currentIndex = 0;
        achievementList.contentY = 0;
        Sound.tick();
    }

    function cycleSort() {
        if (!cheevosData)
            return;
        var modes = ["default", "points", "rarity", "date"];
        var at = modes.indexOf(cheevosData.sortMode);
        cheevosData.sortMode = modes[(at + 1) % modes.length];
        achievementList.currentIndex = 0;
        achievementList.contentY = 0;
        Sound.tick();
    }

    function refreshRecent() {
        if (!cheevosData || !cheevosData.hasCredentials())
            return;
        recentRequestStarted = true;
        localMessage = "Syncing your recent games…";
        cheevosData.loadRecentGames();
    }

    function saveCredentials() {
        if (!cheevosData)
            return;
        setupRequested = true;
        var u = usernameDraft.trim();
        var k = keyDraft.trim();
        if (u === "" || k === "") {
            localMessage = "Enter both your username and web API key."
            Sound.edge();
            return;
        }
        api.memory.set("RA Username", u);
        api.memory.set("RA API Key", k);
        cheevosData.profileLoaded = false;
        cheevosData.reload();
        cheevosData.verify();
        localMessage = "Checking your RetroAchievements account…";
    }

    function disconnectAccount() {
        if (!cheevosData)
            return;
        api.memory.unset("RA Username");
        api.memory.unset("RA API Key");
        api.memory.unset("raAvatarPath");
        cheevosData.reload();
        cheevosData.profileLoaded = false;
        cheevosData.raRecentGames.clear();
        cheevosData.raGameCheevos.clear();
        cheevosData.avatarUrl = "";
        cheevosData.softcorePoints = 0;
        cheevosData.hardcorePoints = 0;
        cheevosData.totalTruePoints = 0;
        cheevosData.userRank = 0;
        cheevosData.memberSince = "";
        cheevosData.statusText = "";
        cheevosData.verifyState = "idle";
        usernameDraft = "";
        keyDraft = "";
        recentRequestStarted = false;
        setupRequested = false;
        focusRegion = 0;
        localMessage = "Disconnected from RetroAchievements.";
        Sound.cancel();
    }

    function openSelectedGame() {
        if (!selectedRecent || !cheevosData) {
            Sound.edge();
            return;
        }
        Sound.enter();
        viewingGame = true;
        cheevosData.loadGameAchievements(selectedRecent.GameID);
    }

    function kbMove(dRow, dCol) {
        if (keyboard.move(dRow, dCol))
            Sound.kbtick();
        else
            Sound.edge();
    }

    function appendCharacter(value) {
        var c = value;
        if (shiftOn && /^[a-z]$/.test(c))
            c = c.toUpperCase();
        if (activeField === 0)
            usernameDraft += c;
        else
            keyDraft += c;
    }

    function backspaceCharacter() {
        if (activeField === 0)
            usernameDraft = usernameDraft.slice(0, -1);
        else
            keyDraft = keyDraft.slice(0, -1);
    }

    function clearField() {
        if (activeField === 0)
            usernameDraft = "";
        else
            keyDraft = "";
    }

    function appendPastedText(value) {
        var text = Clipboard.singleLine(value);
        if (text.length === 0) {
            localMessage = "Clipboard is empty or has no single-line text.";
            Sound.edge();
            return;
        }
        if (activeField === 0)
            usernameDraft += text;
        else
            keyDraft += text;
        localMessage = "Pasted from clipboard.";
        Sound.type();
    }

    function prepareData() {
        if (!cheevosData)
            return;
        cheevosData.reload();
        usernameDraft = cheevosData.raUserName;
        keyDraft = cheevosData.raApiKey;
        if (cheevosData.hasCredentials())
            refreshRecent();
    }

    Component.onCompleted: prepareData()
    onCheevosDataChanged: prepareData()

    onActiveFocusChanged: {
        if (activeFocus && cheevosData && cheevosData.hasCredentials() && !recentRequestStarted)
            refreshRecent();
    }

    Connections {
        target: page.cheevosData
        ignoreUnknownSignals: true
        function onStatusTextChanged() {
            if (page.cheevosData.statusText !== "Loading...")
                page.localMessage = "";
        }
        function onVerifyStateChanged() {
            if (page.cheevosData.verifyState === "ok") {
                page.setupRequested = false;
                page.localMessage = "Connected. Loading your recent games…";
                page.recentRequestStarted = false;
                page.refreshRecent();
            } else if (page.cheevosData.verifyState === "bad") {
                page.localMessage = "Those credentials were rejected. Check the username and API key."
            } else if (page.cheevosData.verifyState === "neterr") {
                page.localMessage = "Could not reach RetroAchievements. Check your connection."
            }
        }
    }

    Keys.onLeftPressed: {
        if (page.sourceTabFocus) {
            page.setProvider(page.providerIndex - 1);
            page.sourceTabFocus = true;
            return;
        }
        if (page.providerMode === "awnext")
            return;
        if (page.showSetup) {
            if (focusRegion === 2)
                kbMove(0, -1);
            else if (focusRegion === 1)
                focusRegion = 0;
            else if (focusRegion === 4)
                focusRegion = 3;
            return;
        }
        if (page.viewingGame) {
            achievementList.currentIndex = Math.max(0, achievementList.currentIndex - 1);
            return;
        }
        recentIndex = Math.max(0, recentIndex - 1);
        recentList.currentIndex = recentIndex;
        Sound.tick();
    }

    Keys.onRightPressed: {
        if (page.sourceTabFocus) {
            page.setProvider(page.providerIndex + 1);
            page.sourceTabFocus = true;
            return;
        }
        if (page.providerMode === "awnext")
            return;
        if (page.showSetup) {
            if (focusRegion === 2)
                kbMove(0, 1);
            else if (focusRegion === 0)
                focusRegion = 1;
            else if (focusRegion === 3 && hasCredentials)
                focusRegion = 4;
            return;
        }
        if (page.viewingGame) {
            achievementList.currentIndex = Math.min(cheevosData.raGameCheevos.count - 1,
                                                     achievementList.currentIndex + 1);
            return;
        }
        if (!cheevosData || cheevosData.raRecentGames.count === 0) {
            Sound.edge();
            return;
        }
        recentIndex = Math.min(cheevosData.raRecentGames.count - 1, recentIndex + 1);
        recentList.currentIndex = recentIndex;
        Sound.tick();
    }

    Keys.onUpPressed: {
        if (page.sourceTabFocus)
            return;
        if (page.providerMode === "awnext") {
            if (page.awGameIndex <= 0) {
                page.sourceTabFocus = true;
                page.providerIndex = 0;
            } else {
                page.awGameIndex = Math.max(0, page.awGameIndex - 1);
                awGameList.positionViewAtIndex(page.awGameIndex, ListView.Contain);
            }
            return;
        }
        if (page.providerMode === "ra" && !page.showSetup && !page.viewingGame && page.recentIndex <= 0) {
            page.sourceTabFocus = true;
            page.providerIndex = 1;
            return;
        }
        if (page.showSetup) {
            if (page.providerMode === "ra" && focusRegion === 0) {
                page.sourceTabFocus = true;
                page.providerIndex = 1;
                return;
            }
            if (focusRegion === 2) {
                if (keyboard.rowIndex === 0)
                    focusRegion = activeField;
                else
                    kbMove(-1, 0);
            } else if (focusRegion === 3 || focusRegion === 4) {
                focusRegion = 2;
            } else {
                focusRegion = 0;
            }
            return;
        }
        if (page.viewingGame) {
            achievementList.currentIndex = Math.max(0, achievementList.currentIndex - 1);
            achievementList.positionViewAtIndex(achievementList.currentIndex, ListView.Contain);
        }
    }

    Keys.onDownPressed: {
        if (page.sourceTabFocus) {
            page.sourceTabFocus = false;
            if (page.providerMode === "awnext")
                page.awGameIndex = Math.max(0, Math.min(awSortedGames.count - 1, page.awGameIndex));
            return;
        }
        if (page.providerMode === "awnext") {
            page.awGameIndex = Math.min(awSortedGames.count - 1, page.awGameIndex + 1);
            awGameList.positionViewAtIndex(page.awGameIndex, ListView.Contain);
            return;
        }
        if (page.showSetup) {
            if (focusRegion === 0 || focusRegion === 1) {
                activeField = focusRegion;
                focusRegion = 2;
                return;
            }
            if (focusRegion === 2) {
                if (keyboard.rowIndex === keyboard.rows.length - 1)
                    focusRegion = 3;
                else
                    kbMove(1, 0);
                return;
            }
            return;
        }
        if (page.viewingGame) {
            achievementList.currentIndex = Math.min(cheevosData.raGameCheevos.count - 1,
                                                     achievementList.currentIndex + 1);
            achievementList.positionViewAtIndex(achievementList.currentIndex, ListView.Contain);
        }
    }

    Keys.onPressed: {
        if (event.isAutoRepeat)
            return;
        if (page.sourceTabFocus) {
            if (api.keys.isAccept(event)) {
                event.accepted = true;
                page.sourceTabFocus = false;
                Sound.enter();
            } else if (api.keys.isCancel(event)) {
                event.accepted = true;
                page.tabRequested(0);
                Sound.cancel();
            }
            return;
        }
        if (page.providerMode === "awnext") {
            if (api.keys.isCancel(event)) {
                event.accepted = true;
                page.sourceTabFocus = true;
                page.providerIndex = 0;
                Sound.cancel();
            } else if (api.keys.isFilters(event)) {
                event.accepted = true;
                page.setProvider(1);
                Sound.panel();
            } else if (api.keys.isAccept(event) || api.keys.isDetails(event)) {
                event.accepted = true;
                page.loadAWGame(page.awSelectedGame);
            }
            return;
        }
        if (page.showSetup) {
            if (api.keys.isCancel(event)) {
                event.accepted = true;
                if (focusRegion === 2) {
                    focusRegion = activeField;
                } else if (hasCredentials) {
                    setupRequested = false;
                } else {
                    tabRequested(0);
                }
                Sound.cancel();
                return;
            }
            if (api.keys.isFilters(event)) {
                event.accepted = true;
                shiftOn = !shiftOn;
                Sound.tick();
                return;
            }
            if (api.keys.isDetails(event) && focusRegion === 2) {
                event.accepted = true;
                backspaceCharacter();
                Sound.backspace();
                return;
            }
            if (api.keys.isAccept(event)) {
                event.accepted = true;
                if (focusRegion === 0 || focusRegion === 1) {
                    activeField = focusRegion;
                    focusRegion = 2;
                    Sound.panel();
                } else if (focusRegion === 2) {
                    keyboard.press();
                    Sound.kbtick();
                } else if (focusRegion === 3) {
                    saveCredentials();
                } else if (focusRegion === 4) {
                    disconnectAccount();
                }
                return;
            }
            return;
        }
        if (api.keys.isCancel(event)) {
            event.accepted = true;
            if (viewingGame) {
                viewingGame = false;
                Sound.cancel();
            } else {
                tabRequested(0);
                Sound.cancel();
            }
            return;
        }
        if (api.keys.isFilters(event)) {
            event.accepted = true;
            if (viewingGame) {
                cycleFilter();
            } else {
                setupRequested = true;
                focusRegion = 0;
                Sound.panel();
            }
            return;
        }
        if (api.keys.isDetails(event)) {
            event.accepted = true;
            if (viewingGame)
                cycleSort();
            else
                refreshRecent();
            return;
        }
        if (api.keys.isAccept(event) && !viewingGame) {
            event.accepted = true;
            openSelectedGame();
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.ground
    }

    SortFilterProxyModel {
        id: awSortedGames
        sourceModel: api.allGames
        // Use the same explicit QQmlListProperty syntax as the working Library page.
        sorters: [ StringSorter { roleName: "title" } ]
    }

    // Provider selector stays small; the two sources are navigable with left/right.
    Row {
        id: providerTabs
        anchors.top: parent.top
        anchors.topMargin: Theme.dp(12)
        anchors.horizontalCenter: parent.horizontalCenter
        height: Theme.dp(42)
        spacing: Theme.dp(8)
        z: 20

        Repeater {
            model: ["ACHIEVEMENT WATCHER NEXT", "RETROACHIEVEMENTS"]
            Rectangle {
                width: index === 0 ? Theme.dp(270) : Theme.dp(220)
                height: providerTabs.height
                radius: height / 2
                color: page.providerIndex === index ? Theme.text : Theme.surface
                border.width: page.sourceTabFocus && page.providerIndex === index ? Theme.dp(2) : 1
                border.color: page.sourceTabFocus && page.providerIndex === index ? Theme.accent : Theme.surfaceBorder
                Text {
                    anchors.centerIn: parent
                    text: modelData
                    color: page.providerIndex === index ? Theme.onLight : Theme.textSecondary
                    font.family: Theme.sans
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(12)
                    font.letterSpacing: Theme.dp(0.6)
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: page.setProvider(index)
                }
            }
        }
    }

    // AW Next's full per-game list is supplied by its documented local bridge.
    Column {
        visible: page.providerMode === "awnext"
        anchors.fill: parent
        anchors.leftMargin: Theme.dp(64)
        anchors.rightMargin: Theme.dp(64)
        anchors.topMargin: Theme.dp(72)
        anchors.bottomMargin: Theme.dp(20)
        spacing: Theme.dp(16)

        Row {
            width: parent.width
            height: Theme.dp(66)
            spacing: Theme.dp(18)
            Column {
                width: parent.width * 0.62
                spacing: Theme.dp(4)
                Text {
                    text: "YOUR ACHIEVEMENT UNIVERSE"
                    color: Theme.text
                    font.family: Theme.sans
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(25)
                }
                Text {
                    text: "Steam, GOG, Epic, Ubisoft, EA, Xbox, PlayStation, emulators and more — through AW Next"
                    color: Theme.textSecondary
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(13)
                    elide: Text.ElideRight
                    width: parent.width
                }
            }
            Item { width: parent.width * 0.02; height: 1 }
            Column {
                width: parent.width * 0.32
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(4)
                Text {
                    width: parent.width
                    text: page.awNextClient ? page.awNextClient.statusMessage : "AW Next helper unavailable"
                    color: page.awNextClient && page.awNextClient.connected ? Theme.accent : Theme.textSecondary
                    font.family: Theme.sans
                    font.weight: Font.DemiBold
                    font.pixelSize: Theme.dp(13)
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    text: page.awNextClient && page.awNextClient.connected ? "CONNECTED · 127.0.0.1"
                        : page.awNextClient && page.awNextClient.helperAvailable ? "HELPER READY · WAITING FOR AW NEXT"
                        : "INSTALL LOGIN SERVICE ONCE"
                    color: Theme.textMuted
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(10)
                    horizontalAlignment: Text.AlignRight
                }
            }
        }

        Rectangle { width: parent.width; height: 1; color: Theme.surfaceBorder }

        Row {
            width: parent.width
            height: parent.height - Theme.dp(84)
            spacing: Theme.dp(18)

            Column {
                width: parent.width * 0.34
                height: parent.height
                spacing: Theme.dp(10)
                Row {
                    width: parent.width
                    Text {
                        text: "PEGASUS GAMES"
                        color: Theme.textSecondary
                        font.family: Theme.sans
                        font.weight: Font.DemiBold
                        font.pixelSize: Theme.dp(12)
                    }
                    Item { width: 1; height: 1 }
                    Text {
                        text: awSortedGames.count + " titles"
                        color: Theme.textMuted
                        font.family: Theme.sans
                        font.pixelSize: Theme.dp(12)
                        horizontalAlignment: Text.AlignRight
                    }
                }
                ListView {
                    id: awGameList
                    width: parent.width
                    height: parent.height - Theme.dp(26)
                    clip: true
                    model: awSortedGames
                    currentIndex: page.awGameIndex
                    spacing: Theme.dp(5)
                    delegate: Item {
                        width: awGameList.width
                        height: Theme.dp(54)
                        readonly property var selectedGame: modelData
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.dp(10)
                            color: page.awGameIndex === index ? Theme.surface : Theme.ground
                            border.width: page.awGameIndex === index ? Theme.dp(2) : 1
                            border.color: page.awGameIndex === index ? Theme.accent : Theme.surfaceBorder
                        }
                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.dp(14)
                            anchors.rightMargin: Theme.dp(12)
                            verticalAlignment: Text.AlignVCenter
                            text: modelData.title || "Untitled game"
                            color: page.awGameIndex === index ? Theme.text : Theme.textSecondary
                            font.family: Theme.sans
                            font.weight: page.awGameIndex === index ? Font.DemiBold : Font.Medium
                            font.pixelSize: Theme.dp(14)
                            elide: Text.ElideRight
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: {
                                page.awGameIndex = index;
                                page.loadAWGame(modelData);
                            }
                        }
                    }
                }
            }

            Rectangle { width: 1; height: parent.height; color: Theme.surfaceBorder }

            Column {
                width: parent.width * 0.64 - Theme.dp(18)
                height: parent.height
                spacing: Theme.dp(10)

                Row {
                    width: parent.width
                    height: Theme.dp(55)
                    spacing: Theme.dp(12)
                    Column {
                        width: parent.width - Theme.dp(150)
                        spacing: Theme.dp(3)
                        Text {
                            width: parent.width
                            text: page.awNextClient && page.awNextClient.gameData
                                  ? page.awNextClient.gameData.name : "Select a game to load its achievements"
                            color: Theme.text
                            font.family: Theme.sans
                            font.weight: Font.Bold
                            font.pixelSize: Theme.dp(22)
                            elide: Text.ElideRight
                        }
                        Text {
                            text: page.awNextClient && page.awNextClient.gameData
                                  ? page.awNextClient.gameData.unlocked + " / " + page.awNextClient.gameData.total + " unlocked"
                                  : "Use the game list, then press A to look up its list in AW Next"
                            color: Theme.textSecondary
                            font.family: Theme.sans
                            font.pixelSize: Theme.dp(13)
                        }
                    }
                    Rectangle {
                        width: Theme.dp(138)
                        height: Theme.dp(42)
                        radius: height / 2
                        color: Theme.text
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            anchors.centerIn: parent
                            text: "LOAD / REFRESH"
                            color: Theme.onLight
                            font.family: Theme.sans
                            font.weight: Font.Bold
                            font.pixelSize: Theme.dp(11)
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: page.loadAWGame(page.awSelectedGame)
                        }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: Theme.surfaceBorder }

                ListView {
                    width: parent.width
                    height: parent.height - Theme.dp(70)
                    clip: true
                    spacing: Theme.dp(7)
                    model: page.awNextClient && page.awNextClient.gameData
                           ? page.awNextClient.gameData.achievements : []
                    delegate: Item {
                        width: parent.width
                        height: Theme.dp(88)
                        Rectangle {
                            anchors.fill: parent
                            radius: Theme.dp(10)
                            color: modelData.unlocked ? Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.09) : Theme.surface
                            border.width: 1
                            border.color: Theme.surfaceBorder
                        }
                        Row {
                            anchors.fill: parent
                            anchors.margins: Theme.dp(10)
                            spacing: Theme.dp(12)
                            Image {
                                width: Theme.dp(58)
                                height: Theme.dp(58)
                                anchors.verticalCenter: parent.verticalCenter
                                source: modelData.unlocked ? (modelData.icon || "") : (modelData.iconLocked || modelData.icon || "")
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: true
                                opacity: modelData.unlocked ? 1.0 : 0.45
                            }
                            Column {
                                width: parent.width - Theme.dp(180)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(4)
                                Text {
                                    width: parent.width
                                    text: modelData.name || "Achievement"
                                    color: Theme.text
                                    font.family: Theme.sans
                                    font.weight: Font.DemiBold
                                    font.pixelSize: Theme.dp(15)
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    text: modelData.description || (modelData.hidden ? "Hidden achievement" : "")
                                    color: Theme.textSecondary
                                    font.family: Theme.sans
                                    font.pixelSize: Theme.dp(12)
                                    maximumLineCount: 2
                                    wrapMode: Text.WordWrap
                                    elide: Text.ElideRight
                                }
                            }
                            Column {
                                width: Theme.dp(105)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(4)
                                Text {
                                    width: parent.width
                                    text: modelData.unlocked ? "UNLOCKED" : (AWNext.progressLabel(modelData) || "LOCKED")
                                    color: modelData.unlocked ? Theme.accent : Theme.textMuted
                                    font.family: Theme.sans
                                    font.weight: Font.Bold
                                    font.pixelSize: Theme.dp(10)
                                    horizontalAlignment: Text.AlignRight
                                }
                                Text {
                                    width: parent.width
                                    text: modelData.rarity !== undefined ? Number(modelData.rarity).toFixed(1) + "% rarity" : ""
                                    color: Theme.textMuted
                                    font.family: Theme.sans
                                    font.pixelSize: Theme.dp(10)
                                    horizontalAlignment: Text.AlignRight
                                }
                                Text {
                                    width: parent.width
                                    text: modelData.unlocked ? AWNext.unlockDate(modelData.unlockedAt) : ""
                                    color: Theme.textHint
                                    font.family: Theme.sans
                                    font.pixelSize: Theme.dp(9)
                                    horizontalAlignment: Text.AlignRight
                                }
                            }
                        }
                    }
                }
            }
        }

        Text {
            visible: !page.awNextClient || !page.awNextClient.connected
            anchors.horizontalCenter: parent.horizontalCenter
            text: page.awNextClient && page.awNextClient.helperAvailable
                ? "Start Achievement Watcher Next; Orbit reconnects automatically."
                : "Linux: run bash tools/install-orbit-aw-bridge.sh once. AW Next 3.12.5+ and its WebSocket feed must be enabled."
            color: Theme.textMuted
            font.family: Theme.sans
            font.pixelSize: Theme.dp(11)
        }
    }

    // ───────────────────────── Setup / account connection ──────────────────
    Column {
        visible: page.providerMode === "ra" && page.showSetup
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.dp(80), Theme.dp(980))
        spacing: Theme.dp(16)

        Text {
            text: "RETROACHIEVEMENTS"
            color: Theme.textSecondary
            font.family: Theme.sans
            font.weight: Font.DemiBold
            font.pixelSize: Theme.dp(18)
            font.letterSpacing: Theme.dp(3)
        }

        Text {
            text: "Bring your achievements into Orbit"
            color: Theme.text
            font.family: Theme.sans
            font.weight: Font.Bold
            font.pixelSize: Theme.dp(38)
            wrapMode: Text.WordWrap
        }

        Text {
            width: parent.width
            text: "Connect your RetroAchievements account to see recent progress, unlocks and rarity. Your username and web API key are saved locally in Pegasus theme settings."
            color: Theme.textSecondary
            font.family: Theme.sans
            font.pixelSize: Theme.dp(18)
            wrapMode: Text.WordWrap
        }

        Row {
            spacing: Theme.dp(16)
            width: parent.width

            Rectangle {
                width: (parent.width - Theme.dp(16)) / 2
                height: Theme.dp(68)
                radius: Theme.dp(12)
                color: Theme.surface
                border.width: page.focusRegion === 0 ? Theme.dp(2) : 1
                border.color: page.focusRegion === 0 ? Theme.text : Theme.surfaceBorder
                Text {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.dp(18)
                    anchors.rightMargin: Theme.dp(18)
                    verticalAlignment: Text.AlignVCenter
                    text: page.usernameDraft === "" ? "RetroAchievements username" : page.usernameDraft
                    color: page.usernameDraft === "" ? Theme.textMuted : Theme.text
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(19)
                    elide: Text.ElideRight
                }
            }

            Rectangle {
                width: (parent.width - Theme.dp(16)) / 2
                height: Theme.dp(68)
                radius: Theme.dp(12)
                color: Theme.surface
                border.width: page.focusRegion === 1 ? Theme.dp(2) : 1
                border.color: page.focusRegion === 1 ? Theme.text : Theme.surfaceBorder
                Text {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.dp(18)
                    anchors.rightMargin: Theme.dp(18)
                    verticalAlignment: Text.AlignVCenter
                    text: page.keyDraft === "" ? "Web API key" : page.keyDraft.replace(/./g, "•")
                    color: page.keyDraft === "" ? Theme.textMuted : Theme.text
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(19)
                    elide: Text.ElideRight
                }
            }
        }

        Row {
            width: parent.width
            spacing: Theme.dp(14)
            Text {
                text: "ON-SCREEN KEYBOARD"
                color: Theme.textSecondary
                font.family: Theme.sans
                font.pixelSize: Theme.dp(13)
                font.weight: Font.DemiBold
            }
            Text {
                text: page.activeField === 0 ? "Editing username" : "Editing API key"
                color: Theme.textHint
                font.family: Theme.sans
                font.pixelSize: Theme.dp(13)
            }
            Text {
                text: page.shiftOn ? "SHIFT ON" : "SHIFT OFF"
                color: Theme.textHint
                font.family: Theme.sans
                font.pixelSize: Theme.dp(13)
            }
        }

        VirtualKeyboard {
            id: keyboard
            width: Math.min(parent.width, Theme.dp(850))
            keyHeight: Theme.dp(42)
            keyGap: Theme.dp(7)
            opacity: page.focusRegion === 2 ? 1.0 : 0.76
            onCharEntered: page.appendCharacter(value)
            onBackspaced: page.backspaceCharacter()
            onCleared: page.clearField()
            onPasted: page.appendPastedText(value)
            onPasteUnavailable: {
                page.localMessage = "Clipboard is empty or unavailable.";
                Sound.edge();
            }
        }

        Row {
            spacing: Theme.dp(12)
            Rectangle {
                width: Theme.dp(250)
                height: Theme.dp(50)
                radius: height / 2
                color: page.focusRegion === 3 ? Theme.text : Theme.surface
                border.width: page.focusRegion === 3 ? 0 : 1
                border.color: Theme.surfaceBorder
                Text {
                    anchors.centerIn: parent
                    text: cheevosData && cheevosData.verifyState === "checking" ? "CONNECTING…" : "SAVE & CONNECT"
                    color: page.focusRegion === 3 ? Theme.onLight : Theme.text
                    font.family: Theme.sans
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(15)
                }
            }
            Rectangle {
                visible: page.hasCredentials
                width: Theme.dp(180)
                height: Theme.dp(50)
                radius: height / 2
                color: page.focusRegion === 4 ? "#8a3038" : Theme.surface
                border.width: 1
                border.color: page.focusRegion === 4 ? "#d98b91" : Theme.surfaceBorder
                Text {
                    anchors.centerIn: parent
                    text: "DISCONNECT"
                    color: Theme.text
                    font.family: Theme.sans
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(15)
                }
            }
        }

        Text {
            width: parent.width
            visible: page.localMessage !== "" || (cheevosData && cheevosData.statusText !== "")
            text: page.localMessage !== "" ? page.localMessage : (cheevosData ? cheevosData.statusText : "")
            color: cheevosData && cheevosData.verifyState === "ok" ? "#8fdbad" : Theme.textSecondary
            font.family: Theme.sans
            font.pixelSize: Theme.dp(15)
            wrapMode: Text.WordWrap
        }

        Text {
            text: "Get your web API key from the RetroAchievements account control panel. Select PASTE on the keyboard to insert a copied username or key; Y toggles uppercase while typing."
            color: Theme.textMuted
            font.family: Theme.sans
            font.pixelSize: Theme.dp(13)
            wrapMode: Text.WordWrap
        }
    }

    // ───────────────────────── Connected profile ───────────────────────────
    Column {
        visible: page.providerMode === "ra" && !page.showSetup && !page.viewingGame
        anchors.fill: parent
        anchors.leftMargin: Theme.dp(72)
        anchors.rightMargin: Theme.dp(72)
        anchors.topMargin: Theme.dp(28)
        anchors.bottomMargin: Theme.dp(24)
        spacing: Theme.dp(18)

        Row {
            width: parent.width
            height: Theme.dp(104)
            spacing: Theme.dp(22)

            Rectangle {
                width: Theme.dp(88)
                height: Theme.dp(88)
                radius: Theme.dp(18)
                color: Theme.surface
                clip: true
                Image {
                    anchors.fill: parent
                    source: cheevosData ? cheevosData.avatarUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: status === Image.Ready
                }
                Text {
                    anchors.centerIn: parent
                    text: "RA"
                    color: Theme.text
                    font.family: Theme.sans
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(24)
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(7)
                width: parent.width - Theme.dp(88) - Theme.dp(250)
                Text {
                    text: cheevosData ? cheevosData.raUserName : "RetroAchievements"
                    color: Theme.text
                    font.family: Theme.sans
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(30)
                    elide: Text.ElideRight
                }
                Text {
                    text: cheevosData && cheevosData.pointsText !== "" ? cheevosData.pointsText : "Achievement profile connected"
                    color: Theme.textSecondary
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(16)
                    elide: Text.ElideRight
                }
            }

            Column {
                width: Theme.dp(210)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(6)
                Text {
                    text: cheevosData && cheevosData.memberText !== "" ? cheevosData.memberText : ""
                    color: Theme.textMuted
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(13)
                    elide: Text.ElideRight
                }
                Text {
                    text: "X  REFRESH     Y  ACCOUNT"
                    color: Theme.textHint
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(13)
                    font.weight: Font.DemiBold
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.surfaceBorder
        }

        Row {
            width: parent.width
            height: Theme.dp(36)
            Text {
                text: "RECENTLY PLAYED"
                color: Theme.text
                font.family: Theme.sans
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(18)
                anchors.verticalCenter: parent.verticalCenter
            }
            Item { width: Theme.dp(16); height: 1 }
            Text {
                text: cheevosData ? cheevosData.raRecentGames.count + " GAMES" : ""
                color: Theme.textMuted
                font.family: Theme.sans
                font.pixelSize: Theme.dp(13)
                anchors.verticalCenter: parent.verticalCenter
            }
            Item { width: Theme.dp(10); height: 1 }
            Text {
                text: "A  VIEW ACHIEVEMENTS"
                color: Theme.textHint
                font.family: Theme.sans
                font.weight: Font.DemiBold
                font.pixelSize: Theme.dp(13)
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Item {
            width: parent.width
            height: Math.max(Theme.dp(180), parent.height - Theme.dp(225))

            Text {
                anchors.centerIn: parent
                visible: cheevosData && cheevosData.raRecentGames.count === 0
                text: page.localMessage !== "" ? page.localMessage
                      : (cheevosData && cheevosData.statusText !== "" ? cheevosData.statusText : "No recent achievements yet.")
                color: Theme.textSecondary
                font.family: Theme.sans
                font.pixelSize: Theme.dp(18)
            }

            ListView {
                id: recentList
                anchors.fill: parent
                orientation: ListView.Horizontal
                spacing: Theme.dp(18)
                readonly property int cardColumns: Math.max(2, Math.min(5,
                    Math.floor((width + spacing) / (Theme.dp(320) + spacing))))
                interactive: false
                clip: true
                model: cheevosData ? cheevosData.raRecentGames : null
                currentIndex: page.recentIndex
                visible: count > 0
                delegate: Item {
                    width: (recentList.width - (recentList.cardColumns - 1) * recentList.spacing)
                           / recentList.cardColumns
                    height: recentList.height

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.dp(16)
                        color: page.recentIndex === index ? Qt.rgba(1, 1, 1, 0.11) : Theme.surface
                        border.width: page.recentIndex === index ? Theme.dp(2) : 1
                        border.color: page.recentIndex === index ? Theme.text : Theme.surfaceBorder
                    }

                    Row {
                        anchors.fill: parent
                        anchors.margins: Theme.dp(14)
                        spacing: Theme.dp(12)

                        Image {
                            width: Theme.dp(70)
                            height: Theme.dp(94)
                            source: "https://media.retroachievements.org" + (model.ImageIcon || "")
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            cache: true
                        }

                        Column {
                            width: parent.width - Theme.dp(82)
                            spacing: Theme.dp(7)
                            Text {
                                width: parent.width
                                text: model.Title || "Unknown game"
                                color: Theme.text
                                font.family: Theme.sans
                                font.weight: Font.DemiBold
                                font.pixelSize: Theme.dp(16)
                                wrapMode: Text.WordWrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: model.ConsoleName || ""
                                color: Theme.textMuted
                                font.family: Theme.sans
                                font.pixelSize: Theme.dp(12)
                                elide: Text.ElideRight
                            }
                            Text {
                                text: (model.NumAchieved || 0) + " / " + (model.NumPossibleAchievements || 0) + " unlocked"
                                color: Theme.textSecondary
                                font.family: Theme.sans
                                font.pixelSize: Theme.dp(13)
                            }
                            Rectangle {
                                width: parent.width
                                height: Theme.dp(6)
                                radius: height / 2
                                color: Qt.rgba(1, 1, 1, 0.12)
                                Rectangle {
                                    width: parent.width * Math.max(0, Math.min(1, model.Progress || 0))
                                    height: parent.height
                                    radius: parent.radius
                                    color: Theme.accent
                                }
                            }
                            Text {
                                text: Math.round((model.Progress || 0) * 100) + "%"
                                color: Theme.textHint
                                font.family: Theme.sans
                                font.pixelSize: Theme.dp(12)
                            }
                        }
                    }
                }
            }
        }
    }

    // ───────────────────────── Achievement list ───────────────────────────
    Column {
        visible: page.providerMode === "ra" && !page.showSetup && page.viewingGame
        anchors.fill: parent
        anchors.leftMargin: Theme.dp(72)
        anchors.rightMargin: Theme.dp(72)
        anchors.topMargin: Theme.dp(26)
        anchors.bottomMargin: Theme.dp(20)
        spacing: Theme.dp(16)

        Row {
            width: parent.width
            height: Theme.dp(80)
            spacing: Theme.dp(18)

            Image {
                width: Theme.dp(68)
                height: Theme.dp(68)
                source: cheevosData && cheevosData.currentGameDetails.ImageIcon
                        ? "https://media.retroachievements.org" + cheevosData.currentGameDetails.ImageIcon : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - Theme.dp(90)
                spacing: Theme.dp(5)
                Text {
                    text: cheevosData ? cheevosData.currentGameDetails.Title : "Achievements"
                    color: Theme.text
                    font.family: Theme.sans
                    font.weight: Font.Bold
                    font.pixelSize: Theme.dp(25)
                    elide: Text.ElideRight
                }
                Text {
                    text: cheevosData ? cheevosData.countEarned + " / " + cheevosData.raGameCheevos.count + " unlocked   ·   " + cheevosData.currentGameDetails.ScoreAchieved + " / " + cheevosData.currentGameDetails.PossibleScore + " points" : ""
                    color: Theme.textSecondary
                    font.family: Theme.sans
                    font.pixelSize: Theme.dp(14)
                    elide: Text.ElideRight
                }
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.surfaceBorder
        }

        ListView {
            id: achievementList
            width: parent.width
            height: parent.height - Theme.dp(112)
            clip: true
            spacing: Theme.dp(8)
            model: cheevosData ? cheevosData.raGameCheevos : null
            currentIndex: 0
            delegate: Item {
                width: achievementList.width
                height: Theme.dp(100)

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.dp(12)
                    color: (index % 2 === 0) ? Theme.surface : Qt.rgba(1, 1, 1, 0.035)
                    border.width: achievementList.currentIndex === index ? Theme.dp(2) : 0
                    border.color: Theme.text
                }

                Row {
                    anchors.fill: parent
                    anchors.margins: Theme.dp(12)
                    spacing: Theme.dp(16)

                    Image {
                        width: Theme.dp(72)
                        height: Theme.dp(72)
                        source: modelData.BadgeName
                                ? "https://media.retroachievements.org/Badge/" + modelData.BadgeName + ".png" : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: true
                        opacity: modelData.DateEarned > 0 ? 1.0 : 0.38
                    }

                    Column {
                        width: parent.width - Theme.dp(88) - Theme.dp(130)
                        spacing: Theme.dp(5)
                        Text {
                            width: parent.width
                            text: modelData.Title || "Achievement"
                            color: Theme.text
                            font.family: Theme.sans
                            font.weight: Font.DemiBold
                            font.pixelSize: Theme.dp(17)
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: modelData.Description || ""
                            color: Theme.textSecondary
                            font.family: Theme.sans
                            font.pixelSize: Theme.dp(13)
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }

                    Column {
                        width: Theme.dp(120)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.dp(5)
                        Text {
                            text: (modelData.Points || 0) + " points"
                            color: Theme.text
                            font.family: Theme.sans
                            font.weight: Font.DemiBold
                            font.pixelSize: Theme.dp(15)
                            horizontalAlignment: Text.AlignRight
                            width: parent.width
                        }
                        Text {
                            text: modelData.DateEarned > 0 ? (modelData.Hardcore ? "HARDCORE" : "UNLOCKED") : "LOCKED"
                            color: modelData.DateEarned > 0 ? "#8fdbad" : Theme.textMuted
                            font.family: Theme.sans
                            font.weight: Font.DemiBold
                            font.pixelSize: Theme.dp(11)
                            horizontalAlignment: Text.AlignRight
                            width: parent.width
                        }
                        Text {
                            text: (modelData.Rarity || 0).toFixed(1) + "% rarity"
                            color: Theme.textMuted
                            font.family: Theme.sans
                            font.pixelSize: Theme.dp(11)
                            horizontalAlignment: Text.AlignRight
                            width: parent.width
                        }
                    }
                }
            }
        }
    }

    Text {
        visible: page.providerMode === "ra" && !page.showSetup && page.viewingGame && cheevosData && cheevosData.raGameCheevos.count === 0
        anchors.centerIn: parent
        text: cheevosData ? cheevosData.statusText : "Loading achievements…"
        color: Theme.textSecondary
        font.family: Theme.sans
        font.pixelSize: Theme.dp(18)
    }
}
