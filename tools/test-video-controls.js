const assert = require('assert');
const fs = require('fs');
const vm = require('vm');
const source = fs.readFileSync(require('path').join(__dirname, '..', 'core', 'VideoControls.js'), 'utf8');
const VideoControls = {};
vm.runInNewContext(source + '\nthis.seekTarget = seekTarget; this.canSeek = canSeek;', VideoControls);

assert.strictEqual(VideoControls.seekTarget(12000, 90000, 5000), 17000, 'forward seek is five seconds');
assert.strictEqual(VideoControls.seekTarget(12000, 90000, -5000), 7000, 'backward seek is five seconds');
assert.strictEqual(VideoControls.seekTarget(2000, 90000, -5000), 0, 'backward seek clamps to zero');
assert.strictEqual(VideoControls.seekTarget(88000, 90000, 5000), 90000, 'forward seek clamps to duration');
assert.strictEqual(VideoControls.seekTarget(0, 0, 5000), 5000, 'unknown duration still allows forward seek');
assert.strictEqual(VideoControls.seekTarget('bad', 0, 'bad'), 0, 'invalid values are made safe');
assert.strictEqual(VideoControls.canSeek({ seekable: true }), true, 'seekable players are accepted');
assert.strictEqual(VideoControls.canSeek({ seekable: false }), false, 'non-seekable players are rejected');
assert.strictEqual(VideoControls.canSeek(null), false, 'missing players are rejected');
console.log('Video control tests: PASS (9 assertions)');
