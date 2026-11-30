const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const root = process.cwd();
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.svg':'image/svg+xml' };
const server = http.createServer((req,res) => {
  const pathname = decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
  const file = path.resolve(root,'.'+pathname);
  if (!file.startsWith(root + path.sep)) { res.writeHead(403).end(); return; }
  fs.readFile(file,(err,body) => {
    if (err) { res.writeHead(404).end('not found'); return; }
    res.writeHead(200,{'Content-Type':mime[path.extname(file)] || 'application/octet-stream'});
    res.end(body);
  });
});
const mockSupabase = `(() => {
  const user = {id:'phase4-browser-student',email:'student@example.test',user_metadata:{full_name:'Browser Student'}};
  let session = null;
  window.__phase4Calls = [];
  const ok = data => ({data,error:null});
  const auth = {
    getSession: async () => ok({session}),
    getUser: async () => ok({user:session?.user || null}),
    signUp: async args => { window.__phase4Calls.push(['signUp',args.email]); session={user}; return ok({user,session}); },
    signInWithPassword: async args => { window.__phase4Calls.push(['signInWithPassword',args.email]); session={user}; return ok({user,session}); },
    signInWithOAuth: async args => { window.__phase4Calls.push(['signInWithOAuth',args.provider]); return ok({url:'https://accounts.google.test'}); },
    resetPasswordForEmail: async email => { window.__phase4Calls.push(['resetPasswordForEmail',email]); return {error:null}; },
    exchangeCodeForSession: async code => { window.__phase4Calls.push(['exchangeCodeForSession',code]); session={user}; return {error:null}; },
    setSession: async tokens => { window.__phase4Calls.push(['setSession']); session={user}; return {error:null}; },
    updateUser: async () => ({error:null}),
    signOut: async () => { session=null; return {error:null}; }
  };
  window.supabase = {createClient:() => ({auth})};
})();`;

async function run() {
  await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
  const base='http://127.0.0.1:'+server.address().port;
  const browser=await chromium.launch({headless:true});
  try {
    const page=await browser.newPage();
    await page.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.118.0',route=>route.fulfill({status:200,contentType:'application/javascript',body:mockSupabase}));

    await page.goto(base+'/signup/');
    await page.locator('#full-name').fill('Browser Student');
    await page.locator('#email').fill('student@example.test');
    await page.locator('#password').fill('test-password-123');
    await page.locator('#signup-submit').click();
    await page.waitForURL('**/profile/');
    assert.equal(await page.evaluate(()=>window.__phase4Calls[0][0]),'signUp');

    await page.goto(base+'/login/');
    await page.locator('#email').fill('student@example.test');
    await page.locator('#password').fill('test-password-123');
    await page.locator('#login-submit').click();
    await page.waitForURL('**/profile/');
    assert.equal(await page.evaluate(()=>window.__phase4Calls[0][0]),'signInWithPassword');

    await page.goto(base+'/forgot-password/');
    await page.locator('#email').fill('student@example.test');
    await page.locator('#reset-request-submit').click();
    await page.waitForFunction(()=>document.querySelector('#account-notice')?.textContent.includes('recovery'));
    assert.equal(await page.evaluate(()=>window.__phase4Calls[0][0]),'resetPasswordForEmail');

    await page.goto(base+'/auth/callback/?code=mock-code&next=%2Fprofile%2F');
    await page.waitForURL('**/profile/');
    assert.equal(await page.evaluate(()=>window.__phase4Calls[0][0]),'exchangeCodeForSession');

    await page.goto(base+'/profile/');
    await page.waitForURL('**/login/?next=*');
    assert.match(page.url(),/login\/\?next=/);

    console.log('Phase 4 student browser smoke passed: signup, login, recovery request, OAuth/Auth callback session exchange, and unauthenticated profile redirect.');
  } finally {
    await browser.close();
    server.close();
  }
}
run().catch(error=>{console.error(error);process.exitCode=1;server.close();});
