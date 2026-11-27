const fs = require('fs');
const vm = require('vm');
const source = fs.readFileSync(require('path').join(__dirname, '..', 'core', 'Clipboard.js'), 'utf8').replace(/^\.pragma library\s*/, '');
const sandbox = {};
vm.createContext(sandbox);
vm.runInContext(source, sandbox);
if (sandbox.singleLine('ABCD\r\n1234') !== 'ABCD1234')
  throw new Error('single-line paste cleanup failed');
if (sandbox.singleLine('ab cd-12_34\txyz') !== 'ab cd-12_34xyz')
  throw new Error('credential paste did not strip embedded control whitespace');
if (sandbox.singleLine('ab cd-12_34') !== 'ab cd-12_34')
  throw new Error('single-line paste changed credential characters');
if (sandbox.searchLine('first\nsecond\tthird') !== 'first second third')
  throw new Error('search paste whitespace handling failed');
if (sandbox.singleLine(null) !== '')
  throw new Error('empty clipboard input handling failed');
const keyboard = fs.readFileSync(require('path').join(__dirname, '..', 'ui', 'VirtualKeyboard.qml'), 'utf8');
if (!keyboard.includes('clipboardBuffer.canPaste') || !keyboard.includes('clipboardBuffer.paste()') || !keyboard.includes('action: "paste"') || !keyboard.includes('signal pasted(string value)'))
  throw new Error('VirtualKeyboard does not route the paste action through Qt TextInput');
console.log('Paste tests: PASS (credential-preserving cleanup, multiline search, empty input, Qt clipboard action wiring)');
