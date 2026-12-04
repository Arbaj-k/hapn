'use strict';
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const root = process.cwd();
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.svg':'image/svg+xml' };
const server = http.createServer((req,res) => {
  const pathname = decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
  if (pathname === '/js/config.js') {
    res.writeHead(200,{'Content-Type':'text/javascript'}).end("window.CE_CONFIG={SUPABASE_URL:'https://test.supabase.co',SUPABASE_ANON_KEY:'test-anon-key'};");
    return;
  }
  if (pathname === '/after-auth/' || pathname === '/profile/') {
    res.writeHead(200,{'Content-Type':'text/html'}).end('<!doctype html><title>Auth destination</title>');
    return;
  }
  const requested = path.resolve(root,'.'+pathname);
  const file = pathname.endsWith('/') ? path.join(requested,'index.html') : requested;
  if (!file.startsWith(root + path.sep)) { res.writeHead(403).end(); return; }
  fs.readFile(file,(err,body) => {
    if (err) { res.writeHead(404).end('not found'); return; }
    res.writeHead(200,{'Content-Type':mime[path.extname(file)] || 'application/octet-stream'});
    res.end(body);
  });
});

const mockSupabase = `(() => {
  const user = {id:'phase2-auth-user',email:'student@example.test',user_metadata:{full_name:'Phase Two Student'}};
  let session = JSON.parse(localStorage.getItem('hapn-auth-session') || 'null');
  let authStateCallback = null;
  window.__authCalls = JSON.parse(localStorage.getItem('phase2-auth-calls') || '[]');
  const record = (name,args) => { window.__authCalls.push({name,args}); localStorage.setItem('phase2-auth-calls',JSON.stringify(window.__authCalls)); };
  const saveSession = value => {
    session=value;
    if(value)localStorage.setItem('hapn-auth-session',JSON.stringify(value));
    else localStorage.removeItem('hapn-auth-session');
  };
  const auth = {
    onAuthStateChange: callback => {authStateCallback=callback;return {data:{subscription:{unsubscribe(){}}}};},
    getSession: async () => ({data:{session},error:null}),
    getUser: async () => ({data:{user:session?.user||null},error:null}),
    signUp: async args => {record('signUp',args);return {data:{user,session:null},error:null};},
    signInWithPassword: async args => {record('signInWithPassword',args);session={user,access_token:'access',refresh_token:'refresh'};saveSession(session);return {data:{user,session},error:null};},
    signInWithOAuth: async args => {record('signInWithOAuth',args);return {data:{url:'https://accounts.google.test'},error:null};},
    resetPasswordForEmail: async (email,options) => {record('resetPasswordForEmail',{email,options});return {data:{},error:null};},
    exchangeCodeForSession: async code => {record('exchangeCodeForSession',code);session={user,access_token:'access',refresh_token:'refresh'};saveSession(session);return {data:{user,session},error:null};},
    setSession: async tokens => {record('setSession',tokens);session={user,access_token:tokens.access_token,refresh_token:tokens.refresh_token};saveSession(session);return {data:{user,session},error:null};},
    updateUser: async attributes => {record('updateUser',attributes);return {data:{user},error:null};},
    signOut: async () => {record('signOut',{});saveSession(null);authStateCallback?.('SIGNED_OUT',null);return {error:null};}
  };
  const client={auth,from:(table)=>({select(){return this;},eq(){return this;},maybeSingle:async()=>({data:table==='profiles'?{role:'student',is_active:true,college_id:'college-1',college_email_verified:true}:null,error:null})})};
  window.supabase={createClient:()=>client};
})();`;

