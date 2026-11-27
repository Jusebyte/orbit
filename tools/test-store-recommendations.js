const fs = require('fs');
const path = require('path');
const vm = require('vm');

const root = path.join(__dirname, '..');
const source = fs.readFileSync(path.join(root, 'core', 'StoreRecommendations.js'), 'utf8').replace(/^\.pragma library\s*/m, '');
const sandbox = {};
vm.runInNewContext(source, sandbox, { filename: 'StoreRecommendations.js' });

const library = [
  { title: 'Elden Ring', genreList: ['Role-playing', 'Action'], developerList: ['FromSoftware'], publisherList: ['Bandai Namco'], tagList: ['Souls-like'], collections: [] },
  { title: 'Dark Souls III', genreList: ['Role-playing', 'Action'], developerList: ['FromSoftware'], publisherList: ['Bandai Namco'], collections: [] },
  { title: 'Hades', genreList: ['Role-playing', 'Action'], developerList: ['Supergiant Games'], publisherList: ['Supergiant Games'], collections: [] }
];
const profile = sandbox.profile(library);
const recentMerged = sandbox.mergeRecentHistory([10, 20, 30, 40], [30, 40, 50], 5);
if (recentMerged.join(',') !== '10,20,30,40,50')
  throw new Error('local IDs were not moved to the chronological tail of persistent recommendation history');
const playTimeProfile = sandbox.profile([{ title: 'Mortal Kombat XL', playCount: 0, playTime: 36000 }]);
if (!(playTimeProfile.titleSeeds['mortal kombat'] > 1))
  throw new Error('play time was not used to weight franchise affinity');
if (profile.genres['role playing'] !== 3 || profile.developers['fromsoftware'] !== 2 || profile.tags['souls like'] !== 1)
  throw new Error('library profile did not count genres/developers/tags');
const scalarProfile = sandbox.profile([{
  title: 'Mortal Kombat XL', genre: 'Fighting, Action', developer: 'NetherRealm Studios',
  publisher: 'Warner Bros. Interactive Entertainment', tags: 'Fighting, Competitive'
}]);
if (scalarProfile.genres.fighting !== 1 || scalarProfile.developers['netherrealm studios'] !== 1
    || scalarProfile.publishers['warner bros interactive entertainment'] !== 1 || scalarProfile.tags.competitive !== 1)
  throw new Error('Pegasus scalar metadata fallback did not populate the taste profile');
const wrappedDetails = { data: { '620': { success: true, data: { steam_appid: 620, name: 'Portal 2' } } } };
if (sandbox.appDetailsEntry(wrappedDetails, 620).data.name !== 'Portal 2')
  throw new Error('wrapped Steam appdetails payload was not normalized');
if (sandbox.appDetailsEntry({ '440': { success: true, data: { steam_appid: 440 } } }, 440).data.steam_appid !== 440)
  throw new Error('direct ID-keyed Steam appdetails payload was not normalized');
const fixedRandom = () => 0.25;
const seeds = sandbox.topSeedQueries(profile, 0, fixedRandom);
if (!seeds.includes('fromsoftware') || !seeds.includes('bandai namco')
    || !seeds.includes('elden ring') || !seeds.includes('dark souls'))
  throw new Error('recommendation search seeds did not prioritize franchise and studio queries');
if (seeds.some(term => ['indie', 'adventure', 'arcade', 'fighting', 'action'].includes(term)))
  throw new Error('generic one-word genres/tags are still being used as primary Steam search seeds');
const rotatedSeeds = sandbox.topSeedQueries(profile, 1, fixedRandom);
if (rotatedSeeds.length !== seeds.length || rotatedSeeds[0] === seeds[0])
  throw new Error('recommendation seed rotation did not produce a different page');
