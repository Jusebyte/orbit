#!/usr/bin/env python3
"""Dependency-free structural checks for the Orbit Pegasus theme."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
errors = []
checks = 0


def require(condition, message):
    global checks
    checks += 1
    if not condition:
        errors.append(message)


def strip_qml(text):
    """Blank comments and string contents while preserving source positions."""
    out = list(text)
    i = 0
    n = len(text)
    while i < n:
        if text.startswith('//', i):
            j = text.find('\n', i)
            if j < 0:
                j = n
            for k in range(i, j):
                out[k] = ' '
            i = j
            continue
        if text.startswith('/*', i):
            j = text.find('*/', i + 2)
            j = n if j < 0 else j + 2
            for k in range(i, j):
                if out[k] != '\n':
                    out[k] = ' '
            i = j
            continue
        if text[i] in ('"', "'", '`'):
            quote = text[i]
            j = i + 1
            while j < n:
                if text[j] == '\\':
                    j += 2
                    continue
                if text[j] == quote:
                    j += 1
                    break
                j += 1
            for k in range(i, min(j, n)):
                if out[k] != '\n':
                    out[k] = ' '
            i = j
            continue
        i += 1
    return ''.join(out)


def check_balance(path):
    raw = path.read_text(encoding='utf-8')
    code = strip_qml(raw)
    stack = []
    pairs = {')': '(', ']': '[', '}': '{'}
    i = 0
    while i < len(code):
        ch = code[i]
        # A slash immediately after an expression boundary can begin a JS regex.
        # Skip it so character classes and groups do not look like QML delimiters.
        if ch == '/':
            k = i - 1
            while k >= 0 and code[k] in ' \t\n':
                k -= 1
            if k < 0 or code[k] in '(,=:[!&|?{};':
                j = i + 1
                in_class = False
                while j < len(code) and code[j] != '\n':
                    if code[j] == '\\':
                        j += 2
                        continue
                    if code[j] == '[':
                        in_class = True
                    elif code[j] == ']':
                        in_class = False
                    elif code[j] == '/' and not in_class:
                        j += 1
                        while j < len(code) and code[j].isalpha():
                            j += 1
                        break
                    j += 1
                i = j
                continue
        if ch in '([{':
            stack.append((ch, i))
        elif ch in ')]}':
            if not stack or stack[-1][0] != pairs[ch]:
                return False, f'unmatched {ch} near offset {i}'
            stack.pop()
        i += 1
    if stack:
        ch, pos = stack[-1]
        return False, f'unclosed {ch} near offset {pos}'
    return True, ''


cfg = ROOT / 'theme.cfg'
entry = ROOT / 'theme.qml'
require(cfg.is_file(), 'theme.cfg is missing')
require(entry.is_file(), 'theme.qml is missing')
if cfg.exists():
    cfg_text = cfg.read_text(encoding='utf-8')
    require(bool(re.search(r'^name:\s*\S', cfg_text, re.M)), 'theme.cfg has no required name')
    require(bool(re.search(r'^version:\s*\S', cfg_text, re.M)), 'theme.cfg has no version')
if entry.exists():
    root_text = entry.read_text(encoding='utf-8')
    require(bool(re.search(r'FocusScope\s*\{', root_text)), 'theme.qml root is not a FocusScope')

required = [
    'pages/HomePage.qml', 'pages/LibraryPage.qml', 'pages/SurpriseMePage.qml', 'pages/DiscoverPage.qml',
    'pages/SuggestionsPage.qml', 'pages/FavouritesPage.qml', 'pages/DetailPage.qml',
    'ui/SearchOverlay.qml', 'ui/VirtualKeyboard.qml', 'ui/HomeMediaTile.qml', 'core/Theme.qml', 'core/Shortcuts.js',
    'core/Discovery.js', 'core/Suggestions.js', 'core/VideoControls.js', 'core/Clipboard.js', 'ui/StoreRecommendationDetails.qml',
    'core/AWNext.js', 'core/AWNextClient.qml', 'core/StoreRecommendations.js', 'core/StoreRecommendationsClient.qml', 'tools/orbit_aw_bridge.py',
    'tools/run_orbit_aw_bridge.bat', 'tools/run_orbit_aw_bridge.sh',
    'tools/test_aw_bridge.py', 'tools/test_steam_proxy.py', 'tools/test_aw_service_install.sh', 'tools/test-awnext.js', 'tools/test-details-achievements.js', 'tools/test-store-recommendations.js', 'tools/test-paste.js',
    'RetroAchievements/CheevosData.qml', 'RetroAchievements/qmldir', 'LICENSE', 'LICENSE-REPRISE-MIT',
    'ui/SpringBehavior.qml', 'tools/check-qml-syntax.py',
]
for rel in required:
    require((ROOT / rel).is_file(), f'required file missing: {rel}')

qml_files = sorted(ROOT.rglob('*.qml'))
js_files = sorted(ROOT.rglob('*.js'))
for path in qml_files + js_files:
    ok, msg = check_balance(path)
    require(ok, f'{path.relative_to(ROOT)}: {msg}' if msg else f'{path.relative_to(ROOT)} has unbalanced delimiters')

# Check quoted relative directory imports and direct QML file sources.
for path in qml_files:
    text = path.read_text(encoding='utf-8')
    for rel in re.findall(r'^\s*import\s+"([^"]+)"', text, re.M):
        target = (path.parent / rel).resolve()
        require(target.exists(), f'{path.relative_to(ROOT)} imports missing path: {rel}')
    for rel in re.findall(r'\bsource\s*:\s*"((?:\.\.?/)?[^"\n]+\.qml)"', text):
        target = (path.parent / rel).resolve()
        require(target.is_file(), f'{path.relative_to(ROOT)} loads missing QML file: {rel}')

# Feature regressions covered by this revision. These checks deliberately assert
# behavior that can be verified without a running Pegasus/Qt executable.
discover = (ROOT / 'pages/DiscoverPage.qml').read_text(encoding='utf-8')
home = (ROOT / 'pages/HomePage.qml').read_text(encoding='utf-8')
homeart = (ROOT / 'core/HomeArtwork.js').read_text(encoding='utf-8')
theme_core = (ROOT / 'core/Theme.qml').read_text(encoding='utf-8')
shell = entry.read_text(encoding='utf-8')
detail = (ROOT / 'pages/DetailPage.qml').read_text(encoding='utf-8')
launch = (ROOT / 'ui/LaunchOverlay.qml').read_text(encoding='utf-8')
settings = (ROOT / 'ui/SettingsOverlay.qml').read_text(encoding='utf-8')
ring = (ROOT / 'ui/FocusRing.qml').read_text(encoding='utf-8')
home_tile = (ROOT / 'ui/HomeMediaTile.qml').read_text(encoding='utf-8')
shortcuts = (ROOT / 'core/Shortcuts.js').read_text(encoding='utf-8')
bridge = (ROOT / 'tools/orbit_aw_bridge.py').read_text(encoding='utf-8')
settings = (ROOT / 'ui/SettingsOverlay.qml').read_text(encoding='utf-8')
require('Discovery.reshuffleGameList(games, previousGame || currentGame, Math.random)' in discover and 'if (!localOnly) return;' in discover, 'Surprise Me does not reshuffle the full Pegasus library on page entry')
require('function enter()' in discover and 'buildList(currentGame)' in discover, 'Surprise Me does not build a fresh deck whenever the page is visited')
require('muted: false' in discover and 'volume: Theme.trailerVolume' in discover, 'Discover trailer audio is not enabled/configurable')
require('readonly property int mode: localOnly ? 0 : 1' in discover, 'Discover and Surprise Me are not split into distinct page modes')
require('"dpad", label: "Next pick"' in discover, 'Discover HintBar does not advertise its actual next-pick action')
require('HomeArtwork.tileArtwork' in home and 'screenshotList' in homeart and 'bannerList' in homeart, 'Home cards do not select screenshot/banner artwork')
require('HomeMediaTile {' in home and 'CoverCard {' not in home, 'Home rail is not using its dedicated media tile')
require('cellWidth: cellHeight * 16 / 9' in home and 'fillMode: Image.PreserveAspectFit' in home_tile, 'Home media tiles are not wide and non-cropping')
require('logoSource' in home_tile and 'root.game.title' in home_tile, 'Home media tiles do not overlay a logo/title')
require('Shortcuts.isCustomizeShortcut(event)' in shell and 'api.keys.isMenu(event)' not in shell, 'Customize is still bound to the Guide/PS/Menu key')
require('1048587' in shortcuts and '16842752' in shortcuts and 'Shortcuts.isCustomizeShortcut(event)' in settings, 'Start/Share customize shortcuts are not wired')
require('BackgroundStage {' in shell and 'root.detailOpen' in shell, 'Shell lost its normal background stage/detail layering')
require('Video {' in shell and 'muted: true' in shell and 'volume: 0' in shell, 'Details trailer is not configured as muted background media')
require('mediaItems' in detail and 'kind: "video"' in detail, 'Details media strip does not include the trailer')
require('VideoOutput.PreserveAspectFit' in detail and 'Theme.trailerVolume' in detail, 'Fullscreen trailer media is not wired')
require('Theme.loadSettings()' in shell and 'SettingsOverlay' in shell, 'In-theme customization is not wired')
require('signal closeRequested()' in settings and 'root.closeRequested()' in settings, 'Settings overlay does not request closure through the shell')
require('root.open =' not in settings and 'visible: open' in settings and 'focus: open' in settings, 'Settings overlay can overwrite its parent binding or remain active while hidden')
require('onCloseRequested: root.closeSettings()' in shell and 'Qt.callLater(function()' in shell, 'Settings overlay closure/focus restoration is not shell-owned and deferred')
require('Theme.loadSettings()' in shell and 'api.memory.set("Orbit Accent"' in theme_core and 'Orbit Home Art' in theme_core, 'Customization does not persist to Pegasus memory')
require('border.color: Theme.accent' in ring, 'Focus ring is not connected to the customization accent')
require('PauseAnimation { duration: overlay.countdownMs }' in launch and 'function cancel()' in launch, 'Launch cancel window is missing')
require('if (root.focusTarget && root.focusTarget.currentGame)' in shell, 'Global accept action does not route games to Details')
require('IGDB.ratingInfo(game)' in detail and 'IGDB.ratingInfo(currentGame)' in discover and 'IGDB.ratingInfo(currentGame)' in home, 'IGDB ratings are not wired into Home, Discover, and Details')
require('"Suggestions"' in shell and 'pages/SuggestionsPage.qml' in shell, 'Suggestions is not wired into the tab navigation')
suggestions = (ROOT / 'pages/SuggestionsPage.qml').read_text(encoding='utf-8')
suggestions_helpers = (ROOT / 'core/Suggestions.js').read_text(encoding='utf-8')
library = (ROOT / 'pages/LibraryPage.qml').read_text(encoding='utf-8')
cover_card = (ROOT / 'ui/CoverCard.qml').read_text(encoding='utf-8')
require('function refreshPicks()' in suggestions and 'recommendationClient.refresh()' in suggestions and 'targetCount: 20' in (ROOT / 'core/StoreRecommendationsClient.qml').read_text(encoding='utf-8'), 'Suggestions does not replace the current list with a fresh 20-game recommendation set')
require('SortFilterProxyModel' not in suggestions and 'Missing files' not in suggestions and 'Unplayed' not in suggestions, 'Suggestions still exposes the removed Unplayed/Missing Files sections')
require('missing === true' in suggestions_helpers and 'function isUnplayed' in suggestions_helpers, 'Pegasus missing/unplayed helper classifications were removed from the shared helper')
require('game.rating' in suggestions_helpers and 'Theme.showRatings' in cover_card, 'Native Pegasus ratings are not surfaced on cover cards')
require('signal launchRequested(var game)' in home and 'page.launchRequested(page.currentGame)' in home and 'onLaunchRequested(game)' in shell, 'Home Play action is not connected to the shell launch path')
require('game.missing === true' in shell, 'Shell does not guard launches for Pegasus missing-file entries')

# 2.1.0 additions: clipboard paste and local AW Next integration.
keyboard = (ROOT / 'ui/VirtualKeyboard.qml').read_text(encoding='utf-8')
clipboard = (ROOT / 'core/Clipboard.js').read_text(encoding='utf-8')
aw_client = (ROOT / 'core/AWNextClient.qml').read_text(encoding='utf-8')
aw_helper = (ROOT / 'tools/orbit_aw_bridge.py').read_text(encoding='utf-8')
search_overlay = (ROOT / 'ui/SearchOverlay.qml').read_text(encoding='utf-8')
achievements = (ROOT / 'pages/AchievementsPage.qml').read_text(encoding='utf-8')
require('action: "paste"' in keyboard and 'clipboardBuffer.canPaste' in keyboard and 'clipboardBuffer.paste()' in keyboard, 'Virtual keyboard does not expose a guarded system clipboard paste action')
require('onPasted:' in search_overlay and 'Clipboard.searchLine(value)' in search_overlay, 'Global search does not normalize pasted multi-line text')
require('function appendPastedText' in achievements and 'Clipboard.singleLine(value)' in achievements, 'RetroAchievements credentials do not accept pasted single-line values')
require('bridge-game' in aw_helper and 'self._events = deque(maxlen=128)' in aw_helper and '127.0.0.1' in aw_helper, 'AW Next helper does not use the documented request protocol with a loopback event history')
require('requestGame(game, refresh)' in aw_client and 'pendingRefresh' in aw_client and 'queuedPegasusGame' in aw_client and 'AWNext.hasNewUnlock' in aw_client, 'AW Next client does not load achievements, queue game lookups, and process live unlock events')
require('client.queuedPegasusGame !== requestedGame' in aw_client, 'AW Next client can display a stale response after the user selects another game')
require('Access-Control-Allow-Origin' not in aw_helper, 'AW Next helper must not grant wildcard browser CORS')
require('awNextClientLoader.item' in shell and 'item.awNextClient = Qt.binding' in shell, 'AW Next client is not injected into the Achievements page')
require('sorters: [ StringSorter { roleName: \"title\" } ]' in achievements and 'sorters: StringSorter {' not in achievements, 'Achievements game proxy does not use an explicit sorter list')
require('font.letterSpacing: Theme.dp(0.6)' in achievements, 'Achievements provider tabs do not use the Qt font.letterSpacing property')
require(not re.search(r'^\s*letterSpacing\s*:', achievements, re.M), 'Achievements page contains an invalid unqualified Text.letterSpacing assignment')
require('visible: page.providerMode === \"awnext\"' in achievements and 'model: awSortedGames' in achievements, 'Achievements AW Next view/game list is not visible and model-bound')
require('onStatusChanged: {\n                        if (!isActive)' in shell and 'visible: root.activePageLoadError !== \"\"' in shell, 'Shell does not display a fallback for page Loader errors')



# 2.3.0 additions: PS5-style achievement summary/full-screen browser, Greeny removal,
# and library-aware Steam recommendations with external media.
recs_js = (ROOT / 'core/StoreRecommendations.js').read_text(encoding='utf-8')
recs_client = (ROOT / 'core/StoreRecommendationsClient.qml').read_text(encoding='utf-8')
bridge_source = (ROOT / 'tools/orbit_aw_bridge.py').read_text(encoding='utf-8')
recommendation_client = (ROOT / 'core/StoreRecommendationsClient.qml').read_text(encoding='utf-8')
require('RotatingFileHandler' in bridge_source and 'ORBIT_LOG_MAX_BYTES' in bridge_source and 'configure_logging()' in bridge_source, 'Bridge does not configure a bounded rotating diagnostic log file')
require('log_event("awnext_connecting"' in bridge_source and 'log_event("awnext_connected"' in bridge_source and 'log_event("awnext_connection_error"' in bridge_source and 'log_event("awnext_game_lookup_timeout"' in bridge_source, 'AW Next connection and game lookup lifecycle events are not logged')
require('def log_event(' in bridge_source and 'LOG_SAFE_FIELDS' in bridge_source and 'authorization' in bridge_source, 'Structured logging is missing its safe-field/secret-redaction boundary')
require('"/client-log"' in bridge_source and 'qml.' in bridge_source, 'Loopback QML client-log endpoint is missing')
require('"logging"' in bridge_source and 'ORBIT_LOG_PATH' in bridge_source, 'Bridge diagnostics do not report the active log file')
require('function writeLog(event, details, level)' in recommendation_client and '"/client-log"' in recommendation_client, 'Recommendation client is not forwarding diagnostics into the bridge log')
require('appdetails_batch_finished' in recommendation_client and 'steam_search_wave_finished' in recommendation_client and 'recommendation_load_empty' in recommendation_client, 'Recommendation search/filter progress events are not logged')
require('pageContext: "discover"' in (ROOT / 'pages/DiscoverPage.qml').read_text(encoding='utf-8') and 'pageContext: "suggestions"' in (ROOT / 'pages/SuggestionsPage.qml').read_text(encoding='utf-8'), 'Discover and Suggestions logs cannot be distinguished')
require('orbit-logs.sh' in (ROOT / 'README.md').read_text(encoding='utf-8'), 'README does not document the Orbit log helper')

service_installer = (ROOT / 'tools/install-orbit-aw-bridge.sh').read_text(encoding='utf-8')
suggestions = (ROOT / 'pages/SuggestionsPage.qml').read_text(encoding='utf-8')
require('function profile(games)' in recs_js and 'function scoreCandidate(candidate, p)' in recs_js, 'Store recommendation scorer does not build from the local library')
require('/steam/featured' in recs_client and '/steam/appdetails?appids=' in recs_client, 'Store recommendation client does not use the local Steam catalog proxy')
require('recommendations.total' in recs_js and 'Math.min(28' in recs_js, 'Recommendation scorer does not apply a popularity guard')
require('class SteamStoreProxy' in aw_helper and 'def featured(' in aw_helper and 'def search(' in aw_helper and 'def appdetails(' in aw_helper, 'Local helper does not expose the allow-listed Steam Store proxy')
require('ThreadPoolExecutor(max_workers=min(2, len(ids)))' in aw_helper and 'urlencode({"appids": str(appid)' in aw_helper, 'Full Steam appdetails are not fetched one AppID at a time with conservative bounded concurrency')
require('/steam/featured' in aw_helper and '/steam/search' in aw_helper and '/steam/appdetails' in aw_helper, 'Local helper Steam proxy HTTP routes are incomplete')
require('127.0.0.1' in aw_helper and 'MAX_STEAM_RESPONSE' in aw_helper, 'Steam proxy is missing loopback/sized-response protections')
require('function refreshPicks()' in suggestions and 'recommendationClient.refresh()' in suggestions, 'Suggestions has no explicit refresh-picks action')
require('PillButton' in suggestions and 'label: recommendationClient.loading ? "Refreshing…" : "Refresh picks"' in suggestions, 'Suggestions refresh action is not visible or does not show loading state')
require('refreshControl.forceActiveFocus()' in suggestions and 'else refreshControl.forceActiveFocus()' in suggestions, 'Suggestions controller cannot navigate from the first grid row to Refresh picks')
require('var requestTimeout = isAppDetails ? 25000' in recs_client and 'watchdogTimeout = requestTimeout + 5000' in recs_client and '127.0.0.1:8765' in recs_client, 'Recommendations lack local helper routing, bounded request timeouts or the independent XHR watchdog')
require('request_success_callback_failed' in recs_client and 'request_http_completed' in recs_client and 'recoverStalledPipeline' in recs_client, 'Recommendation XHR callbacks are not exception-safe or recoverable')
require('function selectCandidateIds(personalizedGroups, featuredGroups, limit, excludedIds, randomFn)' in recs_js and 'Recs.selectCandidateIds' in recs_client and 'Recs.topSeedQueries(profile, pageOffset, Math.random)' in recs_client, 'Personalized candidates are not sampled with per-session randomness')

require('function normalizeMovies(items)' in recs_js and 'movies: normalizeMovies(data.movies)' in recs_js, 'Steam Store trailer quality variants are not normalized into playable URLs')
request_details = recs_client[recs_client.find('function requestDetails('):]
require('detailReady(recommendation)' in request_details and 'xhr.open(' not in request_details, 'Opening a recommendation re-fetches metadata already loaded into the catalog')
require('screenshots' in recs_js and 'movies' in recs_js and 'storeUrl' in recs_js, 'External recommendation data does not normalize screenshots, trailers, and store links')
recommendation_card = (ROOT / 'ui/RecommendationCard.qml').read_text(encoding='utf-8')
require('recommendedGames' in suggestions and 'RECOMMENDED FOR YOU' in recommendation_card and 'property int targetCount: 20' in recs_client, 'Suggestions page does not expose the fixed 20-game recommendation grid')
recommendation_details = (ROOT / 'ui/StoreRecommendationDetails.qml').read_text(encoding='utf-8')
require('recommendationOpen' in suggestions and 'StoreRecommendationDetails {' in suggestions and 'onStoreRequested: page.openStore()' in suggestions and 'Qt.openUrlExternally(item.storeUrl)' in suggestions, 'External recommendations do not have a shared no-launch Store details view')
require('StoreRecommendationDetails {' in discover and 'openRecommendationDetails()' in discover, 'Discover recommendations do not open the shared Store details view')
require('root.screenshots' in recommendation_details and 'Video {' in recommendation_details and 'storeRequested()' in recommendation_details, 'Shared recommendation details do not display screenshots, trailers and Store action')
require('stepScreenshot(delta)' in recommendation_details and 'scrollToSection(' in recommendation_details and 'scrollBy(delta)' in recommendation_details, 'Shared recommendation details are not controller-scrollable')
require('property bool screenshotLightbox: false' in recommendation_details and 'visible: root.screenshotLightbox' in recommendation_details and 'root.screenshotLightbox = true' in recommendation_details, 'Steam screenshot gallery cannot open a fullscreen image viewer')
pill_button = (ROOT / 'ui/PillButton.qml').read_text(encoding='utf-8')
require('root.icon === "refresh"' in pill_button and 'icon: "refresh"' in suggestions, 'Suggestions refresh button is missing its dedicated icon')

require('readonly property var statItems' in recommendation_details and 'readonly property var infoItems' in recommendation_details and 'root.descriptionText' in recommendation_details, 'Steam Details is missing structured Pegasus-style metadata/About sections')
require('onRecommendationChanged:' in recommendation_details and 'content.contentY = 0' in recommendation_details, 'Opening a different recommendation can retain the previous details scroll position')
require('api.keys.isDetails(event)' in recommendation_details and 'event.accepted = true' in recommendation_details, 'Steam Details lets the shell reinterpret its controller input as preview fullscreen')
require('property bool localOnly: false' in discover and 'readonly property int mode: localOnly ? 0 : 1' in discover, 'Discover/Surprise Me mode split is missing')
surprise_me = (ROOT / 'pages/SurpriseMePage.qml').read_text(encoding='utf-8')
require('localOnly: true' in surprise_me and 'pages/SurpriseMePage.qml' in shell, 'Dedicated Surprise Me page/tab is not wired into the shell')
require('modeBar' not in discover and 'recommendationExpiry' not in discover, 'Discover still has an internal focus trap or timed auto-skip')
require('chromeRequested()' in discover and 'page.forceActiveFocus()' in discover, 'Discover does not restore focus after opening/closing overlays')
require('canonicalLibraryTitle' in recs_js and 'targetId === 1321440' not in recs_js, 'Installed-title matching contains a hardcoded Cassette Beasts AppID exception')
require('function sortCandidates(items, randomFn)' in recs_js and 'var weight = Math.exp(-Math.min(delta, 55) / 26)' in recs_js and 'function shuffle(items, randomFn)' in recs_js, 'Steam recommendations do not use weighted random ranking between sessions')
require('onVisibleChanged:' in recommendation_details and 'trailer.stop()' in recommendation_details, 'Steam trailer is not stopped when its details overlay closes')
require('label: "Retry"' in discover and 'recommendationClient.load();' in discover[discover.find('if (api.keys.isAccept(event))'):discover.find('if (event.key === Qt.Key_Up)')], 'Discover does not offer a working retry when the recommendation deck is empty')
require('systemctl --user enable orbit-aw-bridge.service' in service_installer and 'systemctl --user restart orbit-aw-bridge.service' in service_installer and 'Restart=always' in service_installer, 'Linux bridge service does not start on login and restart after failure')
require('greeny_dir' not in service_installer and 'Greeny' not in service_installer, 'Removed Greeny configuration remains in the installer')
require('id: achievementSummary' in detail and 'page.featuredAchievements' in detail and 'openAchievementsOverlay' in detail, 'Details is missing the clickable PS5-style achievement summary')
require('property bool achievementsOverlay' in detail and 'id: achievementList' in detail and 'ListView.Contain' in detail, 'Full achievement overlay is not scrollable/controller-stable')
require('section === 2' in detail and 'section === 3' in detail and 'body.y + shots.y' in detail and 'body.y + trophies.y' in detail, 'Details sections do not place screenshots before achievements')
require('Greeny' not in detail and 'greeny' not in detail and 'greenyClient' not in shell, 'Greeny provider was not fully removed from runtime QML')

# 2.3.1 fixes verified against the user's Qt 5.15 log and screenshot.
require(not re.search(r'^\s*rowSpacing\s*:', suggestions, re.M), 'Suggestions assigns unsupported GridView.rowSpacing')
require(not re.search(r'^\s*columnSpacing\s*:', suggestions, re.M), 'Suggestions assigns unsupported GridView.columnSpacing')
require(not re.search(r'^\s*columns\s*:\s*page\.columns', suggestions, re.M), 'Suggestions assigns unsupported GridView.columns')
require('cellWidth: page.cellWidth' in suggestions and 'onCountChanged:' in suggestions, 'Suggestions grid does not use native cell sizing / first-selection recovery')
require('readonly property Item focusedArtItem: currentItem ? currentItem.artItem : null' in suggestions, 'Suggestions grid does not expose selected artwork to the Orbit shell')
require('readonly property Item artItem: recommendationCard' in suggestions, 'Suggestions delegates do not expose the selected recommendation artwork anchor')
require('recommendation: page.activeAt(index)' in suggestions and 'CoverCard {' not in suggestions, 'Steam recommendation records are incorrectly passed to the Pegasus CoverCard')
require('refreshControl' in suggestions and 'loadMoreRecommendations' not in suggestions, 'Suggestions still uses the old Load More workflow instead of a refresh action')
require('Math.max(1, (page.cellWidth - page.gap) * 1.5 + page.gap)' in suggestions, 'Suggestions grid cell height can be zero during initial layout')
require('Component.onCompleted:' in suggestions and 'recommendationClient.load()' in suggestions, 'Suggestions does not load recommendations when the page opens')
require('page.stepShot(step)' in detail and 'page.cycleAchievementFilter(step)' in detail, 'Details D-pad actions are missing')
require('currentIndex: page.shotIndex' in detail and 'function stepShot(step)' in detail, 'Details screenshot selection is not bound to the active media index')
require('cacheBuffer: Math.max(0, height * 2)' in detail, 'Achievement ListView can pass a negative cache buffer')
require('achievementHeaderRow.implicitHeight' in detail and 'achievementFilterRow.height' in detail, 'Achievement ListView does not fit its actual overlay layout')
platform_icon = (ROOT / 'ui/PlatformIcon.qml').read_text(encoding='utf-8')
require('hasBundledIcon' in platform_icon and 'root.hasBundledIcon ? Qt.resolvedUrl' in platform_icon, 'Platform icon does not safely fall back for unsupported collection IDs')
require('fetched = ({})' in recs_client and 'Recs.isInLibrary(rec, libraryGames)' in recs_client and 'previousRecommendations = recommendations.slice(0)' in recs_client and 'workingRecommendations' in recs_client, 'Steam recommendation retries, progressive refresh or installed-title filtering are not robust')
require('trailerCache' in recs_client and 'trailerRequests' in recs_client and 'requestJson("/steam/trailer?appid=" + encodeURIComponent(String(id)) + "&cc=it&l=english", -1' in recs_client, 'Steam trailer requests are coupled to list pagination or are not cached/deduplicated')



require('def assets(self, appids, cc="it", language="english"):' in bridge, 'Steam hashed asset lookup endpoint is missing')
require('IStoreBrowseService/GetItems/v1' in bridge and 'include_assets' in bridge, 'Steam asset lookup does not use StoreBrowse metadata')
require('def diagnostics(self)' in bridge and '/steam/diagnostics' in bridge and 'SteamUpstreamError' in bridge and 'retryAfter' in bridge, 'Steam bridge does not expose actionable diagnostics or preserve rate-limit status')
require('STEAM_APPDETAILS_MIN_INTERVAL = 1.0' in bridge and 'STEAM_SEARCH_MIN_INTERVAL = 0.75' in bridge, 'Steam upstream requests are not conservatively paced')
require('def _read_disk_cache' in bridge and 'def _write_disk_cache' in bridge and 'os.chmod(temp_name, 0o600)' in bridge, 'Steam catalog cache is not persistent and permission-restricted')
require('function isRateLimitError(message)' in recs_client and 'requestDiagnostics(function(info)' in recs_client, 'Empty recommendation states do not surface rate-limit/cache/permission diagnostics')
require('def _is_client_disconnect(exc: BaseException)' in bridge and 'self.close_connection = True' in bridge, 'Expected Qt trailer disconnects are not handled quietly')
require('portraitCandidates' in recs_js and '/steam/assets?appids=' in recs_client, 'Recommendation cover enrichment is missing')
require('historyLimit: 1000' in recs_client and '/steam/recommendation-history' in recs_client and 'Recs.mergeRecentHistory(ids, client.recentlyShownIds, client.historyLimit)' in recs_client and 'function refresh()' in recs_client and 'targetCount = 20' in recs_client and 'var windows = [700, 550, 400, 250, 150, 75, 0]' in recs_client, 'Recommendation refresh does not persist chronological recency, relax exclusions, or request 20 games')
require('function mergeRecentHistory(serverIds, localIds, limit)' in recs_js and 'merged.splice(oldIndex, 1)' in recs_js and 'var parallelLimit = 2' in recs_client and 'usefulCount' in recs_client, 'Recommendation history order or concurrent/fill-until-sufficient search logic is missing')
require('function weightedFromPairs' in recs_js and 'var pinnedTitles = Math.min(4, titlePairs.length)' in recs_js and 'franchiseSearchSeed' in recs_js and 'Number(g.playTime)' in recs_js and 'genericTerms' in recs_js, 'Recommendation seed queries do not prioritize more played franchises while excluding broad generic terms')
require('function isLikelyNonGameSearchItem' in recs_js and 'Recs.isLikelyNonGameSearchItem(items[i])' in recs_client, 'Obvious DLC/soundtrack/pack search results are not filtered before AppDetails')
require('root.recommendation.screenshots' not in recommendation_details and 'SCREENSHOTS' in recommendation_details and 'CapsLabel { text: "ABOUT"' in recommendation_details, 'Steam Details has not been reorganized into native-style About and screenshot sections')
require('videoFullscreen = false;' in discover[discover.find('function openRecommendationDetails()'):discover.find('function closeRecommendationDetails()')], 'Opening Steam Details does not explicitly clear preview fullscreen')
require('function requestNextRecommendationBatch()' in discover and 'waitingForRecommendationBatch' in discover, 'Discover does not advance to the first newly loaded title at a deck boundary')
require('function skipCurrent()' in discover and 'pickNext(true);' in discover[discover.find('function skipCurrent()'):discover.find('onCurrentGameChanged:')], 'Y/Triangle does not advance exactly like D-pad in both decks')
require('Math.min(50, items.length)' in recs_client and 'preparedPersonalized.push((personalizedGroups[p] || []).slice(0, 50))' in recs_js, 'Steam candidate pool is still capped to the first ten search hits')
require('page.mode === 0 && page.showQueue' in discover and 'MORE TO DISCOVER' not in discover, 'Steam Discover still shows the unnecessary More to Discover queue/header')
require('"Achievements"' not in shell and 'pages/AchievementsPage.qml' not in shell, 'Dedicated Achievements tab remains in navigation')
require('hasAchievements: !isSwitchGame() && achievementProvider !== "" && achievementTotal > 0' in detail and 'visible: page.hasAchievements' in detail, 'Details still shows empty/unsupported achievement sections')

# Verify literal local assets exist relative to the QML/JS file that uses them.
for path in qml_files + js_files:
    text = path.read_text(encoding='utf-8')
    for rel in sorted(set(re.findall(r'["\']((?:\.\./)*assets/[^"\']+)["\']', text))):
        target = (path.parent / rel).resolve()
        require(target.exists(), f'{path.relative_to(ROOT)} references missing local asset: {rel}')

# Video controls / fullscreen behaviors added in Orbit 1.4.0.
video_controls = (ROOT / 'core/VideoControls.js').read_text(encoding='utf-8')
require('VideoControls.seekTarget' in discover and 'videoPlayer.seek' in discover, 'Discover ±5 second seeking is not wired')
require('property bool videoFullscreen: false' in discover and 'videoFullscreen = !videoFullscreen' in discover, 'Discover fullscreen toggle is missing')
require('VideoOutput.PreserveAspectFit' in discover and 'visible: !page.videoFullscreen' in discover, 'Discover fullscreen framing or UI suppression is missing')
require('root.discoverVideoFullscreen' in shell and 'anchors.top: root.discoverVideoFullscreen ? parent.top : tabBar.bottom' in shell, 'Discover fullscreen does not expand over shell chrome')
require('previewFullscreenRequested' in detail and 'root.openDetailPreviewFullscreen()' in shell, 'Details Play-up fullscreen promotion is not connected')
require('previewFullscreenPlayer.seek' in shell and 'detailVideoResumePosition' in shell, 'Details preview fullscreen does not seek/resume at its current position')
require('muted: false' in shell and 'volume: Theme.trailerVolume' in shell and 'audioRole: MediaPlayer.VideoRole' in shell, 'Details preview fullscreen audio is not enabled/configurable')
bridge = (ROOT / 'tools/orbit_aw_bridge.py').read_text(encoding='utf-8')
require('def do_HEAD(self)' in bridge and 'head_only=True' in bridge and 'Accept-Ranges' in bridge, 'Steam trailer proxy does not support media-player HEAD/range probing')
require('quality_order = ("720", "1080", "480", "360", "max")' in bridge and 'def _is_mp4(path: Path)' in bridge and 'def _is_webm(path: Path)' in bridge, 'Steam trailer proxy lacks quality fallback or MP4 validation')
require('detailTrailer.pause()' in shell and 'detailTrailer.seek(detailVideoResumePosition)' in shell, 'Details preview does not pause/resume muted around fullscreen')
require('mediaLightboxChanged' in detail and 'detailTrailer.pause()' in shell, 'Details media viewer does not pause the ambient muted preview')
require('VideoControls.seekTarget' in detail and 'lightboxVideoPlayer.seek' in detail and 'audioRole: MediaPlayer.VideoRole' in detail, 'Details media viewer ±5 second seeking or audio role is not wired')
require('anchors.margins: page.videoFullscreen ? 0' in detail and 'visible: !page.videoFullscreen' in detail, 'Details video viewer does not fill the screen or hide its counter')
require('▶  TRAILER' not in detail and 'anchors.centerIn: parent' not in detail[detail.find('id: lightboxView'):], 'Details fullscreen viewer still has the redundant center trailer overlay')
require('function seekTarget' in video_controls and 'function canSeek' in video_controls, 'Shared video seek helper is missing')
require('readonly property int easeSoft: Easing.OutCubic' in theme_core and 'readonly property int easeFocus: Easing.OutQuint' in theme_core, 'Shared motion easing tokens are missing')
require('readonly property bool ambientMotion: motionLevel === 2' in theme_core and 'motionLevel === 0 ? 0.0' in theme_core, 'Full/Reduced/Off motion modes are not centrally controlled')
focus_ring = (ROOT / 'ui/FocusRing.qml').read_text(encoding='utf-8')
home_tile_motion = (ROOT / 'ui/HomeMediaTile.qml').read_text(encoding='utf-8')
background_stage = (ROOT / 'ui/BackgroundStage.qml').read_text(encoding='utf-8')
require('running: root.active && Theme.ambientMotion' in focus_ring and 'function onAmbientMotionChanged' in focus_ring, 'Focus ring animation is not gated by active focus and motion mode')
require('sheenSweep.restart()' in home_tile_motion and 'function onAmbientMotionChanged' in home_tile_motion, 'Home tile glint is not a cancellable one-shot Full-motion effect')
require(background_stage.count('running: root.ambientEnabled && Theme.ambientMotion') >= 1 and 'Theme.durAmbientSpin' in background_stage, 'Background ambient animations are not consistently gated')
require('running: Theme.ambientMotion' in discover and 'Theme.durOrbitalSpin' in discover, 'Discover decorative spin ignores reduced motion')
chip = (ROOT / 'ui/Chip.qml').read_text(encoding='utf-8')
context_menu = (ROOT / 'ui/ContextMenu.qml').read_text(encoding='utf-8')
search_overlay = (ROOT / 'ui/SearchOverlay.qml').read_text(encoding='utf-8')
achievements = (ROOT / 'pages/AchievementsPage.qml').read_text(encoding='utf-8')
achievements = (ROOT / 'pages/AchievementsPage.qml').read_text(encoding='utf-8')
require('Theme.accent' in discover and 'Qt.rgba(Theme.accent.r' in discover and '#8bf3d0' not in discover, 'Discover accent is not customizable')
require('Theme.accentWash' in chip and 'Theme.accentLine' in chip, 'Filter chips are not connected to the accent system')
require('Theme.glassSurface' in context_menu and 'color: focused ? Theme.accent' in context_menu, 'Context menu does not share the Orbit glass/accent treatment')
require('color: Theme.accent' in achievements, 'Achievement progress bar does not follow the selected accent')
require('durCursorBlink: 560' in theme_core and 'onRunningChanged: if (!running) on = true' in search_overlay, 'Search caret does not use the named blink token / safe static state')
require('dipMs: Math.round(260 * Theme.motionFactor)' in launch and 'PauseAnimation { duration: Math.round(120 * Theme.motionFactor) }' in launch, 'Launch fade/handoff ignores Motion Off')

# 2.6.0: spring motion system, recommendation match reasons, deck composition.
require('function springSpec(quick)' in theme_core and 'springMass: 0.55' in theme_core, 'Theme spring physics constants are missing')
require('Behavior {' in (ROOT / 'ui/SpringBehavior.qml').read_text(encoding='utf-8') and 'SpringAnimation' in (ROOT / 'ui/SpringBehavior.qml').read_text(encoding='utf-8'), 'SpringBehavior does not wrap Qt SpringAnimation')
require('function arrangeDeck(items, randomFn)' in recs_js and 'perFranchise[seed] = count + 1' in recs_js, 'recommendation decks are not capped per franchise')
require('_orbitReasons' in recs_js and 'franchiseInfo' in recs_js and 'developerInfo' in recs_js, 'recommendation match reasons are not derived from library evidence')
require('Because you play ' in recs_js and 'From the makers of ' in recs_js, 'match reason phrasing is missing')
require('_orbitReasons' in (ROOT / 'ui/RecommendationCard.qml').read_text(encoding='utf-8'), 'recommendation cards do not surface their match reason')
require('matchReasons' in (ROOT / 'ui/StoreRecommendationDetails.qml').read_text(encoding='utf-8'), 'Steam details do not show why a pick was recommended')
require('game.assets === undefined' in (ROOT / 'theme.qml').read_text(encoding='utf-8'), 'the shell does not route Steam cards away from the native Details page')
require('openRecommendationFromShell' in (ROOT / 'pages/SuggestionsPage.qml').read_text(encoding='utf-8'), 'Suggestions does not expose a shell entry point for Steam cards')
require('var assets = game.assets' in background_stage and 'game.headerImage' in background_stage, 'BackgroundStage crashes on non-Pegasus recommendation records')
require('swapPhase' in (ROOT / 'pages/DiscoverPage.qml').read_text(encoding='utf-8'), 'Discover does not dip its info panel on deck swaps')
require('swapPhase' in (ROOT / 'pages/SuggestionsPage.qml').read_text(encoding='utf-8'), 'Suggestions does not dip its grid on deck refreshes')

if errors:
    print(f'Orbit validation: FAIL ({len(errors)} issue(s), {checks} checks)')
    for error in errors:
        print(' -', error)
    sys.exit(1)
print(f'Orbit validation: PASS ({checks} structural checks; {len(qml_files)} QML files, {len(js_files)} JS files)')
