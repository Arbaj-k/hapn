const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const root = process.cwd();
const mime = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml' };
const server = http.createServer((req, res) => {
  const pathname = decodeURIComponent(new URL(req.url, 'http://127.0.0.1').pathname);
  const file = path.resolve(root, '.' + pathname);
  if (!file.startsWith(root + path.sep)) { res.writeHead(403).end(); return; }
  fs.readFile(file, (err, body) => {
    if (err) { res.writeHead(404).end('not found'); return; }
    res.writeHead(200, { 'Content-Type': mime[path.extname(file)] || 'application/octet-stream' });
    res.end(body);
  });
});

function mockInit(profileResult, factorStatus = 'verified', initiallySignedIn = true, factorIds = ['factor-1'], staffContext = false) {
  return `(() => {
    let aal = localStorage.getItem('hapn-browser-test-aal') || 'aal1';
    if (${initiallySignedIn}) localStorage.setItem('hapn-browser-test-auth', '1');
    let signedIn = localStorage.getItem('hapn-browser-test-auth') === '1';
    const user = { id: 'browser-test-user', email: 'admin@example.test' };
    const profileResponse = ${JSON.stringify(profileResult)};
    const factorStatus = ${JSON.stringify(factorStatus)};
    const factorIds = ${JSON.stringify(factorIds)};
    const staffContextEnabled = ${JSON.stringify(staffContext)};
    window.__mfaChallenges = [];
    const query = (table) => {
      const q = { select(){return q;}, eq(){return q;}, maybeSingle: async () => {
        if (table === 'profiles') return profileResponse;
        if (table === 'admins') return { data: { user_id: user.id, role: 'admin' }, error: null };
        return { data: null, error: null };
      }};
      return q;
    };
    const client = {
      from: query,
      rpc: async (name) => ({data:staffContextEnabled && name === 'current_college_staff_clubs_context' ? {college_id:'college-1',permission:'clubs_manage'} : null,error:null}),
      auth: {
        getSession: async () => ({data:{session:localStorage.getItem('hapn-browser-test-auth') === '1' ? {user, access_token:'fake'} : null},error:null}),
        getUser: async () => ({data:{user},error:null}),
        signOut: async () => { signedIn = false; localStorage.removeItem('hapn-browser-test-auth'); return {error:null}; },
        signInWithPassword: async () => { signedIn = true; localStorage.setItem('hapn-browser-test-auth', '1'); return {data:{user},error:null}; },
        mfa: {
          getAuthenticatorAssuranceLevel: async () => ({data:{currentLevel:aal,nextLevel:aal},error:null}),
          listFactors: async () => ({data:{totp:factorIds.map((id,index)=>({id,status:factorStatus,friendly_name:'Device '+(index+1)}))},error:null}),
          challenge: async ({factorId}) => { window.__mfaChallenges.push(factorId); return {data:{id:'challenge-'+factorId},error:null}; },
          verify: async () => { aal='aal2'; localStorage.setItem('hapn-browser-test-aal','aal2'); return {data:{},error:null}; },
          enroll: async () => ({data:{id:'factor-new',totp:{qr_code:'data:image/png;base64,AA==',secret:'TESTSECRET'}},error:null})
        }
      }
    };
    window.CE_CONFIG = { SUPABASE_URL:'http://127.0.0.1:54321', SUPABASE_ANON_KEY:'local-test-key' };
    window.supabase = { createClient: () => client };
  })();`;
}

