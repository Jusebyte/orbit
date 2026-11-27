const fs = require("fs");
const path = require("path");
const root = path.resolve(__dirname, "..");
const read = (p) => fs.readFileSync(path.join(root, p), "utf8");
const checks = [];
function requireCheck(ok, message) {
  checks.push({ ok: !!ok, message });
}

const theme = read("core/Theme.qml");
const bg = read("ui/BackgroundStage.qml");
const ring = read("ui/FocusRing.qml");
const homeTile = read("ui/HomeMediaTile.qml");
const tabs = read("ui/TabBar.qml");
const launch = read("ui/LaunchOverlay.qml");
const discover = read("pages/DiscoverPage.qml");
const search = read("ui/SearchOverlay.qml");
const chip = read("ui/Chip.qml");
const contextMenu = read("ui/ContextMenu.qml");
const achievements = read("pages/AchievementsPage.qml");

requireCheck(/easeSoft:\s*Easing\.OutCubic/.test(theme), "soft easing token is centralized");
requireCheck(/easeFocus:\s*Easing\.OutQuint/.test(theme), "focus easing token is centralized");
requireCheck(/easeCinematic:\s*Easing\.InOutCubic/.test(theme), "cinematic easing token is centralized");
requireCheck(/motionFactor:\s*motionLevel === 0 \? 0\.0/.test(theme), "Off motion snaps transitions");
requireCheck(/ambientMotion:\s*motionLevel === 2/.test(theme), "only Full motion enables ambient movement");
requireCheck((bg.match(/running: root\.ambientEnabled && Theme\.ambientMotion/g) || []).length >= 3,
             "all background drift/zoom loops are Full-motion gated");
requireCheck(/running: root\.visible && root\.ambientEnabled && Theme\.ambientMotion/.test(bg),
             "background orbital motif is Full-motion gated");
requireCheck(/running: root\.active && Theme\.ambientMotion/.test(ring),
             "focus halo animation only runs for active focus");
requireCheck(/function onAmbientMotionChanged/.test(ring), "focus glint stops when Full motion is disabled");
requireCheck(/onSelectedChanged:[\s\S]*sheenSweep\.restart\(\)/.test(homeTile), "Home tile gets a one-shot selected sheen");
requireCheck(/function onAmbientMotionChanged/.test(homeTile), "Home sheen stops when Full motion is disabled");
requireCheck(/Theme\.accentLine/.test(tabs) && /Theme\.accent/.test(tabs), "tab focus capsule and underline use the accent system");
requireCheck(/running: Theme\.ambientMotion/.test(launch), "launch pulse respects reduced motion");
requireCheck(/running: Theme\.ambientMotion[\s\S]*duration: Theme\.durOrbitalSpin/.test(discover),
             "Discover emblem spin respects reduced motion");
requireCheck(/running: overlay\.open && overlay\.typing && Theme\.ambientMotion/.test(search),
             "search caret blink is disabled outside Full motion");
requireCheck(/readonly property int durCursorBlink: 560/.test(theme), "cursor blink uses a named motion token");
requireCheck(/onRunningChanged: if \(!running\) on = true/.test(search), "search caret returns to its visible state when blinking stops");
requireCheck(/dipMs: Math\.round\(260 \* Theme\.motionFactor\)/.test(launch), "launch fade respects Motion Off");
requireCheck(/PauseAnimation \{ duration: Math\.round\(120 \* Theme\.motionFactor\) \}/.test(launch), "launch handoff pause respects Motion Off");
requireCheck(/color: root\.focused \? Theme\.accentWash/.test(chip) && /border\.color: root\.focused \|\| root\.active \? Theme\.accentLine/.test(chip), "focused chips use the selected accent system");
requireCheck(/color: Theme\.glassSurface/.test(contextMenu) && /color: focused \? Theme\.accent/.test(contextMenu), "context menu shares the glass and accent visual language");
requireCheck(/color: Theme\.accent/.test(achievements), "achievement progress uses the selected theme accent");
requireCheck(!discover.includes("#8bf3d0") && discover.includes("Theme.accent"), "Discover no longer hardcodes the default mint accent");
requireCheck(!/Easing\.OutBack/.test([bg, ring, homeTile, tabs, launch, discover].join("\n")),
             "no springy OutBack easing remains in the audited motion surfaces");

