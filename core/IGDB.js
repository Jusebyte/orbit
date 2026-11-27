// Reads IGDB values supplied in Pegasus custom x-* metadata.
// The parser accepts the common hyphen/underscore spellings and both scalar
// and one-item-list metadata representations.
function scalar(value) {
    if (value === undefined || value === null || value === "") return null;
    if (typeof value === "object" && typeof value.length === "number")
        return value.length ? value[0] : null;
    if (typeof value === "object" && value.value !== undefined)
        return value.value;
    return value;
}

function firstValue(extra, keys) {
    if (!extra) return null;
    for (var i = 0; i < keys.length; i++) {
        var value = scalar(extra[keys[i]]);
        if (value !== null && value !== undefined && value !== "") return value;
    }
    return null;
}

function numberValue(value) {
    if (value === null || value === undefined) return null;
    var cleaned = String(value).replace("%", "").replace(",", ".").trim();
    var n = Number(cleaned);
    return isFinite(n) ? n : null;
}

function ratingInfo(game) {
    if (!game) return null;
    var extra = game.extra || {};

    var aggregated = firstValue(extra, [
        "igdb-aggregated-rating", "igdb_aggregated_rating",
        "igdb-aggregated-rating-score", "igdb_critic_rating",
        "igdb-critic-rating", "igdb-score", "igdb_score",
        "aggregated-rating", "aggregated_rating", "igdbAggregatedRating"
    ]);
    var community = firstValue(extra, [
        "igdb-rating", "igdb_rating", "igdb-user-rating",
        "igdb_user_rating", "igdb-community-rating", "igdb-community-score", "igdbRating"
    ]);

    var aggregatedScore = numberValue(aggregated);
    var communityScore = numberValue(community);
    var score = aggregatedScore !== null ? aggregatedScore : communityScore;
    var kind = aggregatedScore !== null ? "CRITIC" : "COMMUNITY";
    if (score === null && game.rating !== undefined && game.rating !== null) {
        var builtIn = Number(game.rating);
        if (isFinite(builtIn) && builtIn >= 0 && builtIn <= 1) {
            score = builtIn * 100;
            kind = "RATING";
        } else if (isFinite(builtIn) && builtIn > 1 && builtIn <= 100) {
            score = builtIn;
            kind = "RATING";
        }
    }
    if (score === null || score < 0 || score > 100) return null;

    var countRaw = aggregatedScore !== null
        ? firstValue(extra, [
            "igdb-aggregated-rating-count", "igdb_aggregated_rating_count",
            "igdb-aggregated-count", "igdb_aggregated_count", "aggregated-rating-count", "aggregated_rating_count"
          ])
        : firstValue(extra, [
            "igdb-rating-count", "igdb_rating_count",
            "igdb-community-rating-count", "igdb_community_rating_count", "rating-count", "rating_count"
          ]);
    var count = numberValue(countRaw);
    if (count === null || count < 0) count = 0;

    return {
        score: score,
        rounded: Math.round(score),
        count: Math.round(count),
        kind: kind
    };
}