async function run() {
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  const base = 'http://127.0.0.1:' + address.port;
  const browser = await chromium.launch({ headless: true });
  try {
    const page = await browser.newPage();
    await page.route('https://cdn.jsdelivr.net/**', route => route.fulfill({ status: 200, contentType: 'application/javascript', body: mockInit({data:{role:'college_admin',is_active:true,college_id:'college-1'},error:null}) }));

    // Verified College Admin: AAL1 must be challenged, then the browser must
    // redirect only after the mock Auth client confirms AAL2.
    await page.goto(base + '/admin/mfa.html?next=%2Fadmin%2Fdashboard.html');
    await page.waitForTimeout(300);
    if (await page.locator('#mfa-submit').isDisabled()) {
      const state = await page.evaluate(() => ({
        message: document.querySelector('#mfa-message')?.textContent,
        title: document.querySelector('#mfa-title')?.textContent,
        hasClient: !!window.sb,
        config: window.CE_CONFIG,
        library: !!window.supabase?.createClient
      }));
      throw new Error('MFA page did not initialize: ' + JSON.stringify(state));
    }
    await page.locator('#mfa-code').fill('123456');
    await page.locator('#mfa-form button[type=submit]').click();
    await page.waitForURL('**/admin/dashboard.html');
    assert.match(page.url(), /\/admin\/dashboard\.html$/);

    // Multiple verified authenticators must be selectable and each selection
    // must create a challenge for the chosen factor.
    const multiFactor = await browser.newPage();
    await multiFactor.route('https://cdn.jsdelivr.net/**', route => route.fulfill({ status: 200, contentType: 'application/javascript', body: mockInit({data:{role:'college_admin',is_active:true,college_id:'college-1'},error:null}, 'verified', true, ['factor-1','factor-2']) }));
    await multiFactor.goto(base + '/admin/mfa.html');
    await multiFactor.locator('#mfa-factor-select').waitFor({state:'visible'});
    assert.equal(await multiFactor.locator('#mfa-factor-select option').count(), 2);
    await multiFactor.locator('#mfa-factor-select').selectOption('factor-2');
    await multiFactor.waitForFunction(() => window.__mfaChallenges.at(-1) === 'factor-2');
    await multiFactor.locator('#mfa-code').fill('123456');
    await multiFactor.locator('#mfa-form button[type=submit]').click();
    await multiFactor.waitForURL('**/admin/dashboard.html');
    await multiFactor.close();

    // A College Admin cannot use a crafted next parameter to enter the
    // Super Admin control centre; role-bound routing falls back to the admin dashboard.
    const collegeAdminSpoof = await browser.newPage();
    await collegeAdminSpoof.route('https://cdn.jsdelivr.net/**', route => route.fulfill({
      status: 200, contentType: 'application/javascript',
      body: mockInit({data:{role:'college_admin',is_active:true,college_id:'college-1'},error:null})
    }));
    await collegeAdminSpoof.goto(base + '/admin/mfa.html?next=%2Fadmin%2Fsuper-admin.html');
    await collegeAdminSpoof.locator('#mfa-code').fill('123456');
    await collegeAdminSpoof.locator('#mfa-form button[type=submit]').click();
    await collegeAdminSpoof.waitForURL('**/admin/dashboard.html');
    assert.equal(new URL(collegeAdminSpoof.url()).pathname, '/admin/dashboard.html');
    await collegeAdminSpoof.close();

    // A Super Admin who opens MFA directly without a next parameter must
    // return to the Super Admin control centre, never the College Admin dashboard.
    const superAdminDirectMfa = await browser.newPage();
    await superAdminDirectMfa.route('https://cdn.jsdelivr.net/**', route => route.fulfill({
      status: 200, contentType: 'application/javascript',
      body: mockInit({data:{role:'super_admin',is_active:true},error:null})
    }));
    await superAdminDirectMfa.goto(base + '/admin/mfa.html');
    await superAdminDirectMfa.locator('#mfa-code').fill('123456');
    await superAdminDirectMfa.locator('#mfa-form button[type=submit]').click();
    await superAdminDirectMfa.waitForURL('**/admin/super-admin.html');
    assert.equal(new URL(superAdminDirectMfa.url()).pathname, '/admin/super-admin.html');
    await superAdminDirectMfa.close();

    // A Super Admin cannot be downgraded to the College Admin dashboard by
    // supplying a crafted next parameter.
    const superAdminWrongNext = await browser.newPage();
    await superAdminWrongNext.route('https://cdn.jsdelivr.net/**', route => route.fulfill({
      status: 200, contentType: 'application/javascript',
      body: mockInit({data:{role:'super_admin',is_active:true},error:null})
    }));
    await superAdminWrongNext.goto(base + '/admin/mfa.html?next=%2Fadmin%2Fdashboard.html');
    await superAdminWrongNext.locator('#mfa-code').fill('123456');
    await superAdminWrongNext.locator('#mfa-form button[type=submit]').click();
    await superAdminWrongNext.waitForURL('**/admin/super-admin.html');
    assert.equal(new URL(superAdminWrongNext.url()).pathname, '/admin/super-admin.html');
    await superAdminWrongNext.close();

    // Dot-segment traversal in the post-MFA next parameter must not escape
    // the /admin/ namespace; it falls back to the admin dashboard.
    const traversal = await browser.newPage();
    await traversal.route('https://cdn.jsdelivr.net/**', route => route.fulfill({ status: 200, contentType: 'application/javascript', body: mockInit({data:{role:'college_admin',is_active:true,college_id:'college-1'},error:null}) }));
    await traversal.goto(base + '/admin/mfa.html?next=%2Fadmin%2F..%2F..%2Fevents%2F');
    await traversal.locator('#mfa-code').fill('123456');
    await traversal.locator('#mfa-form button[type=submit]').click();
    await traversal.waitForURL('**/admin/dashboard.html');
    assert.match(traversal.url(), /\/admin\/dashboard\.html$/);
    await traversal.close();

    // Delegated Clubs staff can enroll/verify MFA and return only to the Clubs page.
    const delegatedStaff = await browser.newPage();
    await delegatedStaff.route('https://cdn.jsdelivr.net/**', route => route.fulfill({
      status: 200, contentType: 'application/javascript',
      body: mockInit({data:{role:'student',is_active:true,college_id:'college-1'},error:null}, 'verified', true, ['staff-factor'], true)
    }));
    await delegatedStaff.goto(base + '/admin/mfa.html?next=%2Fadmin%2Fsuper-admin.html');
    await delegatedStaff.waitForFunction(() => document.querySelector('#mfa-submit') && !document.querySelector('#mfa-submit').disabled);
    await delegatedStaff.locator('#mfa-code').fill('123456');
    await delegatedStaff.locator('#mfa-form button[type=submit]').click();
    await delegatedStaff.waitForURL('**/admin/clubs.html');
    assert.match(delegatedStaff.url(), /\/admin\/clubs\.html$/);
    await delegatedStaff.close();

    // A profile query error must not silently turn into legacy-admin access.
    const denied = await browser.newPage();
    await denied.route('https://cdn.jsdelivr.net/**', route => route.fulfill({ status: 200, contentType: 'application/javascript', body: mockInit({data:null,error:{code:'42501',message:'permission denied'}}) }));
    await denied.goto(base + '/admin/mfa.html');
    await denied.waitForFunction(() => document.querySelector('#mfa-message')?.hidden === false);
    assert.match(await denied.locator('#mfa-message').innerText(), /permission denied/i);
    await denied.close();

    // An inactive account is signed out and denied before factor enrollment.
    const inactive = await browser.newPage();
    await inactive.route('https://cdn.jsdelivr.net/**', route => route.fulfill({ status: 200, contentType: 'application/javascript', body: mockInit({data:{role:'super_admin',is_active:false},error:null}) }));
    await inactive.goto(base + '/admin/mfa.html');
    await inactive.waitForFunction(() => document.querySelector('#mfa-message')?.hidden === false);
    assert.match(await inactive.locator('#mfa-message').innerText(), /not an active Hapn administrator/i);
    await inactive.close();

    // Super Admin password login must route an AAL1 session to MFA, not the
    // protected control centre directly.
    const superAdmin = await browser.newPage();
    await superAdmin.route('https://cdn.jsdelivr.net/**', route => route.fulfill({ status: 200, contentType: 'application/javascript', body: mockInit({data:{role:'super_admin',is_active:true},error:null}, 'verified', false) }));
    await superAdmin.goto(base + '/admin/super-admin-login.html');
    await superAdmin.locator('#email').fill('owner@example.test');
    await superAdmin.locator('#password').fill('test-password');
    await superAdmin.locator('#login-button').click();
    await superAdmin.waitForURL('**/admin/mfa.html?next=%2Fadmin%2Fsuper-admin.html');
    assert.match(superAdmin.url(), /mfa\.html\?next=/);

    console.log('Admin MFA browser smoke passed: College Admin challenge/AAL2 redirect, fail-closed profile errors, inactive-account denial, and Super Admin MFA routing.');
  } finally {
    await browser.close();
    server.close();
  }
}
run().catch(error => { console.error(error); process.exitCode = 1; server.close(); });