const fightingLibrary = sandbox.profile([
  { title: 'Mortal Kombat XL', genreList: ['Fighting'], developerList: ['NetherRealm Studios'], publisherList: ['Warner Bros. Interactive Entertainment'], tagList: ['Fighting'] }
]);
const variedLibrary = [
  { title: 'Mortal Kombat XL', playCount: 250, playTime: 180000, developer: 'NetherRealm Studios', publisher: 'Warner Bros. Games' },
  { title: 'The Witcher 3: Wild Hunt', playCount: 100, playTime: 90000 },
  { title: 'Kingdom Come: Deliverance', playCount: 80, playTime: 70000 },
  { title: 'Naruto Shippuden: Ultimate Ninja Storm 4', playCount: 65, playTime: 60000 },
  { title: 'Final Fantasy VII Remake', playCount: 55, playTime: 50000 },
  { title: 'Hades', playCount: 40, playTime: 40000 },
  { title: 'Gang Beasts', playCount: 35, playTime: 30000 },
  { title: "JoJo's Bizarre Adventure: All-Star Battle R", playCount: 30, playTime: 20000 },
  { title: 'Cassette Beasts', playCount: 25, playTime: 10000 },
  { title: 'Elden Ring', playCount: 20, playTime: 9000 },
  { title: 'Dark Souls III', playCount: 15, playTime: 8000 },
  { title: 'Hogwarts Legacy', playCount: 12, playTime: 7000 }
];
const variedProfile = sandbox.profile(variedLibrary);
const variedSeeds = sandbox.topSeedQueries(variedProfile, 0, seededRandom(15));
if (!variedSeeds.includes('mortal kombat') || !variedSeeds.includes('final fantasy')
    || variedSeeds.some(term => ['indie', 'adventure', 'arcade', 'fighting'].includes(term)))
  throw new Error('top franchise seeds are not reliably searched or generic tags are polluting the query set');
for (const franchise of Object.keys(variedProfile.titleSeeds))
  if (!variedSeeds.includes(franchise)) throw new Error('a library franchise seed was omitted even though the library fit inside the 14-query budget: ' + franchise);
if (!sandbox.topSeedQueries(fightingLibrary, 0, fixedRandom).includes('mortal kombat'))
  throw new Error('franchise search seed was not generated from Mortal Kombat XL');
if (sandbox.franchiseSearchSeed('Mortal Kombat 11') !== 'mortal kombat')
  throw new Error('numeric sequel suffix did not normalize to its franchise search seed');
if (sandbox.franchiseSearchSeed('The Witcher 3: Wild Hunt') !== 'witcher'
    || sandbox.franchiseSearchSeed('Kingdom Come: Deliverance II') !== 'kingdom come'
    || sandbox.franchiseSearchSeed('Final Fantasy VII Remake') !== 'final fantasy')
  throw new Error('subtitle/edition/sequel cleanup produced weak franchise seeds');
if (!sandbox.isLikelyNonGameSearchItem({ type: 'app', name: 'Naruto STORM 4 DLC7 Variety Pack 1' })
    || !sandbox.isLikelyNonGameSearchItem({ type: 'app', name: 'Cassette Beasts Original Soundtrack' })
    || !sandbox.isLikelyNonGameSearchItem({ type: 'dlc', name: 'Kingdom Come Add-on' }))
  throw new Error('obvious DLC/soundtrack/other non-game search products were not filtered');
if (sandbox.isLikelyNonGameSearchItem({ type: 'game', name: 'Capcom Fighting Collection' })
    || sandbox.isLikelyNonGameSearchItem({ type: 'game', name: 'Final Fantasy XVI' }))
  throw new Error('standalone game collections or ordinary franchise games were incorrectly filtered');
if (sandbox.toRecommendation({ steam_appid: 9991, type: 'game', name: 'Cassette Beasts Original Soundtrack' }, 'Steam') !== null)
  throw new Error('an obvious soundtrack passed AppDetails normalization as a recommendation');
const mortalKombat11 = { name: 'Mortal Kombat 11', genres: [{ description: 'Action' }, { description: 'Fighting' }], developers: ['NetherRealm Studios'], publishers: ['Warner Bros. Interactive Entertainment'] };
const capcomCollection = { name: 'Capcom Fighting Collection', genres: [{ description: 'Action' }, { description: 'Fighting' }], developers: ['Capcom'], publishers: ['Capcom'] };
if (!(sandbox.scoreCandidate(mortalKombat11, fightingLibrary) > sandbox.scoreCandidate(capcomCollection, fightingLibrary) + 25))
  throw new Error('franchise/developer match did not clearly prioritize Mortal Kombat 11 over a generic fighting collection');
