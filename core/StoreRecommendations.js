.pragma library

function text(value) {
    return value === undefined || value === null ? "" : String(value);
}

function lower(value) {
    return text(value).toLowerCase().trim();
}

function list(value) {
    if (!value) return [];
    if (Array.isArray(value)) return value.slice(0);
    if (typeof value.toVarArray === "function") {
        try { return value.toVarArray(); } catch (e) { return []; }
    }
    return [value];
}

function normalizeToken(value) {
    return lower(value).replace(/[^a-z0-9]+/g, " ").trim();
}

function unique(items) {
    var out = [];
    var seen = {};
    for (var i = 0; i < items.length; i++) {
        var key = lower(items[i]);
        if (!key || seen[key]) continue;
        seen[key] = true;
        out.push(items[i]);
    }
    return out;
}

function franchiseSearchSeed(title) {
    // Prefer the franchise part before a subtitle separator. This keeps
    // "The Witcher 3: Wild Hunt" -> "witcher", "Kingdom Come: Deliverance"
    // -> "kingdom come", and "Naruto Shippuden: Ultimate Ninja Storm 4"
    // -> "naruto shippuden". Sequel numbers/editions are removed below.
    var raw = text(title).split(/\s*:\s*|\s+[–—]\s+/)[0];
    var words = normalizeToken(raw).split(/\s+/).filter(function(word) { return !!word; });
    var removable = {
        "windows":1, "linux":1, "mac":1, "macos":1, "pc":1, "steam":1,
        "edition":1, "standard":1, "deluxe":1, "ultimate":1, "definitive":1,
        "complete":1, "remastered":1, "remaster":1, "remake":1, "demo":1,
        "soundtrack":1, "xl":1, "xx":1, "i":1, "ii":1, "iii":1, "iv":1,
        "v":1, "vi":1, "vii":1, "viii":1, "ix":1, "x":1, "xi":1,
        "xii":1, "1":1, "2":1, "3":1, "4":1, "5":1, "6":1, "7":1,
        "8":1, "9":1, "10":1, "11":1, "12":1
    };
    var stop = { "the":1, "a":1, "an":1, "of":1, "and":1 };
    var core = [];
    for (var i = 0; i < words.length; i++) {
        var word = words[i];
        if (removable[word] || stop[word] || /^\d{1,4}$/.test(word)) continue;
        core.push(word);
        if (core.length >= 2) break;
    }
    if (!core.length) return "";
    return core.join(" ");
}

function isLikelyNonGameSearchItem(item) {
    if (!item) return true;
    var type = lower(item.type);
    if (type && type !== "game" && type !== "app") return true;
    var name = normalizeToken(item.name || item.title);
    if (!name) return true;
    var words = name.split(/\s+/);
    var reject = {
        "dlc":1, "soundtrack":1, "ost":1, "artbook":1, "demo":1,
        "playtest":1, "server":1, "tool":1, "editor":1, "benchmark":1,
        "wallpaper":1, "manual":1, "comic":1
    };
    for (var i = 0; i < words.length; i++)
        if (reject[words[i]] || /^dlc\d*$/.test(words[i])) return true;
    var joined = " " + name + " ";
    var phrases = [" season pass ", " cosplay pack ", " character pack ",
        " costume pack ", " skin pack ", " supporter pack ", " music pack ",
        " sound pack ", " digital artbook ", " digital soundtrack ",
        " expansion pack ", " soundtrack pack "];
    for (var p = 0; p < phrases.length; p++)
        if (joined.indexOf(phrases[p]) >= 0) return true;
    // Store search often lists generic "... Pack" products as games. Keep
    // actual collections (e.g. Capcom Fighting Collection) but drop obvious
    // add-on/character packs before they consume an AppDetails slot.
    if (words.length >= 2 && words[words.length - 1] === "pack") return true;
    return false;
}

function splitMetadataValues(value) {
    if (Array.isArray(value)) return value.slice(0);
    if (value && typeof value.toVarArray === "function") {
        try { return value.toVarArray(); } catch (e) { return []; }
    }
    if (value === undefined || value === null || String(value).trim() === "") return [];
    return String(value).split(/[,;|]/).map(function(item) { return item.trim(); }).filter(function(item) { return !!item; });
}

function gameMetadataList(game, listKey, scalarKey) {
    if (!game) return [];
    var values = splitMetadataValues(game[listKey]);
    // Pegasus exposes both list fields (developerList/genreList/tagList) and
    // their human-readable string counterparts (developer/genre/publisher).
    // Keep the list as primary, but use strings as a fallback for older/custom
    // data sources and QVariant wrappers that omit the list role.
    if (!values.length && scalarKey) values = splitMetadataValues(game[scalarKey]);
    return values;
}

