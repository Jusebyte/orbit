const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const detail = fs.readFileSync(path.join(root, 'pages', 'DetailPage.qml'), 'utf8');
const shell = fs.readFileSync(path.join(root, 'theme.qml'), 'utf8');
const client = fs.readFileSync(path.join(root, 'core', 'AWNextClient.qml'), 'utf8');
const cheevos = fs.readFileSync(path.join(root, 'RetroAchievements', 'CheevosData.qml'), 'utf8');
const helperInstaller = fs.readFileSync(path.join(root, 'tools', 'install-orbit-aw-bridge.sh'), 'utf8');

function requireText(condition, message) {
  if (!condition) throw new Error(message);
}

requireText(detail.includes('id: trophies') && detail.includes('text: "ACHIEVEMENTS"'), 'Game Details does not contain its embedded achievements summary');
requireText(detail.includes('achievementSummary') && detail.includes('page.featuredAchievements'), 'Details achievements summary is missing the clickable PS5-style featured block');
requireText(detail.includes('YOUR RAREST UNLOCKS') && detail.includes('A FEW TO CHASE NEXT'), 'Details does not distinguish rare unlocked achievements from locked fallback picks');
requireText(detail.includes('property bool achievementsOverlay') && detail.includes('function openAchievementsOverlay()'), 'Details does not expose the full-screen achievements overlay');
requireText(detail.includes('ListView {\n                id: achievementList') && detail.includes('page.visibleAchievements'), 'Full achievements overlay is not bound to the selected game achievement list');
requireText(detail.includes('api.keys.isFilters(event)') && detail.includes('page.cycleAchievementFilter(1)'), 'Achievement overlay filter controls are not controller-driven');
requireText(detail.includes('Key_PageDown') && detail.includes('ListView.Contain'), 'Achievement overlay does not support stable page movement / scroll positioning');
requireText(detail.includes('onGameChanged:') && detail.includes('page.requestAWNextForGame()') && detail.includes('page.requestRetroAchievementsForGame()'), 'Opening a game Details page does not automatically request both achievement providers');
requireText(shell.includes('item.awNextClient = Qt.binding') && shell.includes('item.cheevosData = Qt.binding') && !shell.includes('greenyClient'), 'The Details loader still exposes the removed Greeny provider');
requireText(!detail.includes('Greeny') && !detail.includes('greeny'), 'Greeny provider remnants remain in Details');
requireText(detail.includes('awNextClient.requestGame(game, refresh === true)'), 'Details does not automatically query AW Next for the current game');
requireText(detail.includes('function requestRetroAchievementsForGame()') && detail.includes('cheevosData.lookupGame(raLookupTitle, shortName)'), 'Details does not perform a RetroAchievements title lookup');
requireText(detail.includes('featuredAchievements') && detail.includes('rarity'), 'Featured achievement selection is not rarity-aware');
requireText(detail.includes('seed = (seed * 1664525 + 1013904223)'), 'Locked fallback achievements are not selected deterministically');
requireText(client.includes('property bool helperAvailable: false') && client.includes('client.helperAvailable = true'), 'AW Next client does not distinguish helper availability from AW Next connection state');
requireText(client.includes('if (client.connected && !wasConnected'), 'AW Next client does not retry the selected Details game after AW Next reconnects');
requireText(cheevos.includes('property int lookupRequestGeneration: 0') && cheevos.includes('lookupGeneration !== lookupRequestGeneration'), 'RetroAchievements stale game-lookup replies are not discarded');
requireText(cheevos.includes('property int achievementLoadGeneration: 0') && cheevos.includes('loadGeneration !== achievementLoadGeneration'), 'RetroAchievements stale achievement-list replies are not discarded');
requireText(helperInstaller.includes('systemctl --user enable orbit-aw-bridge.service') && helperInstaller.includes('Restart=always'), 'Linux bridge installer does not enable a persistent, restarting user service');
requireText(!helperInstaller.includes('greeny_dir') && !helperInstaller.includes('Greeny'), 'Bridge installer still exposes removed Greeny configuration');

console.log('Details achievements tests: PASS (automatic AW/RA fetch, PS5-style featured block, rare-unlock/locked fallback selection, full-screen scrollable overlay, controller filtering, stale-response guards, one-time service wiring, Greeny removed)');
