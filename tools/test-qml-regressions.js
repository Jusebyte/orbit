const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
const requireText = (ok, message) => { if (!ok) throw new Error(message); };

const suggestions = read('pages/SuggestionsPage.qml');
const details = read('pages/DetailPage.qml');
const platformIcon = read('ui/PlatformIcon.qml');
const recommendations = read('core/StoreRecommendations.js');
const recommendationClient = read('core/StoreRecommendationsClient.qml');
const recommendationDetails = read('ui/StoreRecommendationDetails.qml');

// Qt Quick GridView uses cellWidth/cellHeight to derive columns; it has no
// Grid.columns/rowSpacing/columnSpacing properties. Those assignments make a
// Loader fail at component creation under the user's Qt 5.15 runtime.
requireText(!/^\s*rowSpacing\s*:/m.test(suggestions), 'Suggestions GridView still assigns unsupported rowSpacing');
requireText(!/^\s*columnSpacing\s*:/m.test(suggestions), 'Suggestions GridView still assigns unsupported columnSpacing');
requireText(!/^\s*columns\s*:\s*page\.columns/m.test(suggestions), 'Suggestions GridView still assigns a non-existent columns property');
requireText(suggestions.includes('cellWidth: page.cellWidth') && suggestions.includes('cellHeight:'), 'Suggestions GridView lost its Qt-native cell sizing');
requireText(suggestions.includes('readonly property Item focusedArtItem: currentItem ? currentItem.artItem : null'), 'Suggestions grid does not expose selected artwork to the Orbit shell');
requireText(suggestions.includes('readonly property Item artItem: recommendationCard'), 'Suggestions delegate does not expose the selected recommendation artwork anchor');
requireText(suggestions.includes('recommendation: page.activeAt(index)'), 'Recommendation cards do not resolve the selected record by grid index');
requireText(suggestions.includes('function activeAt(index)') && suggestions.includes('index < activeCount'), 'Suggestions selected-game lookup does not guard array bounds');
requireText(suggestions.includes('Math.max(1, (page.cellWidth - page.gap) * 1.5 + page.gap)'), 'Suggestions GridView can start with a zero-height cell');
requireText(suggestions.includes('onCountChanged:') && suggestions.includes('currentIndex = 0'), 'Suggestions grid does not select its first item when model data arrives');
requireText(!suggestions.includes('SortFilterProxyModel') && !suggestions.includes('Missing files') && !suggestions.includes('Unplayed'), 'Suggestions still exposes the removed Unplayed/Missing Files sections');
requireText(suggestions.includes('function refreshPicks()') && suggestions.includes('recommendationClient.refresh()'), 'Suggestions has no controller refresh workflow');
requireText(suggestions.includes('label: recommendationClient.loading ? "Refreshing…" : "Refresh picks"'), 'Suggestions refresh control is not visible or does not show loading feedback');
requireText(suggestions.includes('else refreshControl.forceActiveFocus()') && suggestions.includes('Keys.onPressed:'), 'Suggestions controller cannot move between the grid and refresh control');
requireText(recommendationClient.includes('property int targetCount: 20') && recommendationClient.includes('function refresh()'), 'Recommendation client does not request 20 games per refresh');
requireText(recommendationClient.includes('recentlyShownIds') && recommendationClient.includes('historyLimit: 1000') && recommendationClient.includes('/steam/recommendation-history'), 'Recommendation history is not persisted across client instances and Pegasus restarts');
// 2.5.15: fetchNextBatch is a sibling function and cannot see the `append`
// parameter from _beginLoad/searchSeeds. Publishing must depend only on the
// staged working/relaxed decks, otherwise the first AppDetails callback throws
// ReferenceError and permanently stops recommendations after one small batch.
const fetchBatchStart = recommendationClient.indexOf('function fetchNextBatch(gen)');
const finalizeStart = recommendationClient.indexOf('function finalize()', fetchBatchStart);
const fetchBatchBody = fetchBatchStart >= 0 && finalizeStart > fetchBatchStart
  ? recommendationClient.slice(fetchBatchStart, finalizeStart) : '';