function profile(games) {
    var p = { genres: {}, developers: {}, publishers: {}, tags: {}, collections: {},
              titles: [], titleSeeds: {}, total: 0, franchiseInfo: {}, developerInfo: {} };
    var listGames = list(games);
    for (var i = 0; i < listGames.length; i++) {
        var g = listGames[i];
        if (!g) continue;
        if (g.modelData) g = g.modelData;
        p.total++;
        // Engagement is shared by every signal below, so it is measured once
        // before the first consumer instead of inside the title branch alone.
        var played = Math.max(0, Number(g.playCount) || 0);
        var playedHours = Math.max(0, Number(g.playTime) || 0) / 3600;
        var genres = gameMetadataList(g, "genreList", "genre");
        for (var j = 0; j < genres.length; j++) {
            var genre = normalizeToken(genres[j]);
            if (genre) p.genres[genre] = (p.genres[genre] || 0) + 1;
        }
        var devs = gameMetadataList(g, "developerList", "developer");
        for (var d = 0; d < devs.length; d++) {
            var dev = normalizeToken(devs[d]);
            if (dev) p.developers[dev] = (p.developers[dev] || 0) + 1;
        }
        var pubs = gameMetadataList(g, "publisherList", "publisher");
        for (var q = 0; q < pubs.length; q++) {
            var pub = normalizeToken(pubs[q]);
            if (pub) p.publishers[pub] = (p.publishers[pub] || 0) + 1;
        }
        var tags = gameMetadataList(g, "tagList", "tags");
        for (var t = 0; t < tags.length; t++) {
            var tag = normalizeToken(tags[t]);
            if (tag) p.tags[tag] = (p.tags[tag] || 0) + 1;
        }
        var cols = list(g.collections);
        for (var c = 0; c < cols.length; c++) {
            var shortName = normalizeToken(cols[c] && cols[c].shortName);
            if (shortName) p.collections[shortName] = (p.collections[shortName] || 0) + 1;
        }
        var title = normalizeToken(g.title);
        if (title) {
            p.titles.push(title);
            var titleSeed = franchiseSearchSeed(g.title);
            if (titleSeed) {
                var engagement = played + playedHours;
                var titleWeight = 1 + Math.min(16, Math.log(engagement + 1) * 2.8);
                p.titleSeeds[titleSeed] = (p.titleSeeds[titleSeed] || 0) + titleWeight;
                // The friendly "because you play …" line needs a displayable
                // library entry per franchise, weighted toward the one the
                // player actually spent the most time in.
                var existing = p.franchiseInfo[titleSeed];
                if (!existing || engagement > existing.engagement) {
                    p.franchiseInfo[titleSeed] = {
                        seed: titleSeed,
                        title: text(g.title),
                        engagement: engagement
                    };
                }
            }
        }
        // The same displayable-entry bookkeeping for studios: match reasons
        // such as "from the makers of Hades" need the library title behind it.
        var devsForInfo = gameMetadataList(g, "developerList", "developer");
        for (var di = 0; di < devsForInfo.length; di++) {
            var devKey = normalizeToken(devsForInfo[di]);
            if (!devKey) continue;
            var devEntry = p.developerInfo[devKey];
            var devEngagement = played + playedHours;
            if (!devEntry || devEngagement > devEntry.engagement)
                p.developerInfo[devKey] = { developer: text(devsForInfo[di]), title: text(g.title), engagement: devEngagement };
        }
    }
    return p;
}

function fieldList(items, key) {
    var out = [];
    var arr = Array.isArray(items) ? items : [];
    for (var i = 0; i < arr.length; i++) {
        if (arr[i] && arr[i][key]) out.push(text(arr[i][key]));
    }
    return out;
}

// Steam Store appdetails returns movie quality variants as objects, e.g.
// { "480": "https://…", "max": "https://…" }. QML Video.source needs
// a URL string, so normalize variants once at the data boundary.
function mediaUrl(value) {
    if (typeof value === "string") return text(value);
    if (!value || typeof value !== "object") return "";
    var qualities = ["max", "1080", "720", "480", "360"];
    for (var i = 0; i < qualities.length; i++) {
        if (value[qualities[i]]) return text(value[qualities[i]]);
    }
    return "";
}

function normalizeMovies(items) {
    var out = [];
    var arr = Array.isArray(items) ? items : [];
    for (var i = 0; i < arr.length; i++) {
        var movie = arr[i] || {};
        var mp4 = mediaUrl(movie.mp4);
        var webm = mediaUrl(movie.webm);
        // Steam's current Store payload can expose adaptive manifests instead
        // of the legacy progressive mp4/webm quality maps. Keep those records
        // so the local bridge can remux them into a Qt-friendly MP4 cache.
        var hls = mediaUrl(movie.hls_h264 || movie.hls);
        var dash = mediaUrl(movie.dash_h264 || movie.dash_av1 || movie.dash);
        var stream = mp4 || webm || hls || dash;
        if (!stream) continue;
        out.push({
            name: text(movie.name),
            thumbnail: text(movie.thumbnail),
            mp4: mp4,
            webm: webm,
            hls: hls,
            dash: dash,
            url: stream,
            highlight: movie.highlight === true
        });
    }
    return out;
}

