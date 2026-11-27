// Discovery deck helpers. Every game remains discoverable; quality signals only
// affect ordering, never membership. A shuffled deck prevents short repeat loops.

function randomUnit(randomFn) {
    var value = randomFn ? Number(randomFn()) : Math.random();
    if (!isFinite(value))
        value = 0.5;
    return Math.max(0, Math.min(0.999999999, value));
}

function shuffle(input, randomFn) {
    var out = input.slice(0);
    for (var i = out.length - 1; i > 0; i--) {
        var j = Math.floor(randomUnit(randomFn) * (i + 1));
        var tmp = out[i];
        out[i] = out[j];
        out[j] = tmp;
    }
    return out;
}

function hasVideo(game) {
    return !!(game && game.assets && game.assets.video && String(game.assets.video) !== "");
}

function weightedShuffle(games, randomFn) {
    var ranked = [];
    for (var i = 0; i < games.length; i++) {
        var game = games[i];
        var hasTrailer = hasVideo(game);
        var unplayed = Number(game && game.playCount || 0) === 0;
        // Every library game can be the first Surprise Me pick. A local trailer
        // and an unplayed state are mild preferences, never separate tiers.
        var weight = (hasTrailer ? 1.45 : 1.0) * (unplayed ? 1.12 : 1.0);
        var roll = Math.max(0.000000001, Math.min(0.999999999,
            randomFn ? Number(randomFn()) : Math.random()));
        var key = -Math.log(roll) / weight;
        ranked.push({ game: game, key: key });
    }
    ranked.sort(function(a, b) { return a.key - b.key; });
    return ranked.map(function(row) { return row.game; });
}

function buildGameList(allGames, randomFn) {
    var games = [];
    var withVideo = 0;
    var videoGames = [];
    for (var i = 0; i < allGames.length; i++) {
        var game = allGames[i];
        if (!game) continue;
        games.push(game);
        if (hasVideo(game)) {
            withVideo++;
            videoGames.push(game);
        }
    }
    var ordered = weightedShuffle(games, randomFn);
    return {
        games: ordered,
        hasVideo: withVideo > 0,
        videoCount: withVideo,
        total: ordered.length
    };
}

function gameKey(game) {
    if (!game) return "";
    return String(game.id !== undefined ? game.id : (game.title || game.name || ""));
}

function reshuffleGameList(allGames, previousGame, randomFn) {
    var selection = buildGameList(allGames, randomFn);
    if (selection.games.length > 1 && gameKey(selection.games[0]) === gameKey(previousGame)) {
        var swapIndex = 1 + Math.floor(randomUnit(randomFn) * (selection.games.length - 1));
        var swap = selection.games[0];
        selection.games[0] = selection.games[swapIndex];
        selection.games[swapIndex] = swap;
    }
    return selection;
}

// Move sequentially through the current shuffled deck. The page rebuilds the
// deck only after the final item, so no game repeats during a deck pass.
function nextIndex(count, currentIndex) {
    if (count <= 0)
        return -1;
    if (count === 1)
        return 0;
    return currentIndex >= count - 1 ? 0 : currentIndex + 1;
}
