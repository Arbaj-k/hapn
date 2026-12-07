'use strict';
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const root = process.cwd();
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.svg':'image/svg+xml', '.png':'image/png' };
const server = http.createServer((req,res) => {
  const pathname = decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
  if (pathname === '/js/config.js') {
    res.writeHead(200,{'Content-Type':'text/javascript'}).end("window.CE_CONFIG={SUPABASE_URL:'https://guest-test.supabase.co',SUPABASE_ANON_KEY:'guest-test-key'};");
    return;
  }
  if (pathname === '/js/supabase.js') {
    res.writeHead(200,{'Content-Type':'text/javascript'}).end(`
      (() => {
        const calls=[];
        const user={id:'guest-browser-user',is_anonymous:true,app_metadata:{provider:'anonymous'}};
        const auth={
          getSession:async()=>({data:{session:null},error:null}),
          signInAnonymously:async()=>{calls.push('signInAnonymously');return {data:{user,session:{user}},error:null};}
        };
        const client={
          auth,
          rpc:async(name,args)=>{
            calls.push({name,args});
            if(name==='get_active_anon_chat_colleges')return {data:[
              {college_id:'10000000-0000-4000-8000-000000000001',college_name:'VGU College'},
              {college_id:'10000000-0000-4000-8000-000000000002',college_name:'Other College'}
            ],error:null};
            if(name==='get_my_anon_chat_guest_session')return {data:[],error:null};
            if(name==='initialize_anon_chat_guest')return {data:[{college_id:args.p_college_id,college_name:args.p_college_id.endsWith('1')?'VGU College':'Other College',nickname:'BrightFox21',expires_at:new Date(Date.now()+43200000).toISOString()}],error:null};
            if(name==='is_my_college_feature_enabled')return {data:true,error:null};
            if(name==='get_or_create_chat_nickname')return {data:'BrightFox21',error:null};
            return {data:null,error:null};
          },
          from:()=>({select(){return this;},eq:async()=>({data:[],error:null})}),
          channel:()=>({on(){return this;},subscribe(){return this;}}),
          removeChannel:async()=>({})
        };
        window.sb=client;
        window.__guestCalls=calls;
      })();
    `);
    return;
  }
  if (pathname.startsWith('https://')) { res.writeHead(204).end(); return; }
  const requested = path.resolve(root,'.'+pathname);
  const file = pathname.endsWith('/') ? path.join(requested,'index.html') : requested;
  if (!file.startsWith(root + path.sep)) { res.writeHead(403).end(); return; }
  fs.readFile(file,(err,body) => {
    if (err) { res.writeHead(404).end('not found'); return; }
    res.writeHead(200,{'Content-Type':mime[path.extname(file)] || 'application/octet-stream'}).end(body);
  });
});

async function run(){
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const browser=await chromium.launch({headless:true});
  try{
    const page=await browser.newPage();
    await page.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.118.0',route=>route.fulfill({status:200,contentType:'application/javascript',body:'window.supabase={createClient:()=>window.sb};'}));
    await page.goto('http://127.0.0.1:'+server.address().port+'/chat/room/?room=campus',{waitUntil:'domcontentloaded'});
    const dialog=page.getByRole('dialog');
    await dialog.waitFor({state:'visible',timeout:10000});
    const college=dialog.locator('#guestCollegeSelect');
    assert.equal(await college.inputValue(),'10000000-0000-4000-8000-000000000001','VGU must be the preselected default');
    assert.equal(await college.locator('option').count(),2,'all active colleges must be selectable');
    await college.selectOption('10000000-0000-4000-8000-000000000002');
    await dialog.getByRole('button',{name:'Continue to Anonymous Chat'}).click();
    await page.getByRole('button',{name:'Start Chatting'}).waitFor({state:'visible',timeout:10000});
    await page.waitForFunction(()=>document.querySelector('.status')?.textContent==='Ready to match');
    const calls=await page.evaluate(()=>window.__guestCalls);
    assert.ok(calls.includes('signInAnonymously'),'guest Auth must start without email/password');
    const init=calls.find(call=>call&&call.name==='initialize_anon_chat_guest');
    assert.equal(init?.args?.p_college_id,'10000000-0000-4000-8000-000000000002','selected college must be sent to server binding RPC');
    assert.ok(calls.some(call=>call&&call.name==='is_my_college_feature_enabled'),'feature toggle must be checked before chat opens');
    assert.ok(calls.some(call=>call&&call.name==='get_or_create_chat_nickname'),'server nickname must be loaded');
    console.log('Anonymous Chat guest browser E2E passed: anonymous sign-in, VGU default, alternate college selection, server binding, feature gate and nickname.');
  } finally {
    await browser.close();
    await new Promise(resolve=>server.close(resolve));
  }
}
run().catch(error=>{console.error(error);process.exitCode=1;});