function tokenSetFromTitle(title) {
    var parts = normalizeToken(title).split(/\s+/);
    var stop = { "the":1, "a":1, "an":1, "of":1, "and":1, "edition":1, "remastered":1, "deluxe":1, "complete":1, "game":1, "collection":1, "vol":1, "volume":1, "pack":1 };
    var out = [];
    for (var i = 0; i < parts.length; i++) {
        if (parts[i].length >= 4 && !stop[parts[i]]) out.push(parts[i]);
    }
    return unique(out);
}

function contentDescriptorIds(candidate) {
    var ids = [];
    var descriptors = candidate && candidate.contentDescriptors;
    if (!descriptors) return ids;
    var raw = descriptors.ids;
    if (!Array.isArray(raw)) return ids;
    for (var i = 0; i < raw.length; i++) {
        var id = Number(raw[i]);
        if (isFinite(id) && id > 0) ids.push(id);
    }
    return ids;
}

function isAdultOrExplicit(candidate) {
    // Steam's developer-supplied content descriptors are a better signal than
    // community tags. 3 = Adult Only Sexual Content and 4 = Gratuitous Sexual
    // Content; keep ordinary mature games such as The Witcher 3 eligible.
    var ids = contentDescriptorIds(candidate);
    for (var i = 0; i < ids.length; i++) {
        if (ids[i] === 3 || ids[i] === 4) return true;
    }
    return false;
}

function isRecognizableCandidate(candidate, score) {
    if (!candidate || isAdultOrExplicit(candidate)) return false;
    var popularity = Number(candidate.recommendations && candidate.recommendations.total) || 0;
    var meta = Number(candidate.metacritic && candidate.metacritic.score) || 0;
    var value = Number(score) || 0;
    // A search result returned for one of the user's own franchise/developer
    // queries is already a useful affinity signal. Do not make its inclusion
    // depend on Steam having review counters for every AppID.
    if (Number(candidate._orbitSearchMatch) >= 55 && value >= 45) return true;
    if (candidate._orbitDirectMatch === true && value >= 30) return true;
    if (value >= 58 && (popularity >= 100 || meta >= 68)) return true;
    if (value >= 48 && popularity >= 650) return true;
    if (value >= 44 && meta >= 78 && popularity >= 60) return true;
    return false;
}

function isReasonableFallback(candidate, score) {
    if (!candidate || isAdultOrExplicit(candidate)) return false;
    var popularity = Number(candidate.recommendations && candidate.recommendations.total) || 0;
    var meta = Number(candidate.metacritic && candidate.metacritic.score) || 0;
    var value = Number(score) || 0;
    if (Number(candidate._orbitSearchMatch) >= 32 && value >= 28) return true;
    if (candidate._orbitDirectMatch === true && value >= 20) return true;
    if (value >= 30 && popularity >= 250) return true;
    if (value >= 32 && meta >= 76 && popularity >= 40) return true;
    // A single strong genre match can be admitted when it is a genuinely
    // established title, even if Steam has no Metacritic entry.
    if (value >= 28 && popularity >= 1800) return true;
    return value >= 40 && popularity >= 900;
}

function scoreSearchOrigin(candidate, query, p) {
    if (!candidate || !query || !p) return 0;
    var q = normalizeToken(query);
    if (!q) return 0;
    var best = 0;
    var qTokens = tokenSetFromTitle(q);
    var nameTokens = tokenSetFromTitle(candidate.name || candidate.title);
    var titleSeedWeight = Number((p.titleSeeds || {})[q]) || 0;
    if (titleSeedWeight > 0) {
        var overlap = 0;
        for (var i = 0; i < qTokens.length; i++)
            if (nameTokens.indexOf(qTokens[i]) >= 0) overlap++;
        if (qTokens.length > 0 && overlap === qTokens.length) best = Math.max(best, 76);
        else if (overlap > 0) best = Math.max(best, 34 + overlap * 8);
    }
    var devQuery = Number((p.developers || {})[q]) || 0;
    if (devQuery > 0) {
        var devs = candidate.developers || [];
        for (var d = 0; d < devs.length; d++)
            if (normalizeToken(devs[d]) === q) best = Math.max(best, 72);
    }
    var pubQuery = Number((p.publishers || {})[q]) || 0;
    if (pubQuery > 0) {
        var pubs = candidate.publishers || [];
        for (var u = 0; u < pubs.length; u++)
            if (normalizeToken(pubs[u]) === q) best = Math.max(best, 64);
    }
    var genreQuery = Number((p.genres || {})[q]) || 0;
    if (genreQuery > 0) {
        var genres = fieldList(candidate.genres, "description");
        for (var g = 0; g < genres.length; g++)
            if (normalizeToken(genres[g]) === q) best = Math.max(best, 30 + Math.min(12, genreQuery * 2));
    }
    return best;
}

