const fs = require('fs');
const vm = require('vm');
const path = require('path');
const source = fs.readFileSync(path.join(__dirname, '..', 'core', 'IGDB.js'), 'utf8');
const sandbox = {};
vm.runInNewContext(source, sandbox, { filename: 'IGDB.js' });

let info = sandbox.ratingInfo({ extra: { 'igdb-aggregated-rating': ['87.6'], 'igdb-aggregated-rating-count': ['24'] } });
if (!info || info.rounded !== 88 || info.count !== 24 || info.kind !== 'CRITIC')
  throw new Error('IGDB critic metadata array parsing failed');

info = sandbox.ratingInfo({ extra: { igdb_rating: 91.2, igdb_rating_count: 100 } });
if (!info || info.rounded !== 91 || info.count !== 100 || info.kind !== 'COMMUNITY')
  throw new Error('IGDB community fallback failed');


info = sandbox.ratingInfo({ extra: { 'aggregated-rating': '88.4', 'aggregated-rating-count': '31' } });
if (!info || info.rounded !== 88 || info.count !== 31 || info.kind !== 'CRITIC')
  throw new Error('IGDB generic aggregate metadata parsing failed');


info = sandbox.ratingInfo({ rating: 0.84, extra: {} });
if (!info || info.rounded !== 84 || info.kind !== 'RATING')
  throw new Error('Pegasus built-in rating fallback failed');

if (sandbox.ratingInfo({ extra: { igdb_rating: 101 } }) !== null)
  throw new Error('out-of-range IGDB score should be ignored');
info = sandbox.ratingInfo({ rating: 0.73 });
if (!info || info.rounded !== 73 || info.kind !== 'RATING')
  throw new Error('Pegasus built-in rating without custom metadata failed');
if (sandbox.ratingInfo({ extra: {} }) !== null || sandbox.ratingInfo(null) !== null)
  throw new Error('missing rating metadata should be ignored');

console.log('IGDB metadata tests: PASS (critic priority, community fallback, arrays, counts, missing and invalid values)');