const mkQueryScore = sandbox.scoreSearchOrigin(mortalKombat11, 'mortal kombat', fightingLibrary);
mortalKombat11._orbitSearchMatch = mkQueryScore;
mortalKombat11._orbitScore = sandbox.scoreCandidate(mortalKombat11, fightingLibrary) + mkQueryScore;
mortalKombat11._orbitDirectMatch = mkQueryScore >= 55;
if (mkQueryScore < 55 || !sandbox.isRecognizableCandidate(mortalKombat11, mortalKombat11._orbitScore))
  throw new Error('Steam search-origin relevance was not carried through to the candidate gate');
const popularSingleGenre = { name: 'Established Fighting Game', genres: [{ description: 'Fighting' }], recommendations: { total: 2500 } };
popularSingleGenre._orbitScore = sandbox.scoreCandidate(popularSingleGenre, fightingLibrary);
if (!sandbox.isReasonableFallback(popularSingleGenre, popularSingleGenre._orbitScore))
  throw new Error('popular single-genre candidate was rejected despite a relevant query pool');
const selectedIds = sandbox.selectCandidateIds([[101, 102], [201, 202]], [[901, 902, 903], [801, 802]], 5, [], fixedRandom);
const excludedIds = sandbox.selectCandidateIds([[101, 102], [201, 202]], [[901, 902, 903]], 5, [101, 201, 901], fixedRandom);
if (selectedIds.length !== 5 || new Set(selectedIds).size !== 5
    || ![101, 102, 201, 202].every(id => selectedIds.includes(id)) || ![901, 902, 903, 801, 802].some(id => selectedIds.includes(id)))
  throw new Error('personalized candidates were not prioritized before featured catalog items');


function seededRandom(seed) {
  let state = seed >>> 0;
  return () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 4294967296;
  };
}
const variedGroups = [
  Array.from({ length: 10 }, (_, i) => 1000 + i),
  Array.from({ length: 10 }, (_, i) => 2000 + i),
  Array.from({ length: 10 }, (_, i) => 3000 + i)
];
const drawOne = sandbox.selectCandidateIds(variedGroups, [], 18, [], seededRandom(1));
const drawTwo = sandbox.selectCandidateIds(variedGroups, [], 18, [], seededRandom(987654));
if (drawOne.join(',') === drawTwo.join(','))
  throw new Error('personalized Steam candidate sampling is still deterministic across sessions');
for (const anchor of [1000, 1001, 2000, 2001, 3000, 3001]) {
  if (!drawOne.includes(anchor) || !drawTwo.includes(anchor))
    throw new Error('random sampling removed the strongest result anchors from a taste query');
}
const rankedPool = Array.from({ length: 24 }, (_, i) => ({
  id: 4000 + i,
  name: 'Relevant game ' + i,
  _orbitScore: 100 - i * 0.75,
  metacritic: { score: 90 - i }
}));
const rankOne = sandbox.sortCandidates(rankedPool, seededRandom(7)).map(x => x.id);
const rankTwo = sandbox.sortCandidates(rankedPool, seededRandom(19)).map(x => x.id);
if (rankOne.slice(0, 12).join(',') === rankTwo.slice(0, 12).join(','))
  throw new Error('weighted relevance ranking did not vary the visible recommendation deck');
if (rankOne.length !== rankedPool.length || rankTwo.length !== rankedPool.length
    || new Set(rankOne).size !== rankedPool.length || new Set(rankTwo).size !== rankedPool.length)
  throw new Error('weighted ranking discarded or duplicated eligible recommendation candidates');

