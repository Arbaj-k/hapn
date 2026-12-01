'use strict';
const assert = require('node:assert/strict');
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const root = path.join(__dirname, '..');
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.svg':'image/svg+xml' };
const server = http.createServer((req,res) => {
  const pathname = decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
  const file = pathname.endsWith('/') ? path.join(root,pathname,'index.html') : path.join(root,pathname);
  if (!file.startsWith(root + path.sep)) { res.writeHead(403).end(); return; }
  fs.readFile(file,(error,body) => {
    if (error) { res.writeHead(404).end('Not found'); return; }
    res.writeHead(200,{'content-type':mime[path.extname(file)] || 'application/octet-stream'}).end(body);
  });
});

const supabaseMock = (signedIn, failSubmit = false) => `
(() => {
  const calls = [];
  const user = ${JSON.stringify(signedIn ? {id:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',email:'student@example.test',user_metadata:{full_name:'Browser Student'}} : null)};
  const ok = data => ({data,error:null});
  const auth = {
    onAuthStateChange: () => ({data:{subscription:{unsubscribe(){}}}}),
    getUser: async () => ok({user})
  };
  const from = table => {
    const query = {
      select(){return query;},
      eq(){return query;},
      order: async () => ok([{id:'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',name:'Browser College'}]),
      maybeSingle: async () => {
        if (table === 'campus_members') return ok(user ? {full_name:'Browser Student',email:user.email,college_id:'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'} : null);
        if (table === 'profiles') return ok(null);
        if (table === 'campus_member_private') return ok({whatsapp_phone:'+919999999999'});
        return ok(null);
      }
    };
    return query;
  };
  const client = {
    auth, from,
    functions: { invoke: async (name,args) => {
      calls.push({name,args});
      window.__inboxCalls = calls;
      return ${failSubmit && calls.length === 1 ? "{data:null,error:{message:'Submission temporarily unavailable'}}" : "ok({success:true,id:'cccccccc-cccc-4ccc-8ccc-cccccccccccc'})"};
    }}
  };
  window.supabase = {createClient: () => client};
  window.__inboxCalls = calls;
})();
`;

async function run() {
  await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
  const browser = await chromium.launch({headless:true});
  const base = 'http://127.0.0.1:' + server.address().port;
  try {
    for (const [signedIn,failSubmit] of [[false,false],[true,false],[false,true]]) {
      const page = await browser.newPage({viewport:{width:390,height:844}});
      const pageErrors = [];
      page.on('pageerror',error=>pageErrors.push(error.message));
      await page.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.118.0',route=>route.fulfill({
        status:200,contentType:'application/javascript',body:supabaseMock(signedIn,failSubmit)
      }));
      await page.route('**/js/config.js',route=>route.fulfill({
        status:200,contentType:'application/javascript',
        body:'window.CE_CONFIG={SUPABASE_URL:"https://example.supabase.co",SUPABASE_ANON_KEY:"test-anon-key"};'
      }));
      await page.route('**/turnstile/v0/api.js*',route=>route.fulfill({
        status:200,contentType:'application/javascript',
        body:`window.turnstile={render:(target,opts)=>{window.__turnstileOpts=opts;return 'test-widget';},reset:()=>{}};`
      }));
      await page.goto(base+'/send-message/',{waitUntil:'domcontentloaded'});
      await page.locator('#college option[value="bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"]').waitFor({state:'attached'});
      await page.waitForFunction(()=>typeof window.__turnstileOpts?.callback==='function');
      assert.equal(await page.locator('#send-button').isDisabled(),true,'Submit stays disabled until Turnstile succeeds');
      await page.evaluate(()=>window.__turnstileOpts.callback('test-turnstile-token'));
      assert.equal(await page.locator('#send-button').isDisabled(),false);
      await page.evaluate(()=>window.__turnstileOpts['expired-callback']());
      assert.equal(await page.locator('#send-button').isDisabled(),true,'Expired Turnstile token must disable submission');
      await page.evaluate(()=>window.__turnstileOpts.callback('fresh-turnstile-token'));
      assert.equal(await page.locator('#send-button').isDisabled(),false);
      if (signedIn) {
        await page.waitForFunction(()=>document.querySelector('#first-name').value==='Browser');
        assert.equal(await page.locator('#last-name').inputValue(),'Student');
        assert.equal(await page.locator('#phone').inputValue(),'+919999999999');
      } else {
        await page.locator('#first-name').fill('Guest');
        await page.locator('#last-name').fill('Sender');
        await page.locator('#email').fill('GUEST@EXAMPLE.TEST');
      }
      await page.locator('#college').selectOption('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
      await page.locator('#message').fill('Please help me with my Hapn account.');
      await page.locator('#send-button').click();
      if (failSubmit) {
        await page.getByText('Submission temporarily unavailable').waitFor();
        assert.equal(await page.locator('#send-button').isDisabled(),true,'Failed submission must require a fresh challenge');
        await page.evaluate(()=>window.__turnstileOpts.callback('retry-turnstile-token'));
        await page.locator('#send-button').click();
        await page.getByText('Your message has been sent. Thank you for contacting Hapn.').waitFor();
      } else {
        await page.getByText('Your message has been sent. Thank you for contacting Hapn.').waitFor();
      }
      const call = await page.evaluate(()=>window.__inboxCalls[0]);
      assert.equal(call.name,'submit-hapn-inbox');
      assert.equal(call.args.body.turnstile_token,'fresh-turnstile-token');
      if (failSubmit) {
        const retryCall = await page.evaluate(()=>window.__inboxCalls[1]);
        assert.equal(retryCall.args.body.turnstile_token,'retry-turnstile-token');
        assert.equal((await page.evaluate(()=>window.__inboxCalls)).length,2);
      }
      assert.equal(call.args.body.p_college_id,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
      assert.equal(call.args.body.p_email,signedIn?'student@example.test':'GUEST@EXAMPLE.TEST');
      assert.equal(Object.hasOwn(call.args.body,'p_user_id'),false,'Client must never submit a trusted user id');
      assert.deepEqual(pageErrors,[]);
      await page.close();
    }
    console.log('Phase 59 inbox browser E2E passed (guest, authenticated, Turnstile expiry, and failed-submit recovery).');
  } finally {
    await browser.close();
    server.close();
  }
}
run().catch(error=>{console.error(error);process.exitCode=1;});
