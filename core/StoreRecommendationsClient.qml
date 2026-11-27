import QtQuick 2.15
import "StoreRecommendations.js" as Recs

Item {
    id: client
    visible: false
    width: 0
    height: 0

    property bool loading: false
    property string status: ""
    property string requestWarning: ""
    property var recommendations: []
    property var profile: null
    property int generation: 0
    property int detailGeneration: 0
    property var pendingIds: []
    property var fetched: ({})
    property var searchOrigins: ({})
    property var trailerCache: ({})
    property var trailerRequests: ({})
    // Steam appdetails is an individual request per AppID and the bridge paces
    // it conservatively. Small batches make useful picks visible sooner without
    // increasing upstream concurrency or triggering storefront throttling.
    property int maxDetails: 72
    property int batchSize: 4
    property int pageOffset: 0
    property int targetCount: 20
    // Keep a rolling exclusion window so an explicit Refresh replaces the
    // current 20 instead of merely reordering the same titles.
    property var recentlyShownIds: []
    property var relaxedRecommendations: []
    // Keep the previous deck visible during a refresh. New candidates are staged
    // independently and replace it only as soon as the first valid batch arrives.
    property var previousRecommendations: []
    property var workingRecommendations: []
    property var freshRecommendationIds: []
    property int historyLimit: 1000
    property string pageContext: "recommendations"
    property double lastLoadStartedAt: 0
    property int searchQueriesCompleted: 0
    property int searchCandidateIds: 0
    property int searchRawResults: 0
    property int searchFilteredNonGames: 0
    property int searchFailures: 0
    property int pendingDetailsTotal: 0
    property int checkedDetails: 0
    property int successfulDetails: 0
    property int failedDetails: 0
    property int unavailableDetails: 0
    property int unsupportedDetails: 0
    property int ownedDetails: 0
    property int explicitDetails: 0
    property int rejectedCandidates: 0
    property var lastDiagnostics: null
    property var logRequests: []
    // Track every live XHR independently of Qt's ontimeout delivery. Qt 5.15
    // can occasionally leave a completed local response without dispatching
    // the expected callback; the watchdog below guarantees the recommendation
    // pipeline cannot remain in `loading` forever.
    property var activeHttpRequests: []
    property double lastPipelineProgressAt: 0
    property int consecutiveDetailFailures: 0
    property string helperBaseUrl: "http://127.0.0.1:8765"

    signal detailReady(var recommendation)
    signal trailerReady(var appid, string url, string error)

    // Diagnostics are written by the local bridge to one private rotating file
    // (~/.local/state/orbit/logs/orbit.log). Logging is fire-and-forget and
    // must never block or fail a recommendation request.
    function writeLog(event, details, level) {
        try {
            var xhr = new XMLHttpRequest();
            xhr.open("POST", helperBaseUrl + "/client-log");
            xhr.setRequestHeader("Content-Type", "application/json; charset=utf-8");
            xhr.timeout = 1600;
            logRequests = logRequests.concat([xhr]);
            function releaseLogRequest() {
                var pending = logRequests.slice(0);
                var index = pending.indexOf(xhr);
                if (index >= 0) pending.splice(index, 1);
                logRequests = pending;
            }
            xhr.onreadystatechange = function() {
                if (xhr.readyState === XMLHttpRequest.DONE) releaseLogRequest();
            };
            xhr.onerror = releaseLogRequest;
            xhr.ontimeout = releaseLogRequest;
            xhr.send(JSON.stringify({
                event: String(event || "unknown"),
                level: String(level || "INFO"),
                details: details || {}
            }));
        } catch (e) {
            // No recursive logging here: the bridge may be offline.
        }
    }

    function json(xhr, endpoint, gen) {
        try { return JSON.parse(xhr.responseText || "{}"); }
        catch (e) {
            writeLog("request_json_parse_failed", { endpoint: String(endpoint || "").split("?")[0],
                generation: gen, message: String(e) }, "ERROR");
            return null;
        }
    }

    function isRateLimitError(message) {
        return /HTTP\s*(403|429)|rate.?limit|temporarily rate-limited|cooldown/i.test(String(message || ""));
    }

    function gamesArray() {
        try {
            // Pegasus documents api.allGames as an ItemModel with toVarArray().
            if (api.allGames && typeof api.allGames.toVarArray === "function")
                return api.allGames.toVarArray();
            var out = [];
            if (api.allGames && typeof api.allGames.count === "number") {
                for (var i = 0; i < api.allGames.count; i++) {
                    var game = api.allGames.get(i);
                    if (game) out.push(game);
                }
            }
            return out;
        } catch (e) {
            writeLog("pegasus_library_read_failed", { page: pageContext, message: String(e) }, "ERROR");
            return [];
        }
    }

    function removeActiveRequest(xhr) {
        var pending = activeHttpRequests.slice(0);
        for (var i = pending.length - 1; i >= 0; i--) {
            if (pending[i] && pending[i].xhr === xhr) pending.splice(i, 1);
        }
        activeHttpRequests = pending;
    }

    function recoverStalledPipeline(gen, message) {
        if (gen !== generation) return;
        pendingIds = [];
        loading = false;
        if (previousRecommendations.length > 0)
            recommendations = previousRecommendations.slice(0);
        status = "Recommendation loading stopped safely: " + String(message || "request callback did not complete")
            + " · previous picks were kept. Press Refresh to retry.";
        writeLog("recommendation_pipeline_recovered", { page: pageContext, generation: gen,
            resultCount: recommendations.length, message: String(message || "request callback did not complete") }, "ERROR");
    }

    function checkRequestWatchdog() {
        var now = Date.now();
        var pending = activeHttpRequests.slice(0);
        for (var i = 0; i < pending.length; i++) {
            var entry = pending[i];
            if (!entry || !entry.expire || entry.completed) continue;
            if (now - entry.startedAt >= entry.watchdogMs)
                entry.expire("Orbit's local request did not complete within " + Math.round(entry.watchdogMs / 1000) + " seconds.");
        }
        // Catch a logic path that has set loading=true but forgot to schedule
        // another request (or exited a callback unexpectedly).
        if (loading && activeHttpRequests.length === 0 && lastPipelineProgressAt > 0
                && now - lastPipelineProgressAt > 25000) {
            recoverStalledPipeline(generation, "the recommendation pipeline made no progress for 25 seconds");
        }
    }

    Timer {
        id: requestWatchdog
        interval: 1000
        repeat: true
        running: true
        onTriggered: client.checkRequestWatchdog()
    }

    function requestJson(path, gen, onSuccess, onFailure, method, body) {
        var xhr = new XMLHttpRequest();
        var completed = false;
        var requestMethod = method || "GET";
        var isAppDetails = path.indexOf("/steam/appdetails") >= 0;
        var requestTimeout = isAppDetails ? 25000
            : path.indexOf("/steam/trailer") >= 0 ? 50000 : 18000;
        var watchdogTimeout = requestTimeout + 5000;
        var startedAt = Date.now();
        var headersLogged = false;
        var bodyLogged = false;
        function stale() { return gen >= 0 && gen !== generation; }
        function release() {
            client.removeActiveRequest(xhr);
            client.lastPipelineProgressAt = Date.now();
        }
        function dispatchFailure(message) {
            if (!onFailure) return;
            try {
                onFailure(message);
            } catch (callbackError) {
                client.writeLog("request_failure_callback_failed", {
                    endpoint: String(path).split("?")[0], generation: gen,
                    message: String(callbackError)
                }, "ERROR");
                client.recoverStalledPipeline(gen, "failure callback error: " + String(callbackError));
            }
        }
        function fail(message, abortRequest) {
            if (completed) return;
            completed = true;
            release();
            if (abortRequest) {
                try { xhr.abort(); } catch (ignoreAbort) {}
            }
            if (stale()) return;
            client.writeLog("request_failed", {
                endpoint: String(path).split("?")[0], generation: gen,
                durationMs: Date.now() - startedAt,
                message: String(message || "request failed")
            }, "WARNING");
            dispatchFailure(message);
        }
        xhr.open(requestMethod, helperBaseUrl + path);
        if (requestMethod === "POST")
            xhr.setRequestHeader("Content-Type", "application/json; charset=utf-8");
        // Let the independent watchdog arbitrate timeouts. Its deadline is
        // slightly longer than XMLHttpRequest's own so normal Qt timeout/error
        // handlers get first chance to report a useful message.
        xhr.timeout = requestTimeout;
        var requestEntry = {
            xhr: xhr,
            startedAt: startedAt,
            watchdogMs: watchdogTimeout,
            completed: false,
            expire: function(message) {
                requestEntry.completed = true;
                client.writeLog("request_watchdog_expired", {
                    endpoint: String(path).split("?")[0], generation: gen,
                    durationMs: Date.now() - startedAt, message: String(message || "request watchdog expired")
                }, "ERROR");
                fail(message, true);
            }
        };
        activeHttpRequests = activeHttpRequests.concat([requestEntry]);
        xhr.onreadystatechange = function() {
            if (completed) return;
            if (xhr.readyState === 2 && !headersLogged) {
                headersLogged = true;
                var contentLength = "";
                try { contentLength = xhr.getResponseHeader("Content-Length") || ""; } catch (ignoreHeader) {}
                client.writeLog("request_headers_received", {
                    endpoint: String(path).split("?")[0], generation: gen,
                    httpStatus: xhr.status, contentLength: contentLength
                }, "DEBUG");
                return;
            }
            if (xhr.readyState === 3 && !bodyLogged) {
                bodyLogged = true;
                client.writeLog("request_body_receiving", {
                    endpoint: String(path).split("?")[0], generation: gen,
                    httpStatus: xhr.status
                }, "DEBUG");
                return;
            }
            if (xhr.readyState !== XMLHttpRequest.DONE) return;
            completed = true;
            requestEntry.completed = true;
            release();
            var responseBytes = 0;
            try { responseBytes = String(xhr.responseText || "").length; } catch (ignoreLength) {}
            client.writeLog("request_http_completed", {
                endpoint: String(path).split("?")[0], generation: gen,
                httpStatus: xhr.status, responseBytes: responseBytes,
                durationMs: Date.now() - startedAt
            }, xhr.status >= 400 ? "WARNING" : "DEBUG");
            if (stale()) return;
            var payload = client.json(xhr, path, gen);
            if (xhr.status >= 200 && xhr.status < 300 && payload && payload.ok !== false) {
                try {
                    if (onSuccess) onSuccess(payload);
                } catch (callbackError) {
                    var message = "Steam response received but Orbit could not process it: " + String(callbackError);
                    client.writeLog("request_success_callback_failed", {
                        endpoint: String(path).split("?")[0], generation: gen,
                        httpStatus: xhr.status, responseBytes: responseBytes,
                        message: String(callbackError)
                    }, "ERROR");
                    dispatchFailure(message);
                }
            } else {
                var message = payload && payload.error ? payload.error
                    : xhr.status === 0 ? "Orbit's local helper is not responding on 127.0.0.1:8765."
                    : !payload ? "Orbit received an invalid JSON response from the local helper (HTTP " + xhr.status + ")."
                    : "Steam catalog request failed (HTTP " + xhr.status + ").";
                if (xhr.status === 403 || xhr.status === 429)
                    message += " (Steam storefront rate limit or access restriction; the bridge will cool down before retrying.)";
                client.writeLog("request_http_error", {
                    endpoint: String(path).split("?")[0], generation: gen,
                    httpStatus: xhr.status, responseBytes: responseBytes, message: message
                }, xhr.status >= 500 ? "ERROR" : "WARNING");
                dispatchFailure(message);
            }
        };
        xhr.onerror = function() { fail("Orbit's local helper is not responding on 127.0.0.1:8765. Run tools/install-orbit-aw-bridge.sh from the Orbit folder to update/start it.", false); };
        xhr.ontimeout = function() { fail("The Steam catalog request timed out. Check your internet connection and press A to retry.", false); };
        xhr.onabort = function() { fail("The local request was cancelled before it completed.", false); };
        try {
            xhr.send(body !== undefined && body !== null ? body : null);
        } catch (e) {
            fail("Could not contact Orbit's local helper: " + String(e), false);
        }
        return xhr;
    }

    function load() {
        if (loading) return;
        pageOffset = 0;
        targetCount = 20;
        writeLog("recommendation_page_enter", { page: pageContext, phase: "load" });
        _beginLoad(false);
    }

    function refresh() {
        if (loading) return false;
        pageOffset++;
        targetCount = 20;
        writeLog("recommendation_refresh", { page: pageContext, generation: generation + 1,
            shown: recommendations.length, historyCount: recentlyShownIds.length });
        // The last shown set is already recorded by publishRecommendations().
        // _beginLoad(false) keeps it visible until fresh validated picks arrive.
        _beginLoad(false);
        return true;
    }

    function loadMore() {
        if (loading) return;
        pageOffset++;
        if (recommendations.length >= 48) {
            // A deck is finite. After 48 titles, begin a fresh 20-title wave;
            // the persistent history below keeps recently seen games out.
            targetCount = 20;
            _beginLoad(false);
        } else {
            targetCount = Math.min(48, recommendations.length + 20);
            _beginLoad(true);
        }
    }

    function _beginLoad(append) {
        generation++;
        var gen = generation;
        var loadStartedAt = Date.now();
        lastLoadStartedAt = loadStartedAt;
        lastPipelineProgressAt = loadStartedAt;
        consecutiveDetailFailures = 0;
        loading = true;
        writeLog("recommendation_load_started", { page: pageContext, mode: append ? "append" : "refresh",
            generation: gen, shown: recommendations.length, historyCount: recentlyShownIds.length,
            targetCount: targetCount });
        requestWarning = "";
        previousRecommendations = recommendations.slice(0);
        workingRecommendations = append ? recommendations.slice(0) : [];
        freshRecommendationIds = [];
        status = previousRecommendations.length > 0
            ? "Refreshing your picks · current games stay up while new matches are found…"
            : "Reading your Pegasus library…";
        fetched = ({});
        searchOrigins = ({});
        relaxedRecommendations = [];
        searchQueriesCompleted = 0;
        searchCandidateIds = 0;
        searchRawResults = 0;
        searchFilteredNonGames = 0;
        searchFailures = 0;
        pendingDetailsTotal = 0;
        checkedDetails = 0;
        successfulDetails = 0;
        failedDetails = 0;
        unavailableDetails = 0;
        unsupportedDetails = 0;
        ownedDetails = 0;
        explicitDetails = 0;
        rejectedCandidates = 0;
        var libraryGames = gamesArray();
        profile = Recs.profile(libraryGames);
        writeLog("recommendation_profile_ready", { page: pageContext, generation: gen, candidateCount: libraryGames.length,
            resultCount: profile && profile.total ? profile.total : 0,
            seedCount: profile ? Recs.topSeedQueries(profile, pageOffset, Math.random).length : 0 });
        if (!profile || profile.total === 0) {
            writeLog("recommendation_profile_empty", { page: pageContext, generation: gen, candidateCount: libraryGames.length }, "WARNING");
            loading = false;
            status = "Pegasus did not expose any library games to Orbit.";
            return;
        }
        if (previousRecommendations.length === 0)
            status = "Matching " + profile.total + " library games against the Steam catalog…";

        function fetchFeatured() {
            if (gen !== generation) return;
            requestJson("/steam/featured?cc=it&l=english", gen, function(data) {
                var buckets = ["top_sellers", "new_releases", "specials", "coming_soon"];
                var featuredGroups = [];
                for (var b = 0; b < buckets.length; b++) {
                    var bucket = data[buckets[b]];
                    var items = bucket && Array.isArray(bucket.items) ? bucket.items : [];
                    var ids = [];
                    for (var i = 0; i < items.length; i++) {
                        var item = items[i];
                        if (!item || !item.id) continue;
                        var itemType = String(item.type || "").toLowerCase();
                        if (itemType && itemType !== "game" && itemType !== "app") continue;
                        ids.push(Number(item.id));
                    }
                    featuredGroups.push(ids);
                }
                var featuredCount = 0;
                for (var fg = 0; fg < featuredGroups.length; fg++) featuredCount += featuredGroups[fg].length;
                writeLog("steam_featured_loaded", { page: pageContext, generation: gen, candidateCount: featuredCount,
                    sampleNames: buckets.slice(0, 4) });
                client.searchSeeds(gen, Recs.topSeedQueries(profile, pageOffset, Math.random), featuredGroups, append);
            }, function(error) {
                if (gen !== generation) return;
                client.requestWarning = error;
                writeLog("steam_featured_failed", { page: pageContext, generation: gen, message: error }, "WARNING");
                client.searchSeeds(gen, Recs.topSeedQueries(profile, pageOffset, Math.random), [], append);
            });
        }

        // The helper keeps a small persistent AppID history in XDG data. Load it
        // before searching so Suggestions and Discover share one rotation and
        // the same titles are not repeated after restarting Pegasus.
        requestJson("/steam/recommendation-history", gen, function(data) {
            var ids = data && Array.isArray(data.ids) ? data.ids : [];
            // Keep the most recently surfaced titles at the end of the rolling
            // exclusion window, even when the latest bridge POST is still in flight.
            client.recentlyShownIds = Recs.mergeRecentHistory(ids, client.recentlyShownIds, client.historyLimit);
            writeLog("recommendation_history_loaded", { page: pageContext, generation: gen, historyCount: ids.length,
                resultCount: client.recentlyShownIds.length });
            fetchFeatured();
        }, function(_error) {
            // Older bridge installs can still load recommendations; this only
            // removes cross-session de-duplication until the bridge is updated.
            writeLog("recommendation_history_unavailable", { page: pageContext, generation: gen }, "WARNING");
            fetchFeatured();
        });
    }

    function searchSeeds(gen, seeds, featuredGroups, append) {
        var terms = seeds.slice(0);
        var personalizedGroups = new Array(terms.length);
        var nextIndex = 0;
        var active = 0;
        var completed = 0;
        var rateLimitedSearch = false;
        // Keep search concurrency deliberately low. The bridge applies an
        // additional upstream request pacer; parallel waves are not a license
        // to burst Steam's undocumented storefront limits.
        var parallelLimit = 2;
        writeLog("steam_search_wave_started", { page: pageContext, generation: gen, queryCount: terms.length,
            candidateCount: 0, sampleNames: terms.slice(0, 12) });

        function finishSearch() {
            if (gen !== generation) return;
            // Always reserve the front of the pool for library-derived hits.
            // Featured lists supplement recommendations instead of crowding
            // personalized candidates out of the taste-derived search pool.
            var currentIds = [];
            for (var r = 0; r < recommendations.length; r++)
                if (recommendations[r] && recommendations[r].id) currentIds.push(recommendations[r].id);
            var history = (client.recentlyShownIds || []).slice(0);
            // Try progressively older history windows. This prioritizes novelty,
            // but never returns an empty/near-empty deck only because the current
            // search pool is smaller than the history list.
            // The final zero-history tier is essential: a narrow search pool
            // can otherwise be entirely contained in the recent 200 IDs and
            // produce an empty screen forever. Repeat an older result only when
            // every unseen candidate has been exhausted.
            var windows = [700, 550, 400, 250, 150, 75, 0];
            var chosen = [];
            var selectedTier = windows.length - 1;
            for (var tier = 0; tier < windows.length; tier++) {
                var recent = windows[tier] > 0 ? history.slice(-windows[tier]) : [];
                var excluded = recent.concat(currentIds);
                chosen = Recs.selectCandidateIds(personalizedGroups, featuredGroups, client.maxDetails, excluded, Math.random);
                if (chosen.length >= Math.min(36, client.maxDetails) || tier === windows.length - 1) {
                    selectedTier = tier;
                    break;
                }
            }
            pendingIds = chosen;
            writeLog("steam_search_wave_finished", { page: pageContext, generation: gen, queryCount: searchQueriesCompleted,
                candidateCount: searchCandidateIds, rawResults: searchRawResults,
                filteredNonGames: searchFilteredNonGames, searchCount: terms.length,
                historyCount: history.length, historyTier: windows[selectedTier],
                resultCount: pendingIds.length, failed: searchFailures, progress: rateLimitedSearch ? "rate_limited" : "complete" },
                pendingIds.length === 0 ? "WARNING" : "INFO");
            pendingDetailsTotal = pendingIds.length;
            if (pendingIds.length === 0) {
                finalize();
                return;
            }
            status = "Found " + pendingIds.length + " matching games · verifying they are real, playable and new to you…";
            fetchNextBatch(gen);
        }

        function requestSeed(index) {
            var term = terms[index];
            status = "Searching Steam for games related to your library…";
            requestJson("/steam/search?term=" + encodeURIComponent(term) + "&l=english&cc=it", gen, function(data) {
                if (gen !== generation) return;
                var items = data && Array.isArray(data.items) ? data.items : [];
                var ids = [];
                var filteredNonGames = 0;
                searchRawResults += items.length;
                for (var i = 0; i < Math.min(50, items.length); i++) {
                    if (!items[i] || !items[i].id) continue;
                    // Search results frequently include soundtrack/DLC/demo
                    // products mixed into franchise results. Drop obvious
                    // non-games before they consume one of the finite AppDetails
                    // slots; appdetails remains the authoritative type check.
                    if (Recs.isLikelyNonGameSearchItem(items[i])) {
                        filteredNonGames++;
                        searchFilteredNonGames++;
                        continue;
                    }
                    var foundId = Number(items[i].id);
                    ids.push(foundId);
                    var key = String(foundId);
                    var origins = client.searchOrigins[key] || [];
                    if (origins.indexOf(term) < 0) origins.push(term);
                    client.searchOrigins[key] = origins;
                }
                personalizedGroups[index] = ids;
                searchCandidateIds += ids.length;
                searchQueriesCompleted++;
                lastPipelineProgressAt = Date.now();
                writeLog("steam_search_query_finished", { page: pageContext, generation: gen, query: term,
                    queryIndex: index + 1, queryCount: terms.length, rawResults: items.length,
                    filteredNonGames: filteredNonGames, resultCount: ids.length,
                    sampleNames: items.slice(0, 8).map(function(item) { return item && item.name ? item.name : ""; }) });
                active--;
                completed++;
                status = "Searching Steam · " + searchQueriesCompleted + "/" + terms.length
                    + " taste queries · " + searchCandidateIds + " possible games";
                pump();
            }, function(error) {
                if (gen !== generation) return;
                // A failed individual seed should not discard other useful matches.
                client.requestWarning = error;
                if (client.isRateLimitError(error)) {
                    rateLimitedSearch = true;
                    nextIndex = terms.length;
                }
                personalizedGroups[index] = [];
                searchFailures++;
                searchQueriesCompleted++;
                lastPipelineProgressAt = Date.now();
                writeLog("steam_search_query_failed", { page: pageContext, generation: gen, query: term,
                    queryIndex: index + 1, queryCount: terms.length, failed: searchFailures, message: error }, "WARNING");
                active--;
                completed++;
                status = "Searching Steam · " + searchQueriesCompleted + "/" + terms.length
                    + " taste queries · " + searchFailures + " unavailable searches";
                pump();
            });
        }

        function pump() {
            if (gen !== generation) return;
            while (!rateLimitedSearch && active < parallelLimit && nextIndex < terms.length) {
                var index = nextIndex++;
                active++;
                requestSeed(index);
            }
            // When Steam rate-limits one search, queued seeds are deliberately
            // abandoned. Finish after the already-active requests drain; waiting
            // for `completed === terms.length` here would leave loading stuck.
            if (completed >= terms.length || (rateLimitedSearch && active === 0))
                finishSearch();
        }

        if (terms.length === 0) {
            finishSearch();
            return;
        }
        pump();
    }

    function progressiveCount() {
        return Recs.dedupeById(workingRecommendations.concat(relaxedRecommendations)).length;
    }

    function fetchNextBatch(gen) {
        if (gen !== generation) return;
        if (pendingIds.length === 0) {
            finalize();
            return;
        }
        var batch = pendingIds.splice(0, batchSize);
        var batchNumber = Math.ceil(checkedDetails / batchSize) + 1;
        var batchStartedAt = Date.now();
        // If a success callback throws after processing some/all records,
        // the failure callback must count only records that were not already
        // visited in the success path.
        var checkedBeforeBatch = checkedDetails;
        lastPipelineProgressAt = batchStartedAt;
        var path = "/steam/appdetails?appids=" + batch.join(",") + "&cc=it&l=english";
        status = "Checking " + checkedDetails + " of " + pendingDetailsTotal
            + " games · batch " + batchNumber + " · " + batch.length + " at a time";
        writeLog("appdetails_batch_started", { page: pageContext, generation: gen, batch: batchNumber,
            appids: batch.slice(0), batchSize: batch.length, checked: checkedDetails, candidateCount: pendingDetailsTotal });
        requestJson(path, gen, function(data) {
            consecutiveDetailFailures = 0;
            lastPipelineProgressAt = Date.now();
            writeLog("appdetails_batch_response_received", { page: pageContext, generation: gen,
                batch: batchNumber, batchSize: batch.length,
                responseKeys: data && typeof data === "object" ? Object.keys(data).slice(0, 10) : [] });
            status = "Processing game details " + checkedDetails + "/" + pendingDetailsTotal + "…";
            var rateLimited = false;
            var libraryGames = gamesArray();
            var batchAvailable = 0, batchUnavailable = 0, batchOwned = 0, batchExplicit = 0;
            var batchNonGame = 0, batchLowMatch = 0, batchEligible = 0, batchErrors = 0;
            var batchSamples = [];
            function sampleDecision(appid, name, reason, score, searchMatch, popularity) {
                if (batchSamples.length >= 12) return;
                batchSamples.push({ appid: Number(appid) || 0, name: String(name || "").slice(0, 100),
                    reason: reason, score: Math.round(Number(score) || 0),
                    searchMatch: Math.round(Number(searchMatch) || 0), popularity: Number(popularity) || 0 });
            }
            for (var i = 0; i < batch.length; i++) {
                var id = String(batch[i]);
                fetched[id] = true;
                checkedDetails++;
                try {
                    var result = Recs.appDetailsEntry(data, id);
                    if (!result || result.success !== true || !result.data) {
                        failedDetails++;
                        unavailableDetails++;
                        batchUnavailable++;
                        sampleDecision(id, "", "appdetails_unavailable", 0, 0, 0);
                        if (result && result.error) {
                            requestWarning = result.error;
                            if (result.status === 429 || result.status === 403
                                    || /HTTP 429|HTTP 403|rate.?limit|cooldown/i.test(String(result.error)))
                                rateLimited = true;
                        }
                        continue;
                    }
                    successfulDetails++;
                    batchAvailable++;
                    var rec = Recs.toRecommendation(result.data, "Steam");
                    if (!rec) {
                        unsupportedDetails++;
                        batchNonGame++;
                        rejectedCandidates++;
                        sampleDecision(id, result.data && result.data.name, "not_a_game", 0, 0, 0);
                        continue;
                    }
                    if (Recs.isInLibrary(rec, libraryGames)) {
                        ownedDetails++;
                        batchOwned++;
                        sampleDecision(id, rec.name, "already_in_library", 0, 0, 0);
                        continue;
                    }
                    if (Recs.isAdultOrExplicit(rec)) {
                        explicitDetails++;
                        batchExplicit++;
                        rejectedCandidates++;
                        sampleDecision(id, rec.name, "explicit_content", 0, 0, 0);
                        continue;
                    }
                    rec._orbitScore = Recs.scoreCandidate(rec, profile);
                    var sourceTerms = client.searchOrigins[id] || [];
                    var queryMatch = 0;
                    for (var st = 0; st < sourceTerms.length; st++)
                        queryMatch = Math.max(queryMatch, Recs.scoreSearchOrigin(rec, sourceTerms[st], profile));
                    rec._orbitSearchMatch = queryMatch;
                    if (queryMatch > 0) rec._orbitScore += queryMatch;
                    if (queryMatch >= 55) rec._orbitDirectMatch = true;
                    rec._orbitPopularity = Number(rec.recommendations && rec.recommendations.total) || 0;
                    if (Recs.isRecognizableCandidate(rec, rec._orbitScore)) {
                        if (!workingRecommendations.some(function(existing) { return Number(existing.id) === Number(rec.id); })) {
                            workingRecommendations = workingRecommendations.concat([rec]);
                            freshRecommendationIds.push(Number(rec.id));
                            batchEligible++;
                            sampleDecision(id, rec.name, "strong_match", rec._orbitScore,
                                queryMatch, rec._orbitPopularity);
                        }
                    } else if (Recs.isReasonableFallback(rec, rec._orbitScore)) {
                        if (!relaxedRecommendations.some(function(existing) { return Number(existing.id) === Number(rec.id); })) {
                            relaxedRecommendations = relaxedRecommendations.concat([rec]);
                            freshRecommendationIds.push(Number(rec.id));
                            batchEligible++;
                            sampleDecision(id, rec.name, "relevant_fallback", rec._orbitScore,
                                queryMatch, rec._orbitPopularity);
                        }
                        rejectedCandidates++;
                        batchLowMatch++;
                    } else {
                        rejectedCandidates++;
                        batchLowMatch++;
                        sampleDecision(id, rec.name, "below_relevance_threshold", rec._orbitScore,
                            queryMatch, rec._orbitPopularity);
                    }
                } catch (candidateError) {
                    // One malformed Steam record must not abort the whole wave
                    // and leave the page permanently stuck on "checking details".
                    failedDetails++;
                    batchErrors++;
                    sampleDecision(id, "", "malformed_record", 0, 0, 0);
                    requestWarning = "A Steam game record could not be processed: " + String(candidateError);
                    try { console.warn("Orbit recommendation candidate " + id + ": " + String(candidateError)); } catch (ignore) {}
                }
            }
            // Publish strong candidates first, then relevant/popular fallback
            // candidates while the rest of the AppIDs are still being checked.
            // This prevents a blank page when every early result is a reasonable
            // fallback but none reaches the old strict strong threshold.
            var progressive = Recs.dedupeById(workingRecommendations.concat(relaxedRecommendations));
            // `fetchNextBatch` is a sibling function, not nested inside
            // `_beginLoad`/`searchSeeds`; it must not reference their `append`
            // parameter. `workingRecommendations` already contains the prior
            // deck for continuation loads and starts empty for a refresh, so
            // publishing any non-empty progressive result is correct in both cases.
            if (progressive.length > 0)
                recommendations = progressive.slice(0, client.targetCount);
            consecutiveDetailFailures = 0;
            lastPipelineProgressAt = Date.now();
            writeLog("appdetails_batch_finished", { page: pageContext, generation: gen, batch: batchNumber,
                batchSize: batch.length, checked: checkedDetails, available: batchAvailable,
                unavailable: batchUnavailable, owned: batchOwned, explicit: batchExplicit,
                nonGame: batchNonGame, lowMatch: batchLowMatch, eligible: batchEligible,
                failed: batchErrors, sampleDecisions: batchSamples, resultCount: progressive.length,
                durationMs: Date.now() - batchStartedAt });
            status = "Found " + progressive.length + " eligible · checked "
                + checkedDetails + "/" + pendingDetailsTotal + " · " + unavailableDetails
                + " unavailable · " + ownedDetails + " owned · " + unsupportedDetails
                + " non-game · " + explicitDetails + " explicit · " + rejectedCandidates + " low-match";
            if (rateLimited) {
                pendingIds = [];
                finalize();
                return;
            }
            var usefulCount = Math.min(client.maxDetails, client.targetCount + 6);
            if (progressive.length >= usefulCount) {
                pendingIds = [];
                finalize();
                return;
            }
            fetchNextBatch(gen);
        }, function(error) {
            consecutiveDetailFailures++;
            lastPipelineProgressAt = Date.now();
            requestWarning = error;
            writeLog("appdetails_batch_failed", { page: pageContext, generation: gen, batch: batchNumber,
                appids: batch.slice(0), batchSize: batch.length, checked: checkedDetails,
                consecutiveFailures: consecutiveDetailFailures, message: error }, "WARNING");
            var alreadyChecked = Math.max(0, checkedDetails - checkedBeforeBatch);
            var unprocessedCount = Math.max(0, batch.length - alreadyChecked);
            checkedDetails += unprocessedCount;
            failedDetails += unprocessedCount;
            unavailableDetails += unprocessedCount;
            status = "Checked " + checkedDetails + "/" + pendingDetailsTotal
                + " AppIDs · " + progressiveCount() + " eligible · some Steam details unavailable";
            if (client.isRateLimitError(error)) {
                pendingIds = [];
                status = "Steam temporarily blocked catalog requests. Checking bridge diagnostics…";
                finalize();
                return;
            }
            // Do not continue through dozens of AppIDs if the QML response
            // handler itself is broken or repeated local requests are timing out.
            // Keep any already-published recommendations and finish gracefully.
            if (/watchdog|local request did not complete|could not process it|invalid JSON response/i.test(String(error))
                    || consecutiveDetailFailures >= 2) {
                pendingIds = [];
                writeLog("appdetails_pipeline_stopped_after_failures", { page: pageContext,
                    generation: gen, consecutiveFailures: consecutiveDetailFailures,
                    eligible: progressiveCount(), message: error }, "ERROR");
                finalize();
                return;
            }
            fetchNextBatch(gen);
        });
    }

    function finalize() {
        var combined = workingRecommendations.slice(0);
        if (combined.length < client.targetCount && relaxedRecommendations.length > 0)
            combined = Recs.dedupeById(combined.concat(relaxedRecommendations));
        var deck = Recs.arrangeDeck(combined, Math.random);
        var items = Recs.dedupeById(deck);
        var seenNames = {};
        var balanced = [];
        for (var i = 0; i < items.length; i++) {
            var key = Recs.normalizeToken(items[i].name);
            if (seenNames[key]) continue;
            seenNames[key] = true;
            balanced.push(items[i]);
            if (balanced.length >= client.targetCount) break;
        }

        // A refresh that finds nothing must not blank a usable deck. Keep the
        // previous items and expose counters/diagnostics instead.
        if (balanced.length === 0) {
            writeLog("recommendation_load_empty", { page: pageContext, generation: generation,
                searchCount: searchQueriesCompleted, candidateCount: searchCandidateIds,
                rawResults: searchRawResults, filteredNonGames: searchFilteredNonGames,
                checked: checkedDetails, available: successfulDetails, unavailable: unavailableDetails,
                owned: ownedDetails, explicit: explicitDetails, nonGame: unsupportedDetails,
                lowMatch: rejectedCandidates, failed: failedDetails,
                durationMs: client.lastLoadStartedAt ? Date.now() - client.lastLoadStartedAt : 0,
                message: requestWarning }, "WARNING");
            if (previousRecommendations.length > 0)
                recommendations = previousRecommendations.slice(0);
            loading = false;
            var baseReason = "No eligible games from " + searchCandidateIds + " search hits after checking " + checkedDetails + " Steam AppIDs";
            status = previousRecommendations.length > 0
                ? baseReason + " · kept your previous " + previousRecommendations.length + " picks"
                : baseReason;
            requestDiagnostics(function(info) {
                if (gen !== generation) return;
                lastDiagnostics = info || null;
                if (!info || info.ok === false) {
                    if (requestWarning) status += " · " + requestWarning;
                    return;
                }
                var upstream = info.upstream || {};
                var appdetailsStats = info.appdetails || {};
                var additions = " · " + searchQueriesCompleted + "/" + (Recs.topSeedQueries(profile, pageOffset).length)
                    + " searches, " + searchCandidateIds + " candidates, " + successfulDetails + " valid details, "
                    + unavailableDetails + " unavailable, " + unsupportedDetails + " non-game, " + ownedDetails
                    + " owned, " + explicitDetails + " explicit, " + rejectedCandidates + " low-match";
                if (appdetailsStats.requested !== undefined)
                    additions += " · bridge appdetails " + appdetailsStats.available + "/" + appdetailsStats.requested
                        + " available, " + appdetailsStats.unavailable + " unavailable, "
                        + appdetailsStats.transportErrors + " transport errors (bridge lifetime)";
                if (upstream.lastStatus) additions += " · Steam HTTP " + upstream.lastStatus;
                if (upstream.cooldownSeconds) additions += " · cooldown " + upstream.cooldownSeconds + "s";
                if (upstream.lastError) additions += " · " + upstream.lastError;
                if (requestWarning) additions += " · " + requestWarning;
                status += additions;
            });
            return;
        }

        // Persist only IDs that made the final visible deck. Progressive strong
        // candidates are displayed immediately, but unused relaxed fallbacks are
        // not written into the recent-history window.
        var finalVisibleIds = {};
        for (var v = 0; v < balanced.length; v++)
            finalVisibleIds[String(Number(balanced[v].id))] = true;
        freshRecommendationIds = freshRecommendationIds.filter(function(id) {
            return !!finalVisibleIds[String(Number(id))];
        });

        // Resolve hash-based portrait paths for final picks. The progressive
        // grid already displayed the available header fallbacks while this runs.
        var ids = [];
        for (var k = 0; k < balanced.length; k++) ids.push(String(balanced[k].id));
        writeLog("recommendation_load_finalized", { page: pageContext, generation: generation,
            resultCount: balanced.length, candidateCount: searchCandidateIds,
            rawResults: searchRawResults, filteredNonGames: searchFilteredNonGames,
            checked: checkedDetails, available: successfulDetails, lowMatch: rejectedCandidates,
            durationMs: client.lastLoadStartedAt ? Date.now() - client.lastLoadStartedAt : 0 });
        var gen = generation;
        requestJson("/steam/assets?appids=" + encodeURIComponent(ids.join(",")) + "&cc=it&l=english", gen,
            function(data) {
                var byId = data && data.items ? data.items : {};
                var enriched = [];
                for (var n = 0; n < balanced.length; n++) {
                    var source = balanced[n];
                    var art = byId[String(source.id)];
                    var copy = {};
                    for (var key in source) copy[key] = source[key];
                    if (art) {
                        if (Array.isArray(art.portraitCandidates) && art.portraitCandidates.length > 0)
                            copy.portraitCandidates = art.portraitCandidates;
                        if (art.portraitImage) copy.portraitImage = art.portraitImage;
                        if (art.headerImage) copy.headerImage = art.headerImage;
                        if (art.heroImage) copy.background = art.heroImage;
                    }
                    enriched.push(copy);
                }
                client.publishRecommendations(enriched);
            }, function(_error) {
                client.publishRecommendations(balanced);
            });
    }

    function publishRecommendations(items) {
        recommendations = items || [];
        writeLog("recommendations_published", { page: pageContext, generation: generation, resultCount: recommendations.length,
            shown: recommendations.slice(0, 12).map(function(item) { return item && item.name ? item.name : ""; }) });
        var history = (recentlyShownIds || []).slice(0);
        var newlyShown = [];
        var idsToRecord = freshRecommendationIds.slice(0);
        for (var i = 0; i < idsToRecord.length; i++) {
            var id = Number(idsToRecord[i]) || 0;
            if (!id) continue;
            var oldIndex = history.indexOf(id);
            if (oldIndex >= 0) history.splice(oldIndex, 1);
            history.push(id);
            newlyShown.push(id);
        }
        if (history.length > client.historyLimit)
            history = history.slice(history.length - client.historyLimit);
        recentlyShownIds = history;
        freshRecommendationIds = [];
        previousRecommendations = recommendations.slice(0);
        workingRecommendations = recommendations.slice(0);
        if (newlyShown.length > 0) {
            requestJson("/steam/recommendation-history", -1, function(_data) {}, function(_error) {},
                        "POST", JSON.stringify({ ids: newlyShown.slice(-100) }));
        }
        loading = false;
        if (recommendations.length > 0) {
            status = "Showing " + recommendations.length + " picks · " + searchQueriesCompleted
                + " searches / " + searchCandidateIds + " candidates · checked " + checkedDetails
                + " · " + unavailableDetails + " unavailable · " + ownedDetails + " owned · "
                + unsupportedDetails + " non-game · " + explicitDetails + " explicit · " + rejectedCandidates + " low-match";
            if (requestWarning) status += " · " + requestWarning;
        }
    }

    function requestTrailer(recommendation) {
        if (!recommendation || !recommendation.id) return;
        var id = Number(recommendation.id) || 0;
        if (!id) return;

        // Trailer downloads are independent of recommendation-list refreshes.
        // Loading another page of suggestions must not invalidate the current
        // player's request and leave its preview permanently blank.
        var cached = trailerCache[String(id)];
        if (cached && cached.url && Date.now() - cached.at < 3 * 60 * 60 * 1000) {
            writeLog("steam_trailer_reused_in_client", { appid: id, trailerCached: true, result: "client_url_cache" }, "DEBUG");
            trailerReady(id, cached.url, "");
            return;
        }
        if (trailerRequests[String(id)]) return;
        trailerRequests[String(id)] = true;
        writeLog("steam_trailer_requested", { appid: id, trailerCached: false });

        requestJson("/steam/trailer?appid=" + encodeURIComponent(String(id)) + "&cc=it&l=english", -1, function(data) {
            trailerRequests[String(id)] = false;
            var url = data && data.url ? String(data.url) : "";
            if (url) {
                trailerCache[String(id)] = { url: url, at: Date.now() };
            }
            writeLog("steam_trailer_ready", { appid: id, trailerCached: !!(data && data.cached),
                result: url ? "ready" : "empty" });
            trailerReady(id, url, url ? "" : "Steam did not provide a playable trailer for this game.");
        }, function(error) {
            trailerRequests[String(id)] = false;
            writeLog("steam_trailer_failed", { appid: id, message: error }, "WARNING");
            trailerReady(id, "", error);
            requestWarning = error;
        });
    }

    function requestDiagnostics(callback) {
        requestJson("/steam/diagnostics", -1, function(data) {
            if (callback) callback(data);
        }, function(error) {
            if (callback) callback({ ok: false, error: error });
        });
    }

    function requestDetails(recommendation) {
        if (!recommendation || !recommendation.id) return;
        detailGeneration++;
        writeLog("steam_details_opened", { page: pageContext, appid: Number(recommendation.id), generation: detailGeneration });
        // Recommendations are cached with their complete appdetails payload.
        detailReady(recommendation);
    }

    Component.onCompleted: writeLog("recommendation_client_ready", { clientVersion: "2.5.16",
        requestWatchdog: true, appdetailsTimeoutMs: 25000, watchdogTimeoutMs: 30000 })
}