function appDetailsEntry(payload, appid) {
    if (!payload || typeof payload !== "object") return null;
    var root = payload;
    // Accept both the bridge's direct ID-keyed response and a wrapped payload
    // returned by older helper builds/proxies.
    if (root.data && typeof root.data === "object" && !root.success) root = root.data;
    var key = String(Number(appid) || appid);
    if (root[key] && typeof root[key] === "object") return root[key];
    if (root.success !== undefined && root.data && typeof root.data === "object") return root;
    return null;
}

function scoreCandidate(candidate, p) {
    if (!candidate || !p) return 0;
    var score = 0;
    var directMatch = false;
    // reasons: displayable "why this pick" lines, ordered strongest first. A
    // recommendation card shows the first one; details can show up to three.
    var reasons = [];
    var reasonKeys = {};
    function addReason(weight, text) {
        if (!text || reasonKeys[text]) return;
        reasonKeys[text] = true;
        reasons.push({ weight: weight, text: text });
    }
    var franchiseInfo = p.franchiseInfo || {};
    var developerInfo = p.developerInfo || {};
    var genres = fieldList(candidate.genres, "description");
    var matchedGenres = [];
    for (var i = 0; i < genres.length; i++) {
        var g = normalizeToken(genres[i]);
        if (p.genres[g]) {
            score += 28 + Math.min(18, p.genres[g] * 5);
            matchedGenres.push(genres[i]);
        }
    }
    if (matchedGenres.length > 0)
        addReason(20, "Matches your " + matchedGenres.slice(0, 2).join(" & ").toLowerCase() + " taste");
    var devs = candidate.developers || [];
    for (var d = 0; d < devs.length; d++) {
        var dev = normalizeToken(devs[d]);
        if (p.developers[dev]) { score += 34 + Math.min(16, p.developers[dev] * 4); directMatch = true; }
    }
    var pubs = candidate.publishers || [];
    for (var q = 0; q < pubs.length; q++) {
        var pub = normalizeToken(pubs[q]);
        if (p.publishers[pub]) { score += 22 + Math.min(12, p.publishers[pub] * 3); directMatch = true; }
    }
    var candidateTokens = tokenSetFromTitle(candidate.name);
    var bestTitleOverlap = 0;
    var bestSeed = "";
    var titleSeeds = p.titleSeeds || {};
    var candidateSeed = franchiseSearchSeed(candidate.name);
    var exactFranchiseMatch = false;
    for (var seed in titleSeeds) {
        if (!Object.prototype.hasOwnProperty.call(titleSeeds, seed)) continue;
        var seedTokens = tokenSetFromTitle(seed);
        var overlap = 0;
        for (var st = 0; st < seedTokens.length; st++) {
            if (candidateTokens.indexOf(seedTokens[st]) >= 0) overlap++;
        }
        if (overlap > bestTitleOverlap) { bestTitleOverlap = overlap; bestSeed = seed; }
        if (candidateSeed && candidateSeed === seed) {
            bestTitleOverlap = Math.max(bestTitleOverlap, 3);
            bestSeed = seed;
            exactFranchiseMatch = true;
        }
    }
    // Franchise-level overlap matters much more than a generic genre match.
    // Example: Mortal Kombat XL should strongly surface Mortal Kombat 11,
    // not merely unrelated action/fighting compilations.
    if (exactFranchiseMatch) {
        score += 72 + Math.min(18, (bestTitleOverlap - 3) * 8);
        directMatch = true;
    }
    else if (bestTitleOverlap >= 2) {
        score += 48 + Math.min(24, (bestTitleOverlap - 2) * 8);
        directMatch = true;
    }
    else if (bestTitleOverlap === 1)
        score += 5;

    var recs = candidate.recommendations && Number(candidate.recommendations.total);
    if (isFinite(recs) && recs > 0)
        score += Math.min(28, Math.log(recs + 1) * 4.0);
    var meta = candidate.metacritic && Number(candidate.metacritic.score);
    if (isFinite(meta) && meta > 0)
        score += Math.min(14, meta / 8);

    // Popularity guard: keep the default pool recognisable without making
    // popularity overpower library similarity.
    if (candidate.recommendations && Number(candidate.recommendations.total) >= 1000)
        score += 5;
    candidate._orbitDirectMatch = directMatch;
    candidate._orbitScore = score;
    candidate._orbitFranchiseSeed = exactFranchiseMatch ? (candidateSeed || bestSeed) : "";

    // ---- Human-readable match reasons -------------------------------------
    // Direct evidence beats generic signals; engagement decides ties, so the
    // reason shown is the library entry the player actually invested in.
    if (bestSeed && franchiseInfo[bestSeed])
        addReason(100 + Math.min(60, franchiseInfo[bestSeed].engagement),
                  "Because you play " + franchiseInfo[bestSeed].title);
    var bestDev = null;
    for (var bd = 0; bd < devs.length; bd++) {
        var devKey2 = normalizeToken(devs[bd]);
        var info = developerInfo[devKey2];
        if (info && (!bestDev || info.engagement > bestDev.engagement)) bestDev = info;
    }
    if (bestDev)
        addReason(84 + Math.min(40, bestDev.engagement),
                  "From the makers of " + bestDev.title);
    if (matchedGenres.length > 0)
        addReason(20, "Matches your " + matchedGenres.slice(0, 2).join(" & ").toLowerCase() + " taste");
    reasons.sort(function(a, b) { return b.weight - a.weight; });
    candidate._orbitReasons = reasons.slice(0, 3).map(function(r) { return r.text; });
    return score;
}

