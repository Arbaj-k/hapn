const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const root = path.join(__dirname, "..");
const common = fs.readFileSync(path.join(root, "js/common.js"), "utf8");
const worker = fs.readFileSync(path.join(root, "cloudflare/production-headers-worker.js"), "utf8");
const home = fs.readFileSync(path.join(root, "index.html"), "utf8");

assert.ok(common.includes('projectId: "hapn-36557"'), "Firebase project ID must match the registered web app");
assert.ok(common.includes('appId: "1:361525231901:web:1a035182e1d2e0c6c721f4"'), "Firebase web app ID must be configured");
assert.ok(common.includes("firebase-performance-standalone.js"), "Firebase standalone Performance SDK must be loaded");
assert.ok(common.includes("addEventListener(" + '"load"'+ ", startPerformanceMonitoring"), "Performance SDK must initialize after page load");
assert.ok(common.includes("window.HapnFirebasePerformance = firebaseApp.performance()"), "Firebase Performance Monitoring must initialize on the shared Firebase app");
assert.ok(!common.includes("firebase.analytics()"), "Do not initialize a duplicate Firebase Analytics instance");
assert.ok(worker.includes("https://www.gstatic.com"), "Worker CSP must allow Firebase SDK scripts");
assert.ok(worker.includes("https://firebaselogging.googleapis.com"), "Worker CSP must allow Firebase performance logging");
assert.ok(worker.includes("https://firebaseperfm.com"), "Worker CSP must allow Firebase performance collection");
assert.ok(home.includes("https://www.gstatic.com"), "Home CSP must allow Firebase SDK scripts");
assert.ok(home.includes("https://firebaselogging.googleapis.com"), "Home CSP must allow Firebase performance logging");


assert.ok(common.includes("firebase-remote-config-compat.js"), "Firebase Remote Config SDK must be loaded");
assert.ok(common.includes("window.HapnRemoteConfig = remoteConfig"), "Remote Config instance must be exposed");
assert.ok(common.includes("remoteConfig.fetchAndActivate()"), "Remote Config must fetch and activate values");
assert.ok(common.includes("minimumFetchIntervalMillis: 60 * 60 * 1000"), "Remote Config fetches must be cached for at least one hour");
assert.ok(common.includes("maintenance_mode: false"), "Safe maintenance-mode default must be disabled");
assert.ok(common.includes("feature_hapnx_enabled: true"), "HapnX must remain enabled by default");
assert.ok(worker.includes("https://firebaseremoteconfig.googleapis.com"), "Worker CSP must allow Firebase Remote Config requests");

console.log("Firebase Performance and Remote Config smoke tests passed.");
