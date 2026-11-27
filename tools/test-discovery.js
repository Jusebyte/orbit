const fs = require('fs');
const vm = require('vm');
const path = require('path');
const source = fs.readFileSync(path.join(__dirname, '..', 'core', 'Discovery.js'), 'utf8');
const sandbox = {};
vm.runInNewContext(source, sandbox, { filename: 'Discovery.js' });

const games = [
  { title: 'Played trailer', playCount: 3, assets: { video: 'played.mp4' } },
  { title: 'Unplayed trailer A', playCount: 0, assets: { video: 'a.mp4' } },
  { title: 'Unplayed no trailer', playCount: 0, assets: {} },
  { title: 'Played no trailer', playCount: 2, assets: {} },
  { title: 'Unplayed trailer B', playCount: 0, assets: { video: 'b.mp4' } },
  { title: 'Played trailer 2', playCount: 1, assets: { video: 'played2.mp4' } }
];

// Constant RNG keeps the shuffle deterministic for reproducible assertions.
const fixedRandom = () => 0.25;
let result = sandbox.buildGameList(games, fixedRandom);
if (!result.hasVideo || result.games.length !== games.length)
  throw new Error('full-library inclusion failed');
if (new Set(result.games).size !== games.length)
  throw new Error('game duplicated during deck construction');
if (result.games[0].assets.video === undefined && result.games[0].playCount !== undefined)
  throw new Error('weighted Surprise Me ordering returned an invalid game');

const orderedTitles = result.games.map(g => g.title);
for (const game of games) {
  if (!orderedTitles.includes(game.title))
    throw new Error(`game excluded from discovery deck: ${game.title}`);
}

const noVideo = [
  { title: 'Unplayed', playCount: 0, assets: {} },
  { title: 'Played', playCount: 1, assets: {} }
];
result = sandbox.buildGameList(noVideo, fixedRandom);
if (result.hasVideo || result.games.length !== 2 || result.games[0].title !== 'Unplayed')
  throw new Error('artwork-only full-library ordering failed');

result = sandbox.buildGameList([], fixedRandom);
if (result.games.length !== 0 || result.total !== 0)
  throw new Error('empty-library handling failed');

for (let count = 1; count < 100; count++) {
  let index = 0;
  const visited = new Set();
  for (let step = 0; step < count; step++) {
    if (visited.has(index))
      throw new Error(`repeat before deck completion: count=${count}, index=${index}`);
    visited.add(index);
    index = sandbox.nextIndex(count, index);
  }
  if (visited.size !== count || index !== 0)
    throw new Error(`deck traversal failed: count=${count}`);
}

const reShuffled = sandbox.reshuffleGameList(games, games[0], fixedRandom);
if (reShuffled.games.length !== games.length || reShuffled.games[0] === games[0])
  throw new Error('deck reshuffle immediate-repeat protection failed');

if (sandbox.nextIndex(0, 0) !== -1 || sandbox.nextIndex(1, 0) !== 0)
  throw new Error('empty/single-item next-index handling failed');

function seededRandom(seed) {
  let state = seed >>> 0;
  return () => { state = (Math.imul(state, 1664525) + 1013904223) >>> 0; return state / 4294967296; };
}
const visitOne = sandbox.reshuffleGameList(games, null, seededRandom(12)).games[0].title;
const visitTwo = sandbox.reshuffleGameList(games, null, seededRandom(9876)).games[0].title;
if (visitOne === visitTwo)
  throw new Error('Surprise Me page-entry randomization did not vary across visits');
const previousPick = games[0];
for (let seed = 0; seed < 100; seed++) {
  const nextVisit = sandbox.reshuffleGameList(games, previousPick, seededRandom(seed));
  if (nextVisit.games[0] === previousPick) throw new Error('Surprise Me repeated the last visit pick immediately');
}

console.log('Discover deck tests: PASS (all games retained, weighted full-library randomness, no repeats within a deck, reshuffle guard, empty/single libraries)');
