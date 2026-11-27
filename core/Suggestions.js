// Small, pure helpers shared by the Suggestions page and its regression tests.
// Pegasus' `missing` flag is only populated when Show Missing Games is enabled.
function isMissing(game) {
    return !!game && game.missing === true;
}

function isUnplayed(game) {
    return !!game && Number(game.playCount || 0) === 0 && !isMissing(game);
}

function ratingScore(game) {
    if (!game) return 0;
    var value = Number(game.rating);
    if (!isFinite(value) || value <= 0) return 0;
    if (value <= 1) return Math.round(value * 100);
    return Math.max(0, Math.min(100, Math.round(value)));
}

function ratingLabel(game) {
    var score = ratingScore(game);
    return score > 0 ? (score / 10).toFixed(1) + "/10" : "Unrated";
}
