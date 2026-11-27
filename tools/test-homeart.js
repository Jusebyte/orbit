const fs = require('fs');
const vm = require('vm');
const source = fs.readFileSync('core/HomeArtwork.js', 'utf8');
const sandbox = { Math: Math, isFinite: isFinite };
vm.createContext(sandbox);
vm.runInContext(source, sandbox);

function game(extra) {
  return { assets: Object.assign({
    screenshotList: [], bannerList: [], screenshot: '', banner: '', tile: '', boxFront: ''
  }, extra || {}) };
}
function assert(ok, msg) { if (!ok) throw new Error(msg); }

const both = game({ screenshotList: ['shot-a'], bannerList: ['banner-a'] });
assert(sandbox.tileArtwork(both, () => 0.1, 1) === 'shot-a', 'screenshot mode failed');
assert(sandbox.tileArtwork(both, () => 0.1, 2) === 'banner-a', 'banner mode failed');
assert(['shot-a', 'banner-a'].includes(sandbox.tileArtwork(both, () => 0.1, 0)), 'mixed mode failed');
assert(sandbox.tileArtwork(game({ screenshot: 'shot-b' }), () => 0.2, 0) === 'shot-b', 'single screenshot fallback failed');
assert(sandbox.tileArtwork(game({ banner: 'banner-b' }), () => 0.2, 0) === 'banner-b', 'single banner fallback failed');
assert(sandbox.tileArtwork(game({ tile: 'tile', boxFront: 'box' }), () => 0.2, 0) === 'tile', 'tile fallback failed');
console.log('Home artwork tests: PASS');
