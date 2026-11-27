import QtQuick 2.15
import "AWNext.js" as AWNext

Item {
    id: client

    visible: false
    width: 0
    height: 0

    readonly property string baseUrl: "http://127.0.0.1:8765"
    property bool helperAvailable: false
    property bool connected: false
    property bool requestInFlight: false
    property string statusMessage: "Waiting for the Orbit AW Next helper…"
    property var gameData: null
    property string awGameId: ""
    property var selectedPegasusGame: null
    property var queuedPegasusGame: null
    property bool queuedRefresh: false
    property int eventSequence: 0
    property int handledEventSequence: 0
    property string bridgeInstanceId: ""
    property bool pendingRefresh: false

    function readJson(xhr) {
        try {
            return JSON.parse(xhr.responseText || "{}");
        } catch (e) {
            return null;
        }
    }

    function pollStatus() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", baseUrl + "/status");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== 4)
                return;
            if (xhr.status !== 200) {
                client.helperAvailable = false;
                client.connected = false;
                client.statusMessage = "Orbit's local bridge helper is not running.";
                return;
            }
            var data = client.readJson(xhr);
            if (!data) {
                client.helperAvailable = false;
                client.connected = false;
                client.statusMessage = "Orbit helper returned an invalid status.";
                return;
            }
            client.helperAvailable = true;
            if (data.instanceId && data.instanceId !== client.bridgeInstanceId) {
                client.bridgeInstanceId = data.instanceId;
                client.handledEventSequence = 0;
            }
            var wasConnected = client.connected;
            client.connected = data.connected === true;
            client.statusMessage = client.connected
                ? "Connected to Achievement Watcher Next"
                : (data.status || "Waiting for Achievement Watcher Next on 127.0.0.1:8082…");
            // If Details was opened before AW Next finished starting, retry the
            // selected game once the bridge reconnects instead of requiring a
            // manual refresh from the user.
            if (client.connected && !wasConnected && client.selectedPegasusGame
                    && !client.gameData && !client.requestInFlight) {
                var retryGame = client.selectedPegasusGame;
                Qt.callLater(function() {
                    if (client.connected && !client.requestInFlight && !client.gameData
                            && client.selectedPegasusGame === retryGame)
                        client.requestGame(retryGame, true);
                });
            }
            var seq = Number(data.eventSeq) || 0;
            var matchingUnlock = client.gameData
                    && AWNext.hasNewUnlock(data, client.handledEventSequence, client.awGameId);
            if (seq > client.handledEventSequence)
                client.handledEventSequence = seq;
            client.eventSequence = seq;
            if (matchingUnlock && client.selectedPegasusGame) {
                if (client.requestInFlight)
                    client.pendingRefresh = true;
                else
                    client.requestGame(client.selectedPegasusGame, true);
            }
        };
        xhr.send();
    }

    function finishRequest() {
        requestInFlight = false;
        if (queuedPegasusGame) {
            var nextGame = queuedPegasusGame;
            var nextRefresh = queuedRefresh;
            queuedPegasusGame = null;
            queuedRefresh = false;
            pendingRefresh = false;
            Qt.callLater(function() {
                if (!client.requestInFlight)
                    client.requestGame(nextGame, nextRefresh);
            });
            return;
        }
        if (pendingRefresh && selectedPegasusGame) {
            pendingRefresh = false;
            Qt.callLater(function() {
                if (!client.requestInFlight && client.selectedPegasusGame)
                    client.requestGame(client.selectedPegasusGame, true);
            });
        }
    }

    function requestGame(game, refresh) {
        if (!game) {
            statusMessage = "Choose a game first.";
            return;
        }
        var payload = AWNext.buildRequest(game);
        if (!payload) {
            statusMessage = "This Pegasus entry has no game title to match.";
            return;
        }
        if (requestInFlight) {
            if (game !== selectedPegasusGame) {
                queuedPegasusGame = game;
                queuedRefresh = refresh === true;
                pendingRefresh = false;
                statusMessage = "Queued lookup for " + payload.name + "…";
            } else if (refresh) {
                pendingRefresh = true;
            }
            return;
        }

        selectedPegasusGame = game;
        if (!refresh) {
            gameData = null;
            awGameId = "";
            pendingRefresh = false;
        }
        requestInFlight = true;
        statusMessage = refresh ? "Refreshing achievements…" : "Looking up " + payload.name + "…";
        var requestedGame = game;
        var xhr = new XMLHttpRequest();
        xhr.open("POST", baseUrl + "/bridge-game");
        xhr.setRequestHeader("Content-Type", "application/json");
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== 4)
                return;
            // If the user selected another title while this request was in flight,
            // discard this response; finishRequest() will start the newest queued title.
            if (client.queuedPegasusGame && client.queuedPegasusGame !== requestedGame) {
                client.finishRequest();
                return;
            }
            if (xhr.status !== 200) {
                client.gameData = null;
                var errorData = client.readJson(xhr);
                client.statusMessage = errorData && errorData.error
                    ? errorData.error : "Could not reach the Orbit helper.";
                client.finishRequest();
                return;
            }
            var data = client.readJson(xhr);
            if (!data || data.ok !== true || !data.reply) {
                client.gameData = null;
                client.statusMessage = data && data.error ? data.error : "Invalid response from Orbit helper.";
                client.finishRequest();
                return;
            }
            var parsed = AWNext.parseReply(data.reply);
            if (!parsed.ok) {
                client.gameData = null;
                client.awGameId = "";
                client.statusMessage = parsed.error;
                client.finishRequest();
                return;
            }
            client.gameData = parsed.game;
            client.awGameId = parsed.game.id;
            client.statusMessage = parsed.game.name + " · " + parsed.game.unlocked + " / " + parsed.game.total + " unlocked";
            client.finishRequest();
        };
        xhr.send(JSON.stringify(payload));
    }

    Timer {
        interval: 1800
        repeat: true
        running: true
        onTriggered: client.pollStatus()
    }

    Component.onCompleted: pollStatus()
}