function randomUnit(randomFn) {
    var value = randomFn ? Number(randomFn()) : Math.random();
    if (!isFinite(value)) value = 0.5;
    return Math.max(0, Math.min(0.999999999, value));
}

function shuffle(items, randomFn) {
    var out = items.slice(0);
    for (var i = out.length - 1; i > 0; i--) {
        var j = Math.floor(randomUnit(randomFn) * (i + 1));
        var tmp = out[i];
        out[i] = out[j];
        out[j] = tmp;
    }
    return out;
}

function sortCandidates(items, randomFn) {
    // Weighted random permutation: relevance still drives the odds, but titles
    // within a broad high-quality band are allowed to move between sessions.
    // The old implementation shuffled only scores within 12 points, which
    // meant most real catalogues returned the same first dozen games forever.
    var source = items.slice(0);
    if (source.length < 2) return source;
    var best = -Infinity;
    for (var i = 0; i < source.length; i++)
        best = Math.max(best, Number(source[i] && source[i]._orbitScore) || 0);

    var ranked = [];
    for (var j = 0; j < source.length; j++) {
        var item = source[j];
        var score = Number(item && item._orbitScore) || 0;
        var delta = Math.max(0, best - score);
        // Scores more than ~55 points below the best are strongly disfavoured,
        // not discarded: popularity/metadata can still provide useful variety.
        var weight = Math.exp(-Math.min(delta, 55) / 26);
        var roll = Math.max(0.000000001, randomUnit(randomFn));
        var key = -Math.log(roll) / weight;
        ranked.push({ item: item, key: key, score: score });
    }
    ranked.sort(function(a, b) {
        if (a.key !== b.key) return a.key - b.key;
        return b.score - a.score;
    });
    return ranked.map(function(row) { return row.item; });
}

function arrangeDeck(items, randomFn) {
    // Final deck composition, run after the weighted ranking. Direct franchise/
    // studio matches lead the deck, then every other pick, with at most two
    // games from the same franchise so a series cannot crowd out the rest of
    // the player's taste. The 2-per-franchise cap applies to the seed string,
    // so distinct series from one publisher still get their slots.
    var pool = sortCandidates(items, randomFn);
    if (pool.length < 3) return pool;
    var direct = [];
    var rest = [];
    for (var i = 0; i < pool.length; i++) {
        var item = pool[i];
        if (item._orbitDirectMatch === true || Number(item._orbitSearchMatch) >= 55)
            direct.push(item);
        else
            rest.push(item);
    }
    var out = [];
    var seenNames = {};
    var perFranchise = {};
    function admit(candidate) {
        var nameKey = normalizeToken(candidate.name);
        if (!nameKey || seenNames[nameKey]) return false;
        var seed = String(candidate._orbitFranchiseSeed || "");
        if (seed) {
            var count = perFranchise[seed] || 0;
            if (count >= 2) return false;
            perFranchise[seed] = count + 1;
        }
        seenNames[nameKey] = true;
        out.push(candidate);
        return true;
    }
    for (var d = 0; d < direct.length && out.length < 12; d++)
        admit(direct[d]);
    for (var r = 0; r < rest.length && out.length < 12; r++)
        admit(rest[r]);
    // If the cap or dedupe starved the deck, top it back up from the leftovers.
    if (out.length < Math.min(12, pool.length)) {
        for (var f = 0; f < pool.length && out.length < 12; f++)
            admit(pool[f]);
    }
    return out;
}

function isMainGame(data) {
    if (!data) return false;
    var type = lower(data.type);
    // Store search/featured records commonly call sellable games "app",
    // while appdetails usually returns "game". Ignore DLC/demo/other types.
    return type === "game" || type === "app" || type === "";
}