requireText(fetchBatchBody.length > 0, 'Recommendation client lost fetchNextBatch');
const executableFetchBatchBody = fetchBatchBody.split('\n').filter(line => line.trim().indexOf('//') !== 0).join('\n');
requireText(executableFetchBatchBody.indexOf('append') < 0, 'fetchNextBatch references append outside its lexical scope');
requireText(fetchBatchBody.includes('if (progressive.length > 0)') && fetchBatchBody.includes('recommendations = progressive.slice(0, client.targetCount)'), 'AppDetails batches do not publish non-empty progressive recommendations');
requireText(fetchBatchBody.includes('var checkedBeforeBatch = checkedDetails') && fetchBatchBody.includes('var unprocessedCount = Math.max(0, batch.length - alreadyChecked)'), 'AppDetails callback failures can double-count records already processed by the success callback');

// Details section 2 is Screenshots and section 3 is Achievements.
const leftRight = details.slice(details.lastIndexOf('if (event.key === Qt.Key_Left || event.key === Qt.Key_Right)'));
requireText(/page\.section === 2\)\s*\{\s*page\.stepShot\(step\);\s*\}\s*else if \(page\.section === 3\)\s*\{\s*page\.cycleAchievementFilter\(step\);/m.test(leftRight), 'Details left/right navigation does not target screenshots in section 2 and achievement filters in section 3');
requireText(details.includes('currentIndex: page.shotIndex') && details.includes('function stepShot(step)'), 'Details screenshot strip is not driven by the screenshot selection index');
const down = details.slice(details.indexOf('function stepDown()'), details.indexOf('function stepUp()'));
requireText(down.indexOf('if (hasShots) { goTo(2)') < down.indexOf('if (hasAchievements) { goTo(3)'), 'Details Down navigation does not put screenshots before achievements when About is absent');
requireText(details.includes('cacheBuffer: Math.max(0, height * 2)'), 'Achievement list can still set a negative initial cache buffer');
requireText(details.includes('achievementHeaderRow.implicitHeight') && details.includes('achievementFilterRow.height'), 'Achievement overlay list height is not computed from its actual header/filter rows');

// Unknown collections should use the text label fallback without trying to open
// a non-existent asset such as assets/platforms/lutris.svg.
requireText(platformIcon.includes('hasBundledIcon') && platformIcon.includes('bundledIcons.indexOf(shortName) >= 0'), 'PlatformIcon does not guard dynamic platform icon paths');
requireText(platformIcon.includes('root.hasBundledIcon ? Qt.resolvedUrl') && platformIcon.includes('visible: !root.hasIcon'), 'PlatformIcon no longer falls back to its collection label');

console.log('QML regression tests: PASS (Qt 5.15 GridView properties, suggestion initialization/retry, installed-title filtering, Details D-pad section mapping, screenshot-first traversal, safe achievement cache/layout, unknown platform icon fallback)');


