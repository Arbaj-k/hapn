const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const root = process.cwd();
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.svg':'image/svg+xml' };
const server = http.createServer((req,res) => {
  const pathname = decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
  const requested = path.resolve(root,'.'+pathname);
  const file = pathname.endsWith('/') ? path.join(requested,'index.html') : requested;
  if (pathname === '/js/config.js') { res.writeHead(200,{'Content-Type':'text/javascript'}).end("window.CE_CONFIG={SUPABASE_URL:'https://test.supabase.co',SUPABASE_ANON_KEY:'test-anon-key'};"); return; }
  if (!file.startsWith(root + path.sep)) { res.writeHead(403).end(); return; }
  fs.readFile(file,(err,body) => {
    if (err) { res.writeHead(404).end('not found'); return; }
    res.writeHead(200,{'Content-Type':mime[path.extname(file)] || 'application/octet-stream'});
    res.end(body);
  });
});
const mockSupabase = `(() => {
  const user = {id:'phase4-browser-student',email:'student@example.test',user_metadata:{full_name:'Browser Student'}};
  let session = JSON.parse(localStorage.getItem('phase4-browser-session') || 'null');
  let manualPending = false;
  window.__phase4Calls = JSON.parse(localStorage.getItem('phase4-browser-calls') || '[]');
  window.__phase4ProfileLookups = [];
  const record = entry => { window.__phase4Calls.push(entry); localStorage.setItem('phase4-browser-calls',JSON.stringify(window.__phase4Calls)); };
  const saveSession = value => { session=value; if(value)localStorage.setItem('phase4-browser-session',JSON.stringify(value)); else localStorage.removeItem('phase4-browser-session'); };
  const ok = data => ({data,error:null});
  let authStateCallback = null;
  const auth = {
    onAuthStateChange: callback => { authStateCallback=callback; return {data:{subscription:{unsubscribe(){}}}}; },
    getSession: async () => ok({session}),
    getUser: async () => ok({user:session?.user || null}),
    signUp: async args => { record(['signUp',args.email]); saveSession({user}); return ok({user,session}); },
    signInWithPassword: async args => { const signedInUser={...user,id:'phase4-browser-'+String(args.email||'student').split('@')[0],email:args.email}; record(['signInWithPassword',args.email]); saveSession({user:signedInUser}); return ok({user:signedInUser,session}); },
    signInWithOAuth: async args => { record(['signInWithOAuth',args.provider]); return ok({url:'https://accounts.google.test'}); },
    resetPasswordForEmail: async email => { record(['resetPasswordForEmail',email]); return {error:null}; },
    exchangeCodeForSession: async code => { record(['exchangeCodeForSession',code]); saveSession({user}); return {error:null}; },
    setSession: async tokens => { record(['setSession']); saveSession({user}); return {error:null}; },
    updateUser: async () => ({error:null}),
    mfa: { getAuthenticatorAssuranceLevel: async () => ok({currentLevel:'aal2',nextLevel:'aal2'}) },
    signOut: async () => { saveSession(null); authStateCallback?.('SIGNED_OUT',null); return {error:null}; }
  };
  const from = table => {
    const q = {
      select(){return q;},
      eq(){return q;},
      maybeSingle: async () => {
        const currentUser=session?.user || user;
        // The browser fixture explicitly seeds a database role for role-routing
        // cases. Prefer that value so the mocked profile remains deterministic,
        // and make its user_id/email match the active Auth session.
        const simulatedRole=localStorage.getItem('phase4-browser-role');
        const inferredRole=currentUser.email?.startsWith('college_admin@')?'college_admin'
          :currentUser.email?.startsWith('super_admin@')?'super_admin':'student';
        const profile=table==='profiles' ? {
          user_id:currentUser.id,email:currentUser.email,full_name:'Browser Student',
          role:simulatedRole || inferredRole,is_active:true,
          college_id:'college-test',phone:null,department:null,graduation_year:null,bio:null,avatar_path:null,
          college_email:null,college_email_verified:false,verified_campus_badge:false
        } : null;
        if(table==='profiles')window.__phase4ProfileLookups.push({userId:currentUser.id,role:profile.role});
        return ok(profile);
      },
      order: async () => ok([{id:'college-test',name:'Test College'}])
    };
    return q;
  };
  const rpc = async name => { if(name==='current_college_id')return ok('college-test'); if(name==='request_manual_college_verification'){manualPending=true;return ok('request-test');} if(name==='get_my_college_verification_request')return ok(manualPending?[{status:'pending',admin_note:null}]:[]); return ok([]); };
  const functions = {invoke: async (name,args) => {
    record(['invoke',name,args.body.action,args.body]);
    if(localStorage.getItem('phase4-invoke-mode')==='expired')return {data:null,error:{message:'Edge Function returned a non-2xx status code',context:{json:async()=>({error:'This verification link is invalid, expired, or already used.'})}}};
    return ok({success:true,message:'Verification link sent. Check your college inbox.',return_path:'/profile/'});
  }};
  const client = {auth,from,rpc,functions,storage:{from:()=>({getPublicUrl:()=>({data:{publicUrl:'/avatar.png'}})})}};
  window.supabase = {createClient:() => client};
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
    await page.waitForFunction(()=>document.querySelector('#full-name')?.value==='Browser Student');
    assert.equal(await page.evaluate(()=>window.__phase4Calls.at(-1)[0]),'signUp');
    await page.locator('#manual-email').fill('student@college.test');
    await page.locator('#manual-verification-form button[type=submit]').click();
    await page.waitForFunction(()=>document.querySelector('#manual-submit')?.disabled===true);
    assert.match(await page.locator('#account-notice').innerText(),/Manual verification request submitted/i);

    // Email verification request from the student profile invokes the Edge Function
    // with the selected college, normalized address and safe return path.
    await page.locator('#college-email').fill(' Student@College.Test ');
    await page.locator('#college-email-form').locator('button[type=submit]').click();
    await page.waitForFunction(()=>document.querySelector('#account-notice')?.textContent.includes('Verification link sent'));
    const requestCall=await page.evaluate(()=>window.__phase4Calls.filter(call=>call[0]==='invoke').at(-1));
    assert.equal(requestCall[1],'college-verification');
    assert.equal(requestCall[2],'request');
    assert.equal(requestCall[3].college_id,'college-test');
    assert.equal(requestCall[3].college_email,'student@college.test');
    assert.equal(requestCall[3].return_to,'/profile/');

    // An active session should bypass the login form and continue to the requested page.
    await page.goto(base+'/login/?next=%2Fprofile%2F');
    await page.waitForURL('**/profile/');
    assert.equal(await page.evaluate(()=>window.__phase4Calls.filter(call=>call[0]==='signInWithPassword').length),0);
    await page.evaluate(()=>sb.auth.signOut());

    await page.goto(base+'/login/');
    await page.locator('#email').fill('student@example.test');
    await page.locator('#password').fill('test-password-123');
    await page.locator('#login-submit').click();
    await page.waitForURL('**/profile/');
    assert.equal(await page.evaluate(()=>window.__phase4Calls.at(-1)[0]),'signInWithPassword');

    // Phase 7 responsive profile checks at phone, tablet and desktop widths.
    for (const viewport of [{width:390,height:844,name:'mobile'},{width:768,height:1024,name:'tablet'},{width:1366,height:900,name:'desktop'}]) {
      await page.setViewportSize({width:viewport.width,height:viewport.height});
      await page.goto(base+'/profile/');
      await page.waitForSelector('#profile-form');
      const layout=await page.evaluate(()=>({
        width:window.innerWidth,
        documentWidth:document.documentElement.scrollWidth,
        gridColumns:getComputedStyle(document.querySelector('.account-layout')).gridTemplateColumns,
        logoutVisible:!!document.querySelector('#logout-btn') && getComputedStyle(document.querySelector('#logout-btn')).display!=='none',
        globalLogoutVisible:!!document.querySelector('#logout-all-devices-btn') && getComputedStyle(document.querySelector('#logout-all-devices-btn')).display!=='none',
        avatarVisible:!!document.querySelector('#avatar-preview') && document.querySelector('#avatar-preview').getBoundingClientRect().width>0
      }));
      assert.ok(layout.documentWidth<=layout.width,viewport.name+' profile has horizontal overflow: '+JSON.stringify(layout));
      assert.ok(layout.logoutVisible && layout.globalLogoutVisible,viewport.name+' logout actions must remain available');
      assert.ok(layout.avatarVisible,viewport.name+' avatar must remain visible');
      const columnCount=layout.gridColumns.trim().split(/\s+/).length;
      if(viewport.width<=820) assert.equal(columnCount,1,viewport.name+' profile panels should stack');
      else assert.equal(columnCount,2,viewport.name+' profile panels should use two columns');
    }
    await page.setViewportSize({width:1366,height:900});

    await page.goto(base+'/forgot-password/');
    await page.locator('#email').fill('student@example.test');
    await page.locator('#reset-request-submit').click();
    await page.waitForFunction(()=>document.querySelector('#account-notice')?.textContent.includes('recovery'));
    assert.equal(await page.evaluate(()=>window.__phase4Calls.at(-1)[0]),'resetPasswordForEmail');

    await page.goto(base+'/auth/callback/?code=mock-code&next=%2Fprofile%2F');
    await page.waitForURL('**/profile/');
    assert.equal(await page.evaluate(()=>window.__phase4Calls.at(-1)[0]),'exchangeCodeForSession');

    await page.evaluate(()=>{localStorage.removeItem('phase4-browser-session');});
    const verificationToken='a'.repeat(64);
    await page.goto(base+'/verify-college-email/?token='+verificationToken);
    await page.waitForURL('**/login/?next=%2Fverify-college-email%2F');
    assert.equal(new URL(page.url()).searchParams.get('next'),'/verify-college-email/');
    assert.equal(await page.evaluate(()=>location.href.includes('token=')),false);
    assert.equal(await page.evaluate(()=>sessionStorage.getItem('hapn-college-verification-token')),verificationToken);
    await page.locator('#email').fill('student@example.test');
    await page.locator('#password').fill('test-password-123');
    await page.locator('#login-submit').click();
    await page.waitForURL('**/verify-college-email/');
    await page.waitForFunction(()=>document.querySelector('#account-notice')?.textContent.includes('Your college email is verified'));
    assert.equal(await page.evaluate(()=>location.href.includes('token=')),false);
    assert.equal(await page.evaluate(()=>sessionStorage.getItem('hapn-college-verification-token')),null);
    const confirmCall=await page.evaluate(()=>window.__phase4Calls.filter(call=>call[0]==='invoke').at(-1));
    assert.equal(confirmCall[1],'college-verification');
    assert.equal(confirmCall[2],'confirm');
    assert.equal(confirmCall[3].token,verificationToken);

    // Expired/replayed token errors are shown and the unusable token is cleared.
    await page.evaluate(()=>{sessionStorage.setItem('hapn-college-verification-token','d'.repeat(64));localStorage.setItem('phase4-invoke-mode','expired');});
    await page.goto(base+'/verify-college-email/');
    await page.waitForFunction(()=>document.querySelector('#account-notice')?.textContent.includes('expired'));
    assert.equal(await page.evaluate(()=>sessionStorage.getItem('hapn-college-verification-token')),null);
    await page.evaluate(()=>{localStorage.setItem('phase4-invoke-mode','success');});

    await page.evaluate(()=>{localStorage.removeItem('phase4-browser-session');sessionStorage.setItem('hapn-college-verification-token','b'.repeat(64));});
    await page.goto(base+'/login/?next=%2Fverify-college-email%2F');
    await page.locator('#google-login').click();
    await page.waitForFunction(()=>window.__phase4Calls.some(call=>call[0]==='signInWithOAuth'));
    await page.goto(base+'/auth/callback/?code=mock-google-code&next=%2Fverify-college-email%2F');
    await page.waitForURL('**/verify-college-email/');
    await page.waitForFunction(()=>document.querySelector('#account-notice')?.textContent.includes('Your college email is verified'));
    assert.equal(await page.evaluate(()=>sessionStorage.getItem('hapn-college-verification-token')),null);
    assert.equal(await page.evaluate(()=>location.href.includes('token=')),false);

    await page.evaluate(()=>sessionStorage.setItem('hapn-college-verification-token','c'.repeat(64)));
    await page.evaluate(()=>sb.auth.signOut());
    assert.equal(await page.evaluate(()=>sessionStorage.getItem('hapn-college-verification-token')),null);

    await page.goto(base+'/profile/');
    await page.waitForURL('**/login/?next=*');
    assert.match(page.url(),/login\/\?next=/);

    // Role isolation: the same shared Supabase Auth identity system must
    // route each database role to its own authenticated destination after password login.
    for (const scenario of [
      {role:'college_admin', expected:'/admin/dashboard.html'},
      {role:'super_admin', expected:'/admin/super-admin.html'}
    ]) {
      const rolePage=await browser.newPage();
      await rolePage.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.118.0',route=>route.fulfill({status:200,contentType:'application/javascript',body:mockSupabase}));
      await rolePage.addInitScript(role=>localStorage.setItem('phase4-browser-role',role),scenario.role);
      await rolePage.goto(base+'/login/');
      await rolePage.locator('#email').fill(scenario.role+'@example.test');
      await rolePage.locator('#password').fill('test-password-123');
      await rolePage.locator('#login-submit').click();
      try {
        await rolePage.waitForURL(url=>url.pathname===scenario.expected,{timeout:10000});
      } catch(error) {
        const diagnostic=await rolePage.evaluate(()=>({
          href:location.href,
          notice:document.querySelector('#account-notice')?.textContent||'',
          profileLookups:window.__phase4ProfileLookups||[],
          authCalls:window.__phase4Calls.filter(call=>call[0]==='signInWithPassword')
        }));
        throw new Error(scenario.role+' role redirect failed: '+JSON.stringify(diagnostic)+'; '+error.message);
      }
      assert.equal(new URL(rolePage.url()).pathname,scenario.expected,
        scenario.role+' must not enter the Student Profile');
      await rolePage.close();
    }

    // Even a manually opened Student Profile must redirect active admins
    // to their own authenticated destination before the profile shell appears.
    for (const scenario of [
      {role:'college_admin', expected:'/admin/login.html'},
      {role:'super_admin', expected:'/admin/super-admin-login.html'}
    ]) {
      const rolePage=await browser.newPage();
      await rolePage.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.118.0',route=>route.fulfill({status:200,contentType:'application/javascript',body:mockSupabase}));
      await rolePage.addInitScript(role=>{
        localStorage.setItem('phase4-browser-role',role);
        localStorage.setItem('phase4-browser-session',JSON.stringify({
          user:{id:'phase4-browser-'+role,email:role+'@example.test',user_metadata:{full_name:'Browser Admin'}}
        }));
      },scenario.role);
      await rolePage.goto(base+'/profile/');
      await rolePage.waitForURL('**'+scenario.expected);
      assert.equal(new URL(rolePage.url()).pathname,scenario.expected);
      await rolePage.close();
    }

    console.log('Phase 34 student browser integration passed: profile email request payload, manual fallback, signup/login/recovery/callback, signed-out email confirmation continuity, success/error token handling, and token-safe redirects.');
  } finally {
    await browser.close();
    server.close();
  }
}
run().catch(error=>{console.error(error);process.exitCode=1;server.close();});
