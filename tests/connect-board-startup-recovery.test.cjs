'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const board = fs.readFileSync(path.join(__dirname, '..', 'connect/board/index.html'), 'utf8');

assert.match(board, /Loading Hapn Connect/);
assert.match(board, /window\.addEventListener\('error'/);
assert.match(board, /window\.addEventListener\('unhandledrejection'/);
assert.match(board, /load\(\)\.catch\(error =>/);
assert.match(board, /window\.__hapnConnectShowError\?\.\(renderError\)/);
assert.match(board, /!window\\.sb\\?\\.auth \\|\\| !\\(window\\.sbPublic \\|\\| window\\.sb\\)\\?\\.rpc/);
assert.match(board, /String\(n \|\| ''\)\.trim\(\)/);
assert.match(board, /This Hapn feature has been disabled for your college/);
assert.match(board, /is_my_college_feature_enabled/);
assert.match(board, /is_college_feature_enabled/);


const inlineScripts = [...board.matchAll(/<script(?:\\s[^>]*)?>([\\s\\S]*?)<\\/script>/gi)]
  .map((match) => match[1])
  .filter((source) => source.trim());
assert.ok(inlineScripts.length > 0, 'Board page must contain inline application scripts');
for (const [index, source] of inlineScripts.entries()) {
  assert.doesNotThrow(() => new Function(source), `Inline board script ${index + 1} must parse`);
}

console.log('Connect board startup recovery checks passed.');