function plainDescription(value) {
    return text(value)
        .replace(/<\s*br\s*\/?\s*>/gi, "\n")
        .replace(/<\/\s*(p|div|h[1-6]|li)\s*>/gi, "\n\n")
        .replace(/<[^>]*>/g, " ")
        .replace(/&nbsp;/gi, " ")
        .replace(/&amp;/gi, "&")
        .replace(/&quot;/gi, '"')
        .replace(/&#0?39;/gi, "'")
        .replace(/&lt;/gi, "<")
        .replace(/&gt;/gi, ">")
        .replace(/[ \t]+/g, " ")
        .replace(/\n[ \t]+/g, "\n")
        .replace(/\n{3,}/g, "\n\n")
        .trim();
}

function toRecommendation(data, source) {
    if (!data || !data.steam_appid || !isMainGame(data) || isLikelyNonGameSearchItem({ type: data.type, name: data.name })) return null;
    var shortDescription = plainDescription(data.short_description || "");
    var detailedDescription = plainDescription(data.about_the_game || data.detailed_description || data.short_description || "");
    return {
        id: Number(data.steam_appid),
        title: text(data.name),
        name: text(data.name),
        type: text(data.type),
        shortDescription: shortDescription,
        description: detailedDescription,
        detailedDescription: detailedDescription,
        headerImage: text(data.header_image || data.capsule_image || ""),
        background: text(data.background || data.background_raw || ""),
        // Steam's library portrait is the correct 2:3 source for Orbit's
        // recommendation cards. Newer titles may use a hashed asset path, so
        // the QML card treats this as a preferred source with a graceful
        // fallback to the store header/background.
        portraitImage: "https://shared.steamstatic.com/store_item_assets/steam/apps/" + Number(data.steam_appid) + "/library_600x900_2x.jpg",
        portraitCandidates: [
            "https://shared.steamstatic.com/store_item_assets/steam/apps/" + Number(data.steam_appid) + "/library_600x900_2x.jpg",
            "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/" + Number(data.steam_appid) + "/library_600x900_2x.jpg",
            "https://cdn.akamai.steamstatic.com/steam/apps/" + Number(data.steam_appid) + "/library_600x900.jpg"
        ],
        developers: Array.isArray(data.developers) ? data.developers.slice(0) : [],
        publishers: Array.isArray(data.publishers) ? data.publishers.slice(0) : [],
        genres: Array.isArray(data.genres) ? data.genres.slice(0) : [],
        categories: Array.isArray(data.categories) ? data.categories.slice(0) : [],
        platforms: data.platforms || {},
        supportedLanguages: plainDescription(data.supported_languages || ""),
        contentDescriptors: data.content_descriptors || {},
        releaseDate: data.release_date || {},
        metacritic: data.metacritic || {},
        recommendations: data.recommendations || {},
        screenshots: Array.isArray(data.screenshots) ? data.screenshots.slice(0) : [],
        movies: normalizeMovies(data.movies),
        price: data.price_overview || null,
        isFree: data.is_free === true,
        website: text(data.website || ""),
        storeUrl: "https://store.steampowered.com/app/" + Number(data.steam_appid) + "/",
        source: source || "Steam",
        _orbitScore: 0
    };
}

function canonicalLibraryTitle(value) {
    var raw = text(value).replace(/[\[\(][^\]\)]*[\]\)]/g, " ");
    var n = normalizeToken(raw);
    var parts = n.split(/\s+/);
    var ignored = {
        "steam":1, "lutris":1, "wine":1, "windows":1, "linux":1, "mac":1,
        "macos":1, "pc":1, "gog":1, "epic":1, "edition":1,
        "definitive":1, "deluxe":1, "complete":1, "goty":1
    };
    var kept = [];
    for (var i = 0; i < parts.length; i++)
        if (parts[i] && !ignored[parts[i]]) kept.push(parts[i]);
    return kept.join(" ");
}

function valueFromExtra(extra, keys) {
    if (!extra) return "";
    for (var i = 0; i < keys.length; i++) {
        var key = keys[i];
        var value = extra[key];
        if ((value === undefined || value === null) && typeof extra.get === "function") {
            try { value = extra.get(key); } catch (e) { value = ""; }
        }
        if (Array.isArray(value) && value.length) value = value[0];
        if (value !== undefined && value !== null && String(value).trim() !== "") return String(value);
    }
    return "";
}