const strong = {
  steam_appid: 111,
  type: 'game',
  name: 'Popular Soulslike',
  short_description: 'A game',
  developers: ['FromSoftware'],
  publishers: ['Bandai Namco'],
  genres: [{ description: 'Role-playing' }, { description: 'Action' }],
  recommendations: { total: 50000 },
  metacritic: { score: 90 },
  screenshots: [{ path_full: 'https://cdn.example/screenshot.jpg' }],
  movies: [{
    name: 'Gameplay trailer',
    thumbnail: 'https://cdn.example/trailer.jpg',
    mp4: { '480': 'https://cdn.example/trailer-480.mp4', max: 'https://cdn.example/trailer-max.mp4' },
    webm: { '480': 'https://cdn.example/trailer-480.webm' },
    highlight: true
  }]
};
const weak = {
  steam_appid: 222,
  type: 'game',
  name: 'Tiny Match',
  developers: ['Unknown'],
  publishers: ['Unknown'],
  genres: [{ description: 'Simulation' }],
  recommendations: { total: 3 },
  metacritic: { score: 52 }
};
const a = sandbox.toRecommendation(strong, 'Steam');
const b = sandbox.toRecommendation(weak, 'Steam');
a._orbitScore = sandbox.scoreCandidate(a, profile);
b._orbitScore = sandbox.scoreCandidate(b, profile);
if (!(a._orbitScore > b._orbitScore)) throw new Error('library similarity score did not prioritize a matching game');
const sparseButRelevant = { name: 'Popular Roleplaying Match', developers: [], publishers: [], genres: [{ description: 'Role-playing' }], recommendations: { total: 700 }, metacritic: {} };
sparseButRelevant._orbitScore = sandbox.scoreCandidate(sparseButRelevant, profile);
if (!sandbox.isRecognizableCandidate(sparseButRelevant, sparseButRelevant._orbitScore))
  throw new Error('valid popular genre match was rejected when Metacritic data was absent');
const fallbackCandidate = { name: 'Fallback RPG', developers: [], publishers: [], genres: [{ description: 'Role-playing' }], recommendations: { total: 1200 } };
fallbackCandidate._orbitScore = sandbox.scoreCandidate(fallbackCandidate, profile);
if (!sandbox.isReasonableFallback(fallbackCandidate, fallbackCandidate._orbitScore))
  throw new Error('reasonable popular fallback candidate was not admitted');
const modestPopularFallback = { name: 'Recognized genre match', genres: [{ description: 'Role-playing' }], recommendations: { total: 500 } };
modestPopularFallback._orbitScore = sandbox.scoreCandidate(modestPopularFallback, profile);
if (!sandbox.isReasonableFallback(modestPopularFallback, modestPopularFallback._orbitScore))
  throw new Error('moderately popular but relevant genre fallback was rejected');
if (a.storeUrl !== 'https://store.steampowered.com/app/111/') throw new Error('Steam store URL generation failed');
const storeApp = sandbox.toRecommendation({ steam_appid: 333, type: 'app', name: 'Store App Game' }, 'Steam');
if (!storeApp || storeApp.name !== 'Store App Game') throw new Error('Steam type=app game record was incorrectly discarded');
if (!Array.isArray(a.screenshots) || !Array.isArray(a.movies) || !Array.isArray(a.portraitCandidates)) throw new Error('media/art fallback fields are not normalized');
if (a.movies.length !== 1 || a.movies[0].mp4 !== 'https://cdn.example/trailer-max.mp4' || a.movies[0].webm !== 'https://cdn.example/trailer-480.webm')
  throw new Error('Steam movie quality objects were not normalized to Video.source URL strings');

const adaptiveMovies = sandbox.normalizeMovies([
  { name: 'Modern HLS trailer', hls_h264: 'https://video.example/trailer/hls.m3u8', dash_h264: 'https://video.example/trailer/dash.mpd', highlight: true },
  { name: 'DASH-only trailer', dash_av1: 'https://video.example/av1/dash.mpd' }
]);
if (adaptiveMovies.length !== 2 || adaptiveMovies[0].hls !== 'https://video.example/trailer/hls.m3u8'
    || adaptiveMovies[0].dash !== 'https://video.example/trailer/dash.mpd'
    || adaptiveMovies[0].url !== 'https://video.example/trailer/hls.m3u8'
    || adaptiveMovies[1].url !== 'https://video.example/av1/dash.mpd')
  throw new Error('Modern Steam HLS/DASH-only trailer records were discarded or normalized incorrectly');


const importedWithoutSteamId = [{ title: 'Popular Soulslike', extra: {} }];
const importedByAppId = [{ title: 'Different label', extra: { 'steam-app-id': '111' } }];
const notImported = [{ title: 'Another title', extra: {} }];
if (!sandbox.isInLibrary(a, importedWithoutSteamId))
  throw new Error('normalized title matching failed for manual/Lutris entries');
if (!sandbox.isInLibrary(a, importedByAppId))
  throw new Error('Steam AppID matching failed');
if (sandbox.isInLibrary(a, notImported))
  throw new Error('unrelated title should not be treated as installed');