async function run(){
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const base='http://127.0.0.1:'+server.address().port;
  const browser=await chromium.launch({headless:true});
  try{
    const page=await browser.newPage();
    await page.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.118.0',route=>route.fulfill({status:200,contentType:'application/javascript',body:mockSupabase}));

    // Signup creates a normal Hapn identity and waits for email confirmation.
    await page.goto(base+'/signup/?next=%2Fafter-auth%2F');
    await page.locator('#full-name').fill('Phase Two Student');
    await page.locator('#email').fill('student@example.test');
    await page.locator('#password').fill('safe-password-123');
    await page.locator('#signup-submit').click();
    await page.waitForFunction(()=>document.querySelector('#account-notice')?.textContent.includes('confirm it'));
    assert.equal(new URL(page.url()).pathname,'/signup/');
    const signup=await page.evaluate(()=>window.__authCalls.find(x=>x.name==='signUp'));
    assert.equal(signup.args.options.emailRedirectTo.includes('/auth/callback/'),true);
    assert.deepEqual(Object.keys(signup.args.options.data).sort(),['full_name']);
    assert.equal(signup.args.options.data.role,undefined);
    assert.equal(signup.args.options.data.college_email_verified,undefined);

    // Password login establishes one persistent session and returns to next.
    await page.goto(base+'/login/?next=%2Fafter-auth%2F');
    await page.locator('#email').fill('student@example.test');
    await page.locator('#password').fill('safe-password-123');
    await page.locator('#login-submit').click();
    await page.waitForURL('**/after-auth/');
    assert.equal(await page.evaluate(()=>localStorage.getItem('hapn-auth-session')!==null),true);

    // A saved session bypasses the login form and does not create another session.
    await page.goto(base+'/login/?next=%2Fafter-auth%2F');
    await page.waitForURL('**/after-auth/');
    assert.equal(await page.evaluate(()=>JSON.parse(localStorage.getItem('phase2-auth-calls')).filter(x=>x.name==='signInWithPassword').length),1);

    // Google OAuth must use the same first-party callback and preserve next.
    await page.evaluate(()=>localStorage.removeItem('hapn-auth-session'));
    await page.goto(base+'/login/?next=%2Fafter-auth%2F');
    await page.locator('#google-login').click();
    const oauth=await page.evaluate(()=>window.__authCalls.find(x=>x.name==='signInWithOAuth'));
    assert.equal(oauth.args.provider,'google');
    assert.equal(oauth.args.options.redirectTo,base+'/auth/callback/?next=%2Fafter-auth%2F');

    // PKCE callback exchanges the code, then follows the same-origin return path.
    await page.goto(base+'/auth/callback/?code=phase2-pkce&next=%2Fafter-auth%2F');
    await page.waitForURL('**/after-auth/');
    assert.equal(await page.evaluate(()=>JSON.parse(localStorage.getItem('phase2-auth-calls')).some(x=>x.name==='exchangeCodeForSession'&&x.args==='phase2-pkce')),true);

    // Legacy access/refresh-token callback remains supported.
    await page.goto(base+'/auth/callback/?next=%2Fafter-auth%2F#access_token=legacy-access&refresh_token=legacy-refresh');
    await page.waitForURL('**/after-auth/');
    const setSession=await page.evaluate(()=>JSON.parse(localStorage.getItem('phase2-auth-calls')).find(x=>x.name==='setSession'));
    assert.equal(setSession.args.access_token,'legacy-access');
    assert.equal(setSession.args.refresh_token,'legacy-refresh');

    // Password recovery sends a callback URL, establishes recovery session, and updates password.
    await page.goto(base+'/forgot-password/');
    await page.locator('#email').fill('student@example.test');
    await page.locator('#reset-request-submit').click();
    await page.waitForFunction(()=>document.querySelector('#account-notice')?.textContent.includes('recovery'));
    const recoveryRequest=await page.evaluate(()=>window.__authCalls.find(x=>x.name==='resetPasswordForEmail'));
    assert.equal(recoveryRequest.args.options.redirectTo,base+'/auth/callback/?flow=recovery&next=%2Fprofile%2F');
    await page.goto(base+'/auth/callback/?code=phase2-recovery&flow=recovery&next=%2Fprofile%2F');
    await page.waitForURL('**/forgot-password/?recovery=1');
    await page.locator('#new-password').fill('updated-password-123');
    await page.locator('#reset-password-submit').click();
    await page.waitForFunction(()=>window.__authCalls.some(x=>x.name==='updateUser'));
    const update=await page.evaluate(()=>JSON.parse(localStorage.getItem('phase2-auth-calls')).find(x=>x.name==='updateUser'));
    assert.equal(update.args.password,'updated-password-123');

    // Logout clears the shared persistent session.
    await page.evaluate(()=>sb.auth.signOut());
    assert.equal(await page.evaluate(()=>localStorage.getItem('hapn-auth-session')),null);

    // External and auth-loop return targets must never be followed.
    await page.goto(base+'/auth/callback/?code=phase2-safe&next=https%3A%2F%2Fevil.example');
    await page.waitForURL('**/profile/');
    assert.equal(new URL(page.url()).origin,base);
    await page.goto(base+'/auth/callback/?code=phase2-loop&next=%2Flogin');
    await page.waitForURL('**/profile/');
    assert.equal(new URL(page.url()).origin,base);
    await page.goto(base+'/auth/callback/?code=phase2-protocol-relative&next=%2F%2Fevil.example%2Fsteal');
    await page.waitForURL('**/profile/');
    assert.equal(new URL(page.url()).origin,base);
    await page.goto(base+'/auth/callback/?code=phase2-javascript&next=javascript%3Aalert(1)');
    await page.waitForURL('**/profile/');
    assert.equal(new URL(page.url()).origin,base);

    console.log('Phase 2 Auth foundation browser smoke passed: email signup confirmation state, no public role/verification assignment, password login, session reuse, Google OAuth callback URL, PKCE and legacy callback exchange, recovery email/callback/password update, same-origin return URL allowlisting, rejection of external/protocol-relative/javascript/auth-loop targets, and logout.');
  }finally{
    await browser.close();
    server.close();
  }
}
run().catch(error=>{console.error(error);process.exitCode=1;server.close();});