function isInLibrary(candidate, games) {
    if (!candidate) return false;
    var targetId = Number(candidate.id || candidate.steam_appid) || 0;
    var targetName = canonicalLibraryTitle(candidate.name || candidate.title);
    var entries = list(games);
    var idKeys = ["steam-app-id", "steam_app_id", "steamappid", "steamAppId", "steam-appid", "appid", "steamid"];
    for (var i = 0; i < entries.length; i++) {
        var game = entries[i];
        if (!game) continue;
        if (game.modelData) game = game.modelData;
        var extra = game.extra || {};
        var appId = valueFromExtra(extra, idKeys);
        if (targetId > 0 && appId && Number(appId) === targetId) return true;

        var names = [game.title, game.name, game.sortTitle, game.displayName];
        if (game.metadata) {
            names.push(game.metadata.title);
            names.push(game.metadata.name);
        }
        for (var n = 0; n < names.length; n++) {
            var libraryTitle = canonicalLibraryTitle(names[n]);
            if (!targetName || !libraryTitle) continue;
            // Exact canonical titles avoid hiding distinct sequels/spinoffs
            // that merely add a year or subtitle (e.g. "Game" vs "Game 2002").
            // Platform/edition tags are already stripped by canonicalLibraryTitle.
            if (libraryTitle === targetName) return true;
        }
    }
    return false;
}


function mergeRecentHistory(serverIds, localIds, limit) {
    var merged = [];
    var server = Array.isArray(serverIds) ? serverIds : [];
    var local = Array.isArray(localIds) ? localIds : [];
    function validId(value) {
        var id = Number(value) || 0;
        return id > 0 && Math.floor(id) === id ? id : 0;
    }
    for (var i = 0; i < server.length; i++) {
        var id = validId(server[i]);
        if (id && merged.indexOf(id) < 0) merged.push(id);
    }
    // Local records may have been shown since the last bridge write completed.
    // Move them to the chronological tail, rather than leaving duplicates at
    // their older server position; otherwise slice(-N) can miss the newest IDs.
    for (var j = 0; j < local.length; j++) {
        var localId = validId(local[j]);
        if (!localId) continue;
        var oldIndex = merged.indexOf(localId);
        if (oldIndex >= 0) merged.splice(oldIndex, 1);
        merged.push(localId);
    }
    var cap = Math.max(1, Number(limit) || 600);
    return merged.slice(-cap);
}

function dedupeById(items) {
    var out = [];
    var seen = {};
    for (var i = 0; i < items.length; i++) {
        var item = items[i];
        if (!item || !item.id || seen[item.id]) continue;
        seen[item.id] = true;
        out.push(item);
    }
    return out;
}

function selectCandidateIds(personalizedGroups, featuredGroups, limit, excludedIds, randomFn) {
    var merged = [];
    var seen = {};
    var excluded = {};
    var excludedList = Array.isArray(excludedIds) ? excludedIds : [];
    for (var e = 0; e < excludedList.length; e++) {
        var excludedId = Number(excludedList[e]) || 0;
        if (excludedId) excluded[excludedId] = true;
    }
    var cap = Math.max(1, Number(limit) || 36);
    function add(id) {
        id = Number(id) || 0;
        if (!id || seen[id] || excluded[id]) return;
        seen[id] = true;
        merged.push(id);
    }

    // Preserve the best hit from every taste-derived query as an anchor. The
    // remainder is sampled from a wide prefix so we get variety without losing
    // direct franchise/developer relevance (e.g. Mortal Kombat 11).
    var preparedPersonalized = [];
    for (var p = 0; p < personalizedGroups.length; p++)
        preparedPersonalized.push((personalizedGroups[p] || []).slice(0, 50));
    for (var anchorRank = 0; anchorRank < 2; anchorRank++) {
        var anchorOrder = shuffle(preparedPersonalized.map(function(_v, index) { return index; }), randomFn);
        for (var ao = 0; ao < anchorOrder.length; ao++) {
            var anchorGroup = preparedPersonalized[anchorOrder[ao]] || [];
            if (anchorRank < anchorGroup.length) add(anchorGroup[anchorRank]);
            if (merged.length >= cap) return merged;
        }
    }
    var preparedRemainders = [];
    for (var rp = 0; rp < preparedPersonalized.length; rp++)
        preparedRemainders.push(shuffle(preparedPersonalized[rp].slice(2), randomFn));
    for (var rank = 0; rank < 48; rank++) {
        var order = shuffle(preparedRemainders.map(function(_v2, index2) { return index2; }), randomFn);
        for (var oi = 0; oi < order.length; oi++) {
            var pg = order[oi];
            var personalized = preparedRemainders[pg] || [];
            if (rank < personalized.length) add(personalized[rank]);
            if (merged.length >= cap) return merged;
        }
    }

    var preparedFeatured = [];
    for (var f = 0; f < featuredGroups.length; f++)
        preparedFeatured.push((featuredGroups[f] || []).slice(0, 60));
    // Keep one leading result from each Steam featured category before sampling
    // the rest, so a thin personalized search can still produce a full deck.
    for (var featuredAnchor = 0; featuredAnchor < 1; featuredAnchor++) {
        for (var fa = 0; fa < preparedFeatured.length; fa++) {
            if (preparedFeatured[fa].length) add(preparedFeatured[fa][featuredAnchor]);
            if (merged.length >= cap) return merged;
        }
    }
    var shuffledFeatured = [];
    for (var sf = 0; sf < preparedFeatured.length; sf++)
        shuffledFeatured.push(shuffle(preparedFeatured[sf].slice(1), randomFn));
    for (var featuredRank = 0; featuredRank < 59; featuredRank++) {
        var fOrder = shuffle(shuffledFeatured.map(function(_v3, index3) { return index3; }), randomFn);
        for (var fo = 0; fo < fOrder.length; fo++) {
            var fg = fOrder[fo];
            var featured = shuffledFeatured[fg] || [];
            if (featuredRank < featured.length) add(featured[featuredRank]);
            if (merged.length >= cap) return merged;
        }
    }
    return merged;
}

