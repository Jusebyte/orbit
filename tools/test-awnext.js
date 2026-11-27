const fs = require('fs');
const vm = require('vm');
const source = fs.readFileSync(require('path').join(__dirname, '..', 'core', 'AWNext.js'), 'utf8').replace(/^\.pragma library\s*/, '');
const sandbox = {};
vm.createContext(sandbox);
vm.runInContext(source, sandbox);

const game = {
  title: 'Example RPG',
  files: { count: 2, get: (i) => [{ path: 'C:/Games/Example/game.exe' }, { path: 'C:/Games/Example/alt.exe' }][i] },
  extra: { 'steam-app-id': '12345', 'launch-options': '--fullscreen' },
};
const req = sandbox.buildRequest(game);
if (req.name !== 'Example RPG' || req.exe !== 'C:/Games/Example/game.exe' || req.steamAppId !== 12345 || req.launchOptions !== '--fullscreen')
  throw new Error('AW Next bridge request did not preserve Pegasus game identity data');
if (sandbox.buildRequest({ title: 'No files' }).name !== 'No files')
  throw new Error('title-only AW matching request failed');
if (sandbox.buildRequest(null) !== null)
  throw new Error('null game should not build a request');

const good = sandbox.parseReply({
  cmd: 'bridge-game', found: true,
  game: { id: 'steam-12345', name: 'Example RPG', total: 1, unlocked: 1, achievements: [{ name: 'First', unlocked: true }] },
});
if (!good.ok || good.game.unlocked !== 1 || good.game.achievements.length !== 1)
  throw new Error('valid bridge-game reply was not normalised');
if (sandbox.parseReply({ cmd: 'bridge-game', found: false }).ok)
  throw new Error('ambiguous/unmatched AW Next game must not be represented as a match');
if (sandbox.parseReply({ cmd: 'other', found: true, game: { achievements: [] } }).ok)
  throw new Error('unexpected command was accepted as bridge-game reply');
if (!sandbox.isUnlockForGame({ appID: 'steam-12345' }, 'steam-12345'))
  throw new Error('matching unlock event was not recognised');
if (sandbox.isUnlockForGame({ appID: 'steam-999' }, 'steam-12345'))
  throw new Error('unrelated unlock event was incorrectly matched');
const burst = {
  eventSeq: 2,
  events: [
    { seq: 1, event: { appID: 'steam-12345', name: 'Target unlock' } },
    { seq: 2, event: { appID: 'steam-other', name: 'Unrelated latest event' } },
  ],
};
if (!sandbox.hasNewUnlock(burst, 0, 'steam-12345'))
  throw new Error('unlock followed by unrelated event was lost from the event history');
if (sandbox.hasNewUnlock(burst, 1, 'steam-12345'))
  throw new Error('already handled event was processed twice');
if (sandbox.hasNewUnlock(burst, 0, 'steam-no-match'))
  throw new Error('unrelated game event should not trigger an achievement refresh');
if (!sandbox.hasNewUnlock({ eventSeq: 1, event: { appID: 'steam-12345' }, events: [] }, 0, 'steam-12345'))
  throw new Error('legacy latest-event status fallback failed');
if (sandbox.progressLabel({ progress: { current: 3, max: 10 } }) !== '3 / 10')
  throw new Error('achievement progress formatting failed');
if (sandbox.completionPercent(4, 3) !== 75 || sandbox.completionPercent(0, 3) !== 0 || sandbox.completionPercent(4, 9) !== 100)
  throw new Error('achievement completion percentage must be bounded and handle empty totals');
const filtered = sandbox.filterAchievements([{ unlocked: true }, { unlocked: false }, { unlocked: true }], 'locked');
if (filtered.length !== 1 || filtered[0].unlocked !== false)
  throw new Error('achievement state filter did not keep only locked items');
console.log('AW Next JS tests: PASS (Pegasus launch identity, title fallback, reply validation, burst event-history filtering, progress formatting, bounded completion, locked/unlocked filtering)');
