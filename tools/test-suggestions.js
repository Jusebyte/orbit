const fs = require('fs');
const vm = require('vm');
const path = require('path');
const source = fs.readFileSync(path.join(__dirname, '..', 'core', 'Suggestions.js'), 'utf8');
const sandbox = {};
vm.runInNewContext(source, sandbox, { filename: 'Suggestions.js' });

const unplayed = { title: 'Not launched', playCount: 0, missing: false, rating: 0.86 };
const played = { title: 'Already played', playCount: 2, missing: false, rating: 0.91 };
const missingUnplayed = { title: 'Missing install', playCount: 0, missing: true, rating: 0.72 };
const unknownMissing = { title: 'No missing marker', playCount: 0, rating: 0.5 };

if (!sandbox.isUnplayed(unplayed))
  throw new Error('unplayed game should be included');
if (sandbox.isUnplayed(played))
  throw new Error('played game must not be included in Unplayed');
if (sandbox.isUnplayed(missingUnplayed))
  throw new Error('missing-file game must be shown in its separate mode');
if (!sandbox.isUnplayed(unknownMissing))
  throw new Error('absence of missing marker should not hide an unplayed title');
if (!sandbox.isMissing(missingUnplayed) || sandbox.isMissing(unplayed))
  throw new Error('missing-file flag classification failed');
if (sandbox.isMissing(null) || sandbox.isUnplayed(null))
  throw new Error('null game should never be classified');

if (sandbox.ratingScore(unplayed) !== 86 || sandbox.ratingLabel(unplayed) !== '8.6/10')
  throw new Error('Pegasus normalized rating conversion failed');
if (sandbox.ratingScore({ rating: 0.995 }) !== 100)
  throw new Error('rating upper-bound rounding failed');
if (sandbox.ratingScore({ rating: 87.6 }) !== 88 || sandbox.ratingLabel({ rating: 87.6 }) !== '8.8/10')
  throw new Error('percentage-style rating conversion failed');
if (sandbox.ratingScore({ rating: 0 }) !== 0 || sandbox.ratingLabel({ rating: 0 }) !== 'Unrated')
  throw new Error('unrated title handling failed');
if (sandbox.ratingScore({ rating: 'not-a-number' }) !== 0)
  throw new Error('invalid rating handling failed');

console.log('Suggestions tests: PASS (unplayed/missing separation, null/unknown markers, normalized ratings, rounding, unrated values)');