// 2.5.4: separate local Surprise Me from Steam-only Discovery, with one
// controller path and explicit media/focus cleanup on opening/closing details.
const discover = read('pages/DiscoverPage.qml');
const surprise = read('pages/SurpriseMePage.qml');
const theme = read('theme.qml');
requireText(discover.includes('property bool localOnly: false') && discover.includes('readonly property int mode: localOnly ? 0 : 1'), 'Discover/Surprise Me page mode is not separated cleanly');
requireText(surprise.includes('DiscoverPage {') && surprise.includes('localOnly: true'), 'Surprise Me does not reuse the local-library trailer deck');
requireText(theme.includes('"Library", "Surprise me!", "Discover"') && theme.includes('pages/SurpriseMePage.qml') && theme.includes('pages/DiscoverPage.qml'), 'Surprise Me tab is not placed next to Library and Discover remains a separate tab');
requireText(theme.includes('(tabIndex === 2 || tabIndex === 3)'), 'Fullscreen trailer shell does not cover both Surprise Me and Discover tabs');
requireText(!discover.includes('modeBar') && !discover.includes('enterLibraryMode') && !discover.includes('enterRecommendationMode'), 'Discover still contains the focus-stealing internal mode selector');
requireText(!discover.includes('recommendationExpiry') && !discover.includes('AUTO-SKIP'), 'Deck still changes a recommendation on a timer while the user is interacting');
requireText(discover.includes('chromeRequested()') && discover.includes('page.forceActiveFocus()'), 'Discover does not return controller focus to the tab bar/page after overlays');
requireText(discover.includes('function closeRecommendationDetails()') && discover.includes('recommendationDetailsOpen = false') && discover.includes('page.forceActiveFocus()'), 'Steam detail close path does not restore preview focus');
requireText(discover.includes('function leave()') && discover.includes('videoPlayer.pause()') && discover.includes('function pausePreviewForDetails()') && discover.includes('function resumePreviewAfterDetails()'), 'Surprise Me tab lacks leave and native Details preview lifecycle hooks');
requireText(theme.includes('activePage.pausePreviewForDetails()') && theme.includes('activePage.resumePreviewAfterDetails()'), 'Shell does not pause/resume local previews around native game Details');
requireText(discover.includes('onRecommendationDetailsOpenChanged:') && discover.includes('videoPlayer.pause()'), 'Opening Steam details does not pause the underlying preview');
requireText(discover.includes('videoFullscreen = false;') && discover.includes('if (recommendationDetailsOpen) {\n            event.accepted = true;\n            return;'), 'Opening Steam Details can inherit fullscreen or leak keys to the parent preview page');
requireText(discover.includes('else if (api.keys.isFilters(event)) {\n                // Filters is Pegasus\' configured Y / Triangle action. Keep it\n                // consistent with the normal deck: exit fullscreen and skip.\n                page.videoFullscreen = false;\n                page.toggleFavourite();'), 'Y/Triangle does not skip the Steam trailer deck while fullscreen');
requireText(discover.includes('page.mode === 0 && page.showQueue') && !discover.includes('MORE TO DISCOVER'), 'Steam Discover still shows the decorative More to Discover queue/header');
requireText(discover.includes('onActiveFocusChanged:') && discover.includes('videoPlayer.play()') && discover.includes('videoPlayer.pause()'), 'Local/Steam preview does not pause on focus loss and resume on focus return');
requireText(discover.includes('mode === 1') && discover.includes('recommendationClient.load()') && discover.includes('recommendationClient.requestTrailer(currentGame)'), 'Steam-only Discover does not load recommendations and request their trailers');
requireText(discover.includes('detailRequested(currentGame)') && discover.includes('localOnly'), 'Surprise Me local games cannot open their native Pegasus Details');
requireText(discover.includes('label: "Skip"') && discover.includes('function toggleFavourite()') && /function toggleFavourite\(\)\s*\{\s*\/\/ Y \/ Triangle[\s\S]*?pickNext\(\);/m.test(discover) && !discover.includes('function skipRecommendation()'), 'Y/Triangle does not advance exactly like the D-pad in both decks');
requireText(discover.includes('function requestNextRecommendationBatch()') && discover.includes('waitingForRecommendationBatch'), 'Discover does not advance onto newly loaded recommendations at the end of a deck');
requireText(discover.includes('newCount > page.deckCountBeforeBatch') && discover.includes('page.currentIndex = Math.max(0, Math.min(page.deckCountBeforeBatch - 1, newCount - 1))'), 'Discover append waves reset to the old first title instead of continuing at the first new pick');
requireText(discover.includes('!recommendationClient.loading && page.waitingForRecommendationBatch'), 'Discover keeps a stale waiting flag when a refresh finds no new results');
requireText(recommendationClient.includes('trailerCache') && recommendationClient.includes('trailerRequests') && recommendationClient.includes('requestJson("/steam/trailer?appid=" + encodeURIComponent(String(id)) + "&cc=it&l=english", -1'), 'Steam trailer requests are coupled to list pagination or not cached/deduplicated');
requireText(recommendationDetails.includes('onVisibleChanged:') && recommendationDetails.includes('trailer.stop()') && recommendationDetails.includes('root.visible && trailerSource !== ""'), 'Steam detail trailer is not stopped when the details overlay closes and restarted on reopen');
requireText(recommendationDetails.includes('root.screenshots') && recommendationDetails.includes('stepScreenshot(delta)') && recommendationDetails.includes('scrollToSection('), 'Steam detail screenshots/sections are not browsable through the controller');
requireText(recommendationDetails.includes('property bool screenshotLightbox: false') && recommendationDetails.includes('visible: root.screenshotLightbox') && recommendationDetails.includes('root.screenshotLightbox = true') && recommendationDetails.includes('stepScreenshot(event.key === Qt.Key_Left ? -1 : 1)'), 'Steam screenshot gallery does not open a controller-operated full-screen viewer');
requireText(suggestions.includes('recommendationOverlay.screenshotLightbox') && discover.includes('recommendationDetails.screenshotLightbox'), 'Steam Details hints do not change between screenshot browsing and the image viewer');
const pillButton = read('ui/PillButton.qml');
requireText(pillButton.includes('root.icon === "refresh"') && suggestions.includes('icon: "refresh"'), 'Suggestions refresh action does not use a dedicated refresh icon');

requireText(recommendationDetails.includes('METACRITIC') && recommendationDetails.includes('STEAM RECOMMENDATIONS') && recommendationDetails.includes('price.final_formatted'), 'Steam details do not expose available rating/recommendation/price metadata');
requireText(recommendationDetails.includes('readonly property var statItems') && recommendationDetails.includes('readonly property var infoItems') && recommendationDetails.includes('ABOUT') && recommendationDetails.includes('SCREENSHOTS'), 'Steam details do not follow the Pegasus-style hero/metadata/About/screenshots hierarchy');
requireText(recommendationDetails.includes('api.keys.isDetails(event)') && recommendationDetails.includes('event.accepted = true'), 'Steam Details can leak the fullscreen key to the Discovery deck');
requireText(recommendations.includes('function shuffle(items, randomFn)') && recommendations.includes('function sortCandidates(items, randomFn)'), 'Steam recommendations do not vary between new sessions');
requireText(recommendations.includes('var weight = Math.exp(-Math.min(delta, 55) / 26)') && recommendations.includes('preparedPersonalized.push((personalizedGroups[p] || []).slice(0, 50))') && recommendations.includes('function weightedFromPairs') && recommendations.includes('pinnedTitles') && recommendations.includes('franchiseSearchSeed') && recommendationClient.includes('Recs.arrangeDeck(combined, Math.random)') && recommendations.includes('function arrangeDeck(items, randomFn)'), 'Recommendations still use a fixed query/candidate pool or deterministic ranking');
requireText(recommendationClient.includes('Math.min(50, items.length)') && recommendationClient.includes('var windows = [700, 550, 400, 250, 150, 75, 0]') && recommendationClient.includes('var parallelLimit = 2') && recommendationClient.includes('var usefulCount = Math.min(client.maxDetails, client.targetCount + 6)'), 'Recommendations do not sample broad results concurrently, relax history, or fetch enough valid games to fill the page');
requireText(recommendationClient.includes('/steam/assets?appids=') && recommendationClient.includes('client.publishRecommendations(enriched)'), 'Recommendation cards do not request Steam hash-based library artwork');
requireText(recommendationClient.includes('function isRateLimitError(message)') && recommendationClient.includes('requestDiagnostics(function(info)'), 'Empty Steam recommendation results do not surface bridge/rate-limit diagnostics');
requireText(recommendationClient.includes('previousRecommendations = recommendations.slice(0)') && !recommendationClient.includes('if (!append) recommendations = [];'), 'Recommendation refresh still clears the previous grid before replacement results exist');
requireText(recommendationClient.includes('workingRecommendations = append ? recommendations.slice(0) : []') && recommendationClient.includes('var progressive = Recs.dedupeById(workingRecommendations.concat(relaxedRecommendations))') && recommendationClient.includes('recommendations = progressive.slice(0, client.targetCount)'), 'Steam recommendations are not progressively published from strong and fallback candidates');
requireText(recommendationClient.includes('property var searchOrigins: ({})') && recommendationClient.includes('Recs.scoreSearchOrigin(rec, sourceTerms[st], profile)') && recommendationClient.includes('Recs.appDetailsEntry(data, id)'), 'Steam search-origin affinity or appdetails response normalization is missing');
requireText(recommendationClient.includes('Recs.isLikelyNonGameSearchItem(items[i])') && recommendationClient.includes('searchFilteredNonGames'), 'Steam StoreSearch DLC/soundtrack products are not removed before consuming AppDetails slots');
requireText(recommendations.includes('var pinnedTitles = Math.min(4, titlePairs.length)') && !recommendations.includes('weightedSample(p.tags || {}, 1)'), 'Steam discovery still spends primary query slots on broad tag terms instead of high-engagement franchises');
requireText(recommendationClient.includes('catch (candidateError)') && recommendationClient.includes('function progressiveCount()'), 'A malformed Steam record can still abort a recommendation batch');
requireText(recommendationClient.includes('unavailableDetails') && recommendationClient.includes('unsupportedDetails') && recommendationClient.includes('explicitDetails') && recommendationClient.includes('ownedDetails'), 'Empty result diagnostics do not separate unavailable, non-game, explicit, owned and low-match candidates');
requireText(recommendationClient.includes('rateLimitedSearch && active === 0'), 'A Steam 403/429 during seed search can leave the recommendation client loading forever');
requireText(recommendationClient.includes('function checkRequestWatchdog()') && recommendationClient.includes('request_watchdog_expired') && recommendationClient.includes('activeHttpRequests'), 'Recommendation XHR requests are not protected by an independent completion watchdog');
requireText(recommendationClient.includes('request_success_callback_failed') && recommendationClient.includes('request_http_completed') && recommendationClient.includes('responseBytes'), 'Recommendation response callback exceptions and completed response sizes are not logged');
requireText(recommendationClient.includes('function recoverStalledPipeline(gen, message)') && recommendationClient.includes('previousRecommendations.slice(0)'), 'A stalled recommendation callback can leave the page in an infinite loading state instead of preserving the previous deck');
requireText(recommendationClient.includes('consecutiveDetailFailures >= 2') && recommendationClient.includes('appdetails_pipeline_stopped_after_failures'), 'Repeated appdetails response failures can continue through the entire candidate queue');
requireText(recommendationClient.includes('if (gen !== generation) return;') && recommendationClient.includes('lastDiagnostics = info || null'), 'Late diagnostics responses can overwrite the status of a newer recommendation refresh');
requireText(suggestions.includes('recommendationClient.status || "Finding fresh Steam games that fit your taste…"'), 'Suggestions does not display live search/curation progress');
const recommendationCard = read('ui/RecommendationCard.qml');
requireText(recommendationCard.includes('portraitSources') && recommendationCard.includes('root.advancePortraitSource()') && recommendationCard.includes('status === Image.Error') && recommendationCard.includes('currentPortraitSource.url') && recommendationCard.includes('Image.PreserveAspectCrop'), 'Recommendation cards do not retry portrait and in-game artwork fallbacks with the correct fit mode');
requireText(theme.includes('readonly property var tabNames: ["Home", "Library", "Surprise me!", "Discover", "Suggestions", "Favourites"]') && !theme.includes('pages/AchievementsPage.qml'), 'Dedicated Achievements tab is still exposed in the navigation');
requireText(details.includes('hasAchievements: !isSwitchGame() && achievementProvider !== \"\" && achievementTotal > 0') && details.includes('visible: page.hasAchievements'), 'Details shows empty/unsupported achievements panels, including Switch entries');
requireText(recommendations.includes('function canonicalLibraryTitle(value)') && recommendations.includes('if (libraryTitle === targetName) return true;') && !recommendations.includes('shorter.every(function(word)'), 'Installed-title matching can falsely hide sequels with shared base titles');

console.log('QML regression tests: PASS (separate local Surprise Me/Steam Discovery pages, controller focus ownership, request watchdog/callback recovery, detail/video lifecycle, no auto-skip, randomized recommendations, Steam metadata)');
