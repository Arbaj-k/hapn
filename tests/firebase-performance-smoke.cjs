const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const root = path.join(__dirname, "..");
const common = fs.readFileSync(path.join(root, "js/common.js"), "utf8");
const worker = fs.readFileSync(path.join(root, "cloudflare/production-headers-worker.js"), "utf8");
const home = fs.readFileSync(path.join(root, "index.html"), "utf8");

assert.ok(common.includes('projectId: "hapn-36557"'), "Firebase project ID must match the registered web app");
assert.ok(common.includes('appId: "1:361525231901:web:1a035182e1d2e0c6c721f4"'), "Firebase web app ID must be configured");
assert.ok(common.includes("firebase-app-compat.js"), "Firebase App compat SDK must be loaded");
assert.ok(common.includes("firebase-performance-compat.js"), "Firebase Performance compat SDK must be loaded");
assert.ok(common.includes("addEventListener(" + '"load"'+ ", startPerformanceMonitoring"), "Performance SDK must initialize after page load");
assert.ok(common.includes("window.firebase.performance(app)"), "Firebase Performance Monitoring must initialize");
assert.ok(!common.includes("firebase.analytics()"), "Do not initialize a duplicate Firebase Analytics instance");
assert.ok(worker.includes("https://www.gstatic.com"), "Worker CSP must allow Firebase SDK scripts");
assert.ok(worker.includes("https://firebaselogging.googleapis.com"), "Worker CSP must allow Firebase performance logging");
assert.ok(worker.includes("https://firebaseperfm.com"), "Worker CSP must allow Firebase performance collection");
assert.ok(home.includes("https://www.gstatic.com"), "Home CSP must allow Firebase SDK scripts");
assert.ok(home.includes("https://firebaselogging.googleapis.com"), "Home CSP must allow Firebase performance logging");

console.log("Firebase Performance Monitoring smoke test passed.");