function topSeedQueries(p, offset, randomFn) {
    var out = [];
    var genericTerms = {
        "action":1, "adventure":1, "arcade":1, "fighting":1, "indie":1,
        "simulation":1, "strategy":1, "casual":1, "racing":1, "sports":1,
        "puzzle":1, "horror":1, "platformer":1, "role playing":1,
        "multiplayer":1, "free to play":1, "survival":1, "fps":1
    };
    function pairsFrom(map, allowSingle) {
        var pairs = [];
        for (var key in (map || {})) {
            if (!Object.prototype.hasOwnProperty.call(map, key)) continue;
            var normalized = normalizeToken(key);
            if (!normalized || genericTerms[normalized]) continue;
            if (!allowSingle && normalized.split(/\s+/).length < 2) continue;
            pairs.push({ key: normalized, weight: Math.max(1, Number(map[key]) || 1) });
        }
        pairs.sort(function(a, b) {
            if (b.weight !== a.weight) return b.weight - a.weight;
            return a.key.localeCompare(b.key);
        });
        return pairs;
    }
    function weightedFromPairs(pairs, count, excluded) {
        var pool = pairs.filter(function(pair) { return !excluded[pair.key]; });
        var picked = [];
        while (pool.length && picked.length < count) {
            var total = 0;
            for (var i = 0; i < pool.length; i++) total += pool[i].weight;
            var roll = randomUnit(randomFn) * total;
            var chosen = pool.length - 1;
            for (var j = 0; j < pool.length; j++) {
                roll -= pool[j].weight;
                if (roll < 0) { chosen = j; break; }
            }
            var item = pool.splice(chosen, 1)[0];
            excluded[item.key] = true;
            picked.push(item.key);
        }
        return picked;
    }

    // Spend most of the query budget on game/franchise names, not generic
    // one-word tags such as "indie", "adventure" or "arcade". Keep the four
    // most-engaged franchises stable; randomize the remaining title seeds so
    // every visit explores a different slice of the player's actual library.
    var used = {};
    var titlePairs = pairsFrom(p.titleSeeds, true);
    var pinnedTitles = Math.min(4, titlePairs.length);
    for (var t = 0; t < pinnedTitles; t++) {
        out.push(titlePairs[t].key);
        used[titlePairs[t].key] = true;
    }
    // Search up to fourteen distinct library franchises per wave. On a normal
    // small Pegasus library this covers every title-derived franchise seed;
    // very large libraries keep the four most-engaged and sample the rest.
    out = out.concat(weightedFromPairs(titlePairs.slice(pinnedTitles), 10, used));

    // Developer and publisher searches are useful secondary signals, but must
    // never displace the core franchise queries when a library has many games.
    var developerPairs = pairsFrom(p.developers, true);
    var publisherPairs = pairsFrom(p.publishers, true);
    if (out.length < 14)
        out = out.concat(weightedFromPairs(developerPairs, 1, used));
    if (out.length < 14)
        out = out.concat(weightedFromPairs(publisherPairs, 1, used));

    // Small libraries may have fewer than fourteen distinct franchises. Fill the
    // remaining slots with multi-word, non-generic genres/tags only; never use
    // broad single words (notably "indie") as standalone Steam queries.
    if (out.length < 14)
        out = out.concat(weightedFromPairs(pairsFrom(p.genres, false), 14 - out.length, used));
    if (out.length < 14)
        out = out.concat(weightedFromPairs(pairsFrom(p.tags, false), 14 - out.length, used));
    if (out.length < 14) {
        var titleAliases = [];
        var rawTitles = Array.isArray(p.titles) ? p.titles : [];
        for (var a = 0; a < rawTitles.length; a++) {
            var alias = franchiseSearchSeed(rawTitles[a]);
            if (alias && !used[alias]) titleAliases.push(alias);
        }
        out = out.concat(shuffle(unique(titleAliases), randomFn).slice(0, 14 - out.length));
    }

    out = shuffle(unique(out).slice(0, 14), randomFn);
    var shift = Math.max(0, Number(offset) || 0);
    if (out.length > 1 && shift > 0) {
        shift = shift % out.length;
        out = out.slice(shift).concat(out.slice(0, shift));
    }
    return out;
}
