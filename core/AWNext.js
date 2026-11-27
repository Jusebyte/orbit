.pragma library

function text(value) {
    return value === undefined || value === null ? "" : String(value);
}

function firstLaunchPath(game) {
    if (!game || !game.files)
        return "";

    var files = game.files;
    var list = [];
    try {
        if (typeof files.toVarArray === "function")
            list = files.toVarArray();
        else if (typeof files.count === "number" && typeof files.get === "function") {
            for (var i = 0; i < files.count; i++)
                list.push(files.get(i));
        } else if (Array.isArray(files))
            list = files;
        else if (files.path)
            return text(files.path);
    } catch (e) {
        return "";
    }

    for (var j = 0; j < list.length; j++) {
        if (list[j] && list[j].path)
            return text(list[j].path);
    }
    return "";
}

function extraValue(extra, keys) {
    if (!extra)
        return "";
    for (var i = 0; i < keys.length; i++) {
        var value = extra[keys[i]];
        if (value !== undefined && value !== null && String(value).length > 0)
            return value;
    }
    return "";
}

function buildRequest(game) {
    if (!game || !game.title)
        return null;

    var request = { name: text(game.title) };
    var exe = firstLaunchPath(game);
    if (exe)
        request.exe = exe;

    var extra = game.extra || null;
    var launchOptions = extraValue(extra, ["launch-options", "launchOptions", "launch_options"]);
    if (launchOptions)
        request.launchOptions = text(launchOptions);

    var appId = extraValue(extra, ["steam-app-id", "steamAppId", "steam_app_id", "appid"]);
    if (appId !== "") {
        var number = Number(appId);
        if (isFinite(number) && number > 0)
            request.steamAppId = Math.floor(number);
    }
    return request;
}

function parseReply(value) {
    if (!value || value.cmd !== "bridge-game")
        return { ok: false, error: "Unexpected response from Achievement Watcher Next." };
    if (value.found !== true || !value.game)
        return { ok: false, error: "Achievement Watcher Next did not find a matching game." };
    var game = value.game;
    if (!Array.isArray(game.achievements))
        return { ok: false, error: "The matched game did not include an achievement list." };
    var total = Number(game.total);
    var unlocked = Number(game.unlocked);
    return {
        ok: true,
        game: {
            id: text(game.id),
            name: text(game.name),
            total: isFinite(total) ? Math.max(0, total) : game.achievements.length,
            unlocked: isFinite(unlocked) ? Math.max(0, unlocked) : game.achievements.filter(function(a) { return a && a.unlocked === true; }).length,
            achievements: game.achievements
        }
    };
}

function isUnlockForGame(event, gameId) {
    return !!event && !!gameId && text(event.appID) === text(gameId);
}

function hasNewUnlock(status, lastSequence, gameId) {
    if (!status || !gameId)
        return false;
    var last = Number(lastSequence) || 0;
    var events = Array.isArray(status.events) ? status.events : [];
    for (var i = 0; i < events.length; i++) {
        var item = events[i];
        if (item && Number(item.seq) > last && isUnlockForGame(item.event, gameId))
            return true;
    }
    // Compatibility with helper versions that exposed only the latest event.
    return events.length === 0 && Number(status.eventSeq) > last
            && isUnlockForGame(status.event, gameId);
}

function progressLabel(achievement) {
    if (!achievement || !achievement.progress)
        return "";
    var current = Number(achievement.progress.current);
    var max = Number(achievement.progress.max);
    if (!isFinite(current) || !isFinite(max) || max <= 0)
        return "";
    return Math.max(0, current) + " / " + max;
}

function filterAchievements(achievements, mode) {
    var list = Array.isArray(achievements) ? achievements : [];
    if (mode !== "unlocked" && mode !== "locked")
        return list.slice(0);
    return list.filter(function(item) {
        var unlocked = !!(item && item.unlocked === true);
        return mode === "unlocked" ? unlocked : !unlocked;
    });
}

function completionPercent(total, unlocked) {
    var t = Number(total);
    var u = Number(unlocked);
    if (!isFinite(t) || t <= 0 || !isFinite(u) || u < 0)
        return 0;
    return Math.max(0, Math.min(100, Math.round((u / t) * 100)));
}

function rarityLabel(achievement) {
    if (!achievement || achievement.rarity === undefined || achievement.rarity === null)
        return "";
    var value = Number(achievement.rarity);
    return isFinite(value) ? value.toFixed(1) + "% rarity" : "";
}

function unlockDate(timestamp) {
    var seconds = Number(timestamp);
    if (!isFinite(seconds) || seconds <= 0)
        return "";
    var d = new Date(seconds * 1000);
    if (isNaN(d.getTime()))
        return "";
    return d.toLocaleDateString();
}
