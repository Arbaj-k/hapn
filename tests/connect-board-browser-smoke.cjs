'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { chromium } = require('playwright');

const root = path.resolve(__dirname, '..');
const contentTypes = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.webmanifest': 'application/manifest+json',
  '.svg': 'image/svg+xml',
  '.png': 'image/png'
};

async function main() {
  const server = http.createServer((req, res) => {
    const pathname = decodeURIComponent(new URL(req.url, 'http://127.0.0.1').pathname);
    const relative = pathname.replace(/^\\/+/, '');
    let file = path.join(root, relative);
    if (pathname.endsWith('/')) file = path.join(file, 'index.html');
    if (!file.startsWith(root + path.sep)) {
      res.writeHead(403).end('Forbidden');
      return;
    }
    fs.readFile(file, (error, data) => {
      if (error) {
        res.writeHead(404).end('Not found');
        return;
      }
      res.writeHead(200, { 'content-type': contentTypes[path.extname(file)] || 'application/octet-stream' });
      res.end(data);
    });
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  const browser = await chromium.launch({ headless: true });
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  const pageErrors = [];
  page.on('pageerror', (error) => pageErrors.push(error.message));

  const collegeId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  const stub = `(() => {
    const collegeId = '${collegeId}';
    const posts = [{
      id: '11111111-1111-4111-8111-111111111111',
      college_id: collegeId,
      user_id: null,
      display_name: 'Test Student',
      academic_year: '1st Year',
      post_type: 'Help',
      custom_type: null,
      body: 'Campus Board desktop and mobile render smoke test.',
      image_url: null,
      status: 'active',
      expires_at: null,
      created_at: new Date().toISOString(),
      college_name: 'VGU',
      public_profile_id: null,
      public_avatar_path: null
    }];
    const client = {
      auth: { getSession: async () => ({ data: { session: null }, error: null }) },
      rpc: async (name) => {
        if (name === 'is_college_feature_enabled') return { data: true, error: null };
        if (name === 'get_public_campus_board_posts') return { data: posts, error: null };
        return { data: [], error: null };
      },
      storage: { from: () => ({ getPublicUrl: () => ({ data: { publicUrl: '' } }) }) }
    };
    window.sb = client;
    window.sbPublic = client;
    window.HapnCollegeSelection = {
      ready: Promise.resolve(),
      get: () => collegeId,
      getName: () => 'VGU'
    };
  })();`;

  try {
    await page.route('https://cdn.jsdelivr.net/**', (route) => route.fulfill({ status: 200, contentType: 'application/javascript', body: '' }));
    await page.route('**/js/config.js*', (route) => route.fulfill({ status: 200, contentType: 'application/javascript', body: 'window.CE = window.CE || {}; window.CE.setupProblem = () => "Supabase test stub unavailable";' }));
    await page.route('**/js/supabase.js*', (route) => route.fulfill({ status: 200, contentType: 'application/javascript', body: stub }));
    await page.route('**/js/college-selection.js*', (route) => route.fulfill({ status: 200, contentType: 'application/javascript', body: '' }));
    await page.route('**/js/student-header.js*', (route) => route.fulfill({ status: 200, contentType: 'application/javascript', body: '' }));
    await page.route('https://fonts.googleapis.com/**', (route) => route.fulfill({ status: 200, contentType: 'text/css', body: '' }));
    await page.route('https://fonts.gstatic.com/**', (route) => route.abort());

    const url = `http://127.0.0.1:${address.port}/connect/board/`;
    await page.goto(url, { waitUntil: 'domcontentloaded' });
    await page.locator('#view .post').waitFor({ timeout: 8000 });
    assert.equal(await page.locator('#view h1').textContent(), 'Campus Board.');
    assert.equal(await page.locator('#view .post').count(), 1);
    assert.notEqual(await page.locator('#sidebar').evaluate((el) => getComputedStyle(el).display), 'none');
    assert.equal(await page.locator('#mnav').evaluate((el) => getComputedStyle(el).display), 'none');

    await page.evaluate(() => window.dispatchEvent(new ErrorEvent('error', { message: 'SIMULATED_CONNECT_RENDER_ERROR' })));
    assert.equal(await page.locator('#view h3').textContent(), 'Hapn Connect could not load');
    assert.match(await page.locator('#view').textContent(), /SIMULATED_CONNECT_RENDER_ERROR/);

    await page.setViewportSize({ width: 390, height: 844 });
    await page.reload({ waitUntil: 'domcontentloaded' });
    await page.locator('#view .post').waitFor({ timeout: 8000 });
    assert.equal(await page.locator('#view h1').textContent(), 'Campus Board.');
    assert.equal(await page.locator('#view .post').count(), 1);
    assert.equal(await page.locator('#mnav').evaluate((el) => getComputedStyle(el).display), 'flex');
    assert.equal(await page.locator('#mnav button').count(), 5);
    assert.equal(await page.locator('#mnav a.mobile-primary-link').count(), 0);
    assert.deepEqual(pageErrors, [], 'Desktop and mobile must not emit uncaught page errors');

    console.log('Connect board desktop, mobile and runtime-error recovery browser checks passed.');
  } finally {
    await browser.close();
    await new Promise((resolve) => server.close(resolve));
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
