const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const page = fs.readFileSync(path.join(root, 'pages', 'AchievementsPage.qml'), 'utf8');
const shell = fs.readFileSync(path.join(root, 'theme.qml'), 'utf8');

function requireText(condition, message) {
  if (!condition) throw new Error(message);
}

requireText(page.includes('property string providerMode: "awnext"'), 'AW Next must remain the default achievements provider');
requireText(page.includes('visible: page.providerMode === "awnext"'), 'AW Next provider view is not visible for the default provider');
requireText(page.includes('model: awSortedGames'), 'AW Next game picker is not bound to the game proxy model');
requireText(page.includes('sorters: [ StringSorter { roleName: "title" } ]'), 'AW Next game proxy sorter must use the explicit list syntax used elsewhere in Orbit');
requireText(!page.includes('sorters: StringSorter {'), 'Legacy single-object QQmlListProperty sorter assignment remains');
requireText(page.includes('font.letterSpacing: Theme.dp(0.6)'), 'Provider tab text tracking must be assigned through the Qt 5.15 font group');
requireText(!/^\s*letterSpacing\s*:/m.test(page), 'Achievements page contains an invalid unqualified Text.letterSpacing assignment');
requireText(page.includes('awNextClient.requestGame(game, false)'), 'AW Next game action is not routed through the bridge client');
requireText(page.includes('page.awNextClient.gameData.achievements'), 'AW Next achievement model is not connected to the loaded game');
requireText(shell.includes('onStatusChanged: {\n                        if (!isActive)'), 'Active page loader does not monitor component load failures');
requireText(shell.includes('visible: root.activePageLoadError !== ""'), 'The shell has no visible fallback for a failed page component');
requireText(shell.includes('THIS ORBIT PAGE COULDN’T LOAD'), 'Loader failure fallback does not clearly identify the problem');
requireText(shell.includes('root.activePageLoadError = modelData'), 'Loader failure fallback does not identify the failing page path');

console.log('Achievements page tests: PASS (provider default, explicit sorter list, AW game/achievement models, visible Loader error fallback)');