if (!sandbox.isInLibrary({ id: 700, name: 'Cassette Beasts' }, [{ title: 'Cassette Beasts (Windows)' }]))
  throw new Error('canonical title matching failed for platform-suffixed library entries');
if (sandbox.isInLibrary({ id: 1321440, name: 'Cassette Beasts 2002' }, [{ title: 'Cassette Beasts (Windows)' }]))
  throw new Error('a distinct game with a shared base title was incorrectly treated as owned');
if (sandbox.isInLibrary({ id: 1321440, name: 'Cassette Beasts 2002' }, []))
  throw new Error('a distinct sequel/spinoff should remain recommendable when not in the library');
if (!sandbox.isInLibrary({ id: 1321440, name: 'Cassette Beasts' }, [{ title: 'Cassette Beasts' }]))
  throw new Error('owned original Cassette Beasts was not excluded by title matching');

const deduped = sandbox.dedupeById([a, a, b]);
if (deduped.length !== 2) throw new Error('candidate de-duplication failed');

// Match reasons: every scored candidate carries displayable library evidence,
// ordered strongest first, and the deck is capped at two per franchise.
const reasonLibrary = [
  { title: 'Mortal Kombat XL', playCount: 250, playTime: 180000, developerList: ['NetherRealm Studios'], genreList: ['Fighting'] },
  { title: 'Hades', playCount: 80, playTime: 90000, developerList: ['Supergiant Games'], genreList: ['Action', 'Role-playing'] }
];
const reasonProfile = sandbox.profile(reasonLibrary);
const reasonGame = { name: 'Mortal Kombat 11', developers: ['NetherRealm Studios'], publishers: ['Warner Bros. Interactive Entertainment'], genres: [{ description: 'Fighting' }, { description: 'Action' }], recommendations: { total: 25000 } };
const reasonScore = sandbox.scoreCandidate(reasonGame, reasonProfile);
if (!Array.isArray(reasonGame._orbitReasons) || reasonGame._orbitReasons.length === 0)
  throw new Error('a scored candidate did not produce any match reason');
if (reasonGame._orbitReasons[0] !== 'Because you play Mortal Kombat XL')
  throw new Error('franchise evidence did not lead the match reasons: ' + JSON.stringify(reasonGame._orbitReasons));
if (!reasonGame._orbitReasons.some(r => r.indexOf('makers of') >= 0))
  throw new Error('studio evidence was missing from the match reasons');
const sequelDeckProfile = sandbox.profile([
  { title: 'Mortal Kombat XL', playCount: 90, playTime: 120000 },
  { title: 'Hades', playCount: 80, playTime: 90000 }
]);
const sequelDeck = ['Mortal Kombat 11', 'Mortal Kombat 1', 'Mortal Kombat II', 'Mortal Kombat III', 'Hades II']
  .map(name => {
    const game = { name, genres: [{ description: 'Fighting' }], recommendations: { total: 20000 } };
    sandbox.scoreCandidate(game, sequelDeckProfile);
    return game;
  });
const arranged = sandbox.arrangeDeck(sequelDeck, () => 0.31);
const mortalCount = arranged.filter(g => g.name.indexOf('Mortal Kombat') === 0).length;
if (mortalCount > 2)
  throw new Error('franchise spread cap did not limit a single series to two deck slots');
// The cap must hold even when it shrinks the deck: every admitted game keeps
// its slot and the un-capped Hades II still gets through.
if (arranged.length < 3 || !arranged.some(g => g.name === 'Hades II'))
  throw new Error('franchise cap starved the deck or dropped the unrelated game');
if (new Set(arranged.map(g => g.name)).size !== arranged.length)
  throw new Error('arrangeDeck admitted duplicate titles');
const arrangedAgain = sandbox.arrangeDeck(sequelDeck.slice(), () => 0.31);
if (arrangedAgain.length !== arranged.length)
  throw new Error('arrangeDeck is not stable across the same inputs');

