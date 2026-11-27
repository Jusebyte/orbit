const fs = require('fs');
const vm = require('vm');
const source = fs.readFileSync('core/Shortcuts.js', 'utf8');
const sandbox = {};
vm.createContext(sandbox);
vm.runInContext(source, sandbox);
function assert(ok, message) { if (!ok) throw new Error(message); }
assert(sandbox.isCustomizeShortcut({ key: 1048587 }), 'Start key was not recognized');
assert(sandbox.isCustomizeShortcut({ key: 16842752 }), 'Select/Share key was not recognized');
assert(!sandbox.isCustomizeShortcut({ key: 16777301 }), 'Guide/Menu key must not open Customize');
assert(!sandbox.isCustomizeShortcut({ key: 27 }), 'Escape/Cancel must not open Customize');
assert(!sandbox.isCustomizeShortcut(null), 'null event must be rejected safely');
console.log('Customize shortcut tests: PASS');
