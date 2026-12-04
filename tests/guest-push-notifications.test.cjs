const assert = require('node:assert/strict');
const fs = require('node:fs');
const common = fs.readFileSync('js/common.js', 'utf8');
const worker = fs.readFileSync('OneSignalSDKWorker.js', 'utf8');
const push = fs.readFileSync('supabase/functions/send-event-push/index.ts', 'utf8');

assert.match(common, /No Hapn account or registration is needed/);
assert.match(common, /OneSignal\.User\.PushSubscription\.optIn\(\)/);
assert.match(common, /!subscription\.id \|\| !subscription\.optedIn/);
assert.match(common, /if \(currentUser && currentUser\.id\) await registerHapnFcm\(currentUser\.id\)/);
assert.match(common, /serviceWorkerPath: '\/OneSignalSDKWorker\.js'/);
assert.match(worker, /OneSignalSDK\.sw\.js/);
assert.match(push, /payload\.included_segments = \["Subscribed Users"\]/);
assert.match(push, /audience === "all"/);
console.log('Guest push notification opt-in and public broadcast checks passed.');