// End-to-end recommendation eligibility simulation: Steam search hits are
// mapped to appdetails records, matched against Pegasus games, scored with the
// query that found each AppID, then passed through the same strong/fallback gates.
const flowLibrary = [
  { title: 'Mortal Kombat XL', genre: 'Fighting, Action', developer: 'NetherRealm Studios', publisher: 'Warner Bros. Interactive Entertainment' },
  { title: 'Elden Ring', genre: 'Action, Role-playing', developer: 'FromSoftware', publisher: 'Bandai Namco' }
];
const flowProfile = sandbox.profile(flowLibrary);
const flowGroups = [
  [9101, 9102, 9103],
  [9201, 9202],
  [9301, 9302]
];
const flowQueries = ['mortal kombat', 'fromsoftware', 'role playing'];
const flowIds = sandbox.selectCandidateIds(flowGroups, [], 7, [], seededRandom(42));
const flowFixtures = {
  9101: { steam_appid: 9101, type: 'game', name: 'Mortal Kombat 11', developers: ['NetherRealm Studios'], publishers: ['Warner Bros. Interactive Entertainment'], genres: [{ description: 'Action' }, { description: 'Fighting' }], recommendations: { total: 25000 } },
  9102: { steam_appid: 9102, type: 'game', name: 'Mortal Kombat 1', developers: ['NetherRealm Studios'], publishers: ['Warner Bros. Interactive Entertainment'], genres: [{ description: 'Action' }, { description: 'Fighting' }], recommendations: { total: 10000 } },
  9103: { steam_appid: 9103, type: 'game', name: 'Adult-only combat game', developers: ['Unknown'], genres: [{ description: 'Fighting' }], content_descriptors: { ids: [4] }, recommendations: { total: 100000 } },
  9201: { steam_appid: 9201, type: 'game', name: 'Elden Ring Nightreign', developers: ['FromSoftware'], publishers: ['Bandai Namco'], genres: [{ description: 'Action' }, { description: 'Role-playing' }], recommendations: { total: 9000 } },
  9202: { steam_appid: 9202, type: 'game', name: 'Unknown obscure game', developers: ['Unknown'], genres: [{ description: 'Simulation' }], recommendations: { total: 2 } },
  9301: { steam_appid: 9301, type: 'game', name: 'Popular Roleplaying Match', developers: ['Unknown'], genres: [{ description: 'Role-playing' }], recommendations: { total: 2400 } },
  9302: { steam_appid: 9302, type: 'game', name: 'Mortal Kombat XL', developers: ['NetherRealm Studios'], genres: [{ description: 'Fighting' }], recommendations: { total: 50000 } }
};
const flowPayload = {};
for (const id of flowIds) {
  if (flowFixtures[id]) flowPayload[String(id)] = { success: true, data: flowFixtures[id] };
}
const flowEligible = [];
for (const rawId of flowIds) {
  const id = String(rawId);
  const entry = sandbox.appDetailsEntry(flowPayload, id);
  if (!entry || entry.success !== true || !entry.data) continue;
  const candidate = sandbox.toRecommendation(entry.data, 'Steam');
  if (!candidate || sandbox.isInLibrary(candidate, flowLibrary) || sandbox.isAdultOrExplicit(candidate)) continue;
  let score = sandbox.scoreCandidate(candidate, flowProfile);
  let searchMatch = 0;
  for (let i = 0; i < flowGroups.length; i++) {
    if (flowGroups[i].includes(Number(id)))
      searchMatch = Math.max(searchMatch, sandbox.scoreSearchOrigin(candidate, flowQueries[i], flowProfile));
  }
  candidate._orbitSearchMatch = searchMatch;
  score += searchMatch;
  candidate._orbitScore = score;
  if (searchMatch >= 55) candidate._orbitDirectMatch = true;
  if (sandbox.isRecognizableCandidate(candidate, score) || sandbox.isReasonableFallback(candidate, score))
    flowEligible.push(candidate.id);
}
if (!flowEligible.includes(9101) || !flowEligible.includes(9201) || !flowEligible.includes(9301))
  throw new Error('search-to-appdetails integration dropped valid franchise/developer/genre recommendations');
if (flowEligible.includes(9103) || flowEligible.includes(9302) || flowEligible.includes(9202))
  throw new Error('search-to-appdetails integration admitted adult, owned or irrelevant candidates');

console.log('Store recommendations tests: PASS (Pegasus metadata profile, appdetails normalization, search-origin relevance, end-to-end search→details→eligibility, calibrated fallbacks, personalization, media, ownership and de-duplication)');
