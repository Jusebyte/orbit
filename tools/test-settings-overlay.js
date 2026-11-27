const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const overlay = fs.readFileSync(path.join(root, 'ui', 'SettingsOverlay.qml'), 'utf8');
const shell = fs.readFileSync(path.join(root, 'theme.qml'), 'utf8');

function assert(ok, message) {
  if (!ok) throw new Error(message);
}

// The overlay's `open` property is parent-bound. A write inside the component
// would remove that binding and could leave an invisible modal state behind.
assert(/property bool open: false/.test(overlay), 'overlay open property is missing');
assert(/signal closeRequested\(\)/.test(overlay), 'overlay does not expose a close request');
assert(!/\broot\.open\s*=/.test(overlay), 'overlay writes to its parent-bound open property');
assert(/root\.closeRequested\(\)/.test(overlay), 'cancel/shortcut does not request shell closure');
assert(/visible:\s*open/.test(overlay), 'closed overlay is not removed from visibility/input tree');
assert(/focus:\s*open/.test(overlay), 'overlay focus is not tied to its open state');
assert(/onCloseRequested:\s*root\.closeSettings\(\)/.test(shell), 'shell does not own overlay closure');
assert(/function closeSettings\(\)[\s\S]*?settingsOpen\s*=\s*false/.test(shell), 'shell close handler does not update settingsOpen');
assert(/Qt\.callLater\(function\(\)/.test(shell), 'focus restoration is not deferred until after closing the overlay');
assert(/function openSettings\(\)[\s\S]*?root\.settingsOpen\)/.test(shell), 'opening is not guarded against duplicate open requests');

console.log('Customize overlay regression tests: PASS (single state owner, no binding overwrite, hidden-state visibility, close signal, deferred focus restoration)');