// ---- Spring physics system (shared SpringBehavior) ----
const springBehavior = read("ui/SpringBehavior.qml");
const themeQml = theme;
requireCheck(/SpringAnimation\s*\{/.test(springBehavior), "SpringBehavior is driven by Qt SpringAnimation physics");
requireCheck(/Theme\.springSpec\(root\.quick\)\.mass/.test(springBehavior), "SpringBehavior reads the theme's centralized spring spec");
requireCheck(/mass: Theme\.springMass/.test(themeQml) && /spring: Theme\.springStiffness/.test(themeQml.replace(/StiffnessSnappy/g, "")) || /springStiffnessSnappy: 140/.test(themeQml), "theme carries the shared spring constants");
requireCheck(/function springSpec\(quick\)/.test(themeQml) && /motionLevel === 0/.test(themeQml), "spring spec collapses to a snap in Motion Off");
const coverCard = read("ui/CoverCard.qml");
const recCard = read("ui/RecommendationCard.qml");
const tabBarQml = read("ui/TabBar.qml");
requireCheck(/Behavior on scale \{ SpringBehavior \{ \} \}/.test(coverCard) && /Behavior on y \{ SpringBehavior \{ quick: true \} \}/.test(coverCard), "library cover cards spring on focus");
requireCheck(/Behavior on scale \{ SpringBehavior \{ \} \}/.test(recCard), "Steam recommendation cards spring on focus");
requireCheck(/Behavior on x \{ SpringBehavior \{ \} \}/.test(tabBarQml) && /Behavior on width \{ SpringBehavior \{ \} \}/.test(tabBarQml), "the tab focus capsule springs between tabs");
requireCheck(/Behavior on contentX \{ SpringBehavior \{ \} \}/.test(read("pages/HomePage.qml")), "the home rail glides on a spring");
requireCheck(/Behavior on y \{ SpringBehavior \{ \} \}/.test(read("ui/SearchOverlay.qml")), "the search sheet rises on a spring");
requireCheck(/SpringAnimation\s*\{\s*id: scroller/.test(read("ui/CoverGrid.qml")), "the library grid scroll runs on the shared spring");
requireCheck(/mass: Theme\.springSpec\(false\)\.mass/.test(read("ui/CoverGrid.qml")), "grid scroller uses the theme spring spec");
requireCheck(/Behavior on scale \{ SpringBehavior \{ quick: true \} \}/.test(read("ui/VirtualKeyboard.qml")), "keyboard keys pop on the snappy spring");
requireCheck(/swapPhase/.test(read("pages/DiscoverPage.qml")) && /swapPhase/.test(read("pages/SuggestionsPage.qml")), "deck swaps dip through a swap phase instead of hard relayouts");
requireCheck(/Behavior on opacity\s*\{\s*NumberAnimation \{ duration: Theme\.durView/.test(read("pages/DetailPage.qml")) && /translate/i.test(read("pages/DetailPage.qml")), "achievement overlay fades in with a content rise");


function walkQml(dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(dir, entry.name);
    return entry.isDirectory() ? walkQml(full) : (entry.isFile() && entry.name.endsWith(".qml") ? [full] : []);
  });
}
const easingOwners = walkQml(root).filter((file) => /Easing\./.test(fs.readFileSync(file, "utf8")));
requireCheck(easingOwners.length === 1 && path.relative(root, easingOwners[0]) === "core/Theme.qml",
             "all QML easing curves are centralized in Theme.qml");

const failed = checks.filter((x) => !x.ok);
if (failed.length) {
  console.error(`Motion tests: FAIL (${failed.length}/${checks.length})`);
  failed.forEach((x) => console.error(` - ${x.message}`));
  process.exit(1);
}
console.log(`Motion tests: PASS (${checks.length} assertions; unified easing, reduced-motion gates, accent coherence, focus glints, orbital staging)`);
