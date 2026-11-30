'use strict';
const assert=require('node:assert/strict');
const http=require('node:http');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require('playwright');
const root=path.join(__dirname,'..');
const mime={'.html':'text/html','.js':'text/javascript','.css':'text/css','.svg':'image/svg+xml','.png':'image/png'};
const server=http.createServer((req,res)=>{
  const pathname=new URL(req.url,'http://localhost').pathname;
  const file=pathname.endsWith('/')?path.join(root,pathname,'index.html'):path.join(root,pathname);
  if(!file.startsWith(root)){res.writeHead(403).end();return;}
  fs.readFile(file,(error,body)=>{
    if(error){res.writeHead(404).end('Not found');return;}
    res.writeHead(200,{'content-type':mime[path.extname(file)]||'application/octet-stream'});res.end(body);
  });
});
(async()=>{
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const browser=await chromium.launch({headless:true});
  try{
    const page=await browser.newPage({viewport:{width:390,height:844}});
    let status='registered';
    const registration={"registration_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","event_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","registration_status":"registered","registered_at":"2026-11-30T10:00:00Z","cancelled_at":null,"event_title":"Hapn Campus Hackathon","event_date":"2099-12-01","event_time":"10:00:00","event_end_date":null,"event_end_time":null,"event_venue":"Main Auditorium","event_poster_url":null,"event_category":"Technical"};
    await page.route('**/js/config.js',route=>route.fulfill({status:200,contentType:'text/javascript',body:'window.CE_CONFIG={SUPABASE_URL:"https://example.supabase.co",SUPABASE_ANON_KEY:"test"};'}));
    await page.route('**/js/supabase.js',route=>route.fulfill({status:200,contentType:'text/javascript',body:`
      let status='registered';
      const registration={"registration_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","event_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","registration_status":"registered","registered_at":"2026-11-30T10:00:00Z","cancelled_at":null,"event_title":"Hapn Campus Hackathon","event_date":"2099-12-01","event_time":"10:00:00","event_end_date":null,"event_end_time":null,"event_venue":"Main Auditorium","event_poster_url":null,"event_category":"Technical"};
      window.CE=window.CE||{};
      window.CE.esc=function(v){return String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));};
      window.sb={auth:{getUser:async()=>({data:{user:{id:'11111111-1111-4111-8111-111111111111'}},error:null}),signOut:async()=>({})},
        rpc:async(name)=>{if(name==='my_event_registrations'){return {data:[{...registration,registration_status:status,cancelled_at:status==='cancelled'?'2026-11-30T11:00:00Z':null}],error:null};}
        if(name==='cancel_event_registration'){status='cancelled';return {data:true,error:null};}return {data:null,error:{message:'Unexpected RPC'}};}};
    `}));
    await page.route('**/js/common.js',route=>route.fulfill({status:200,contentType:'text/javascript',body:'window.CE=window.CE||{};'}));
    await page.route('**/supabase-js@*',route=>route.fulfill({status:200,contentType:'text/javascript',body:''}));
    page.on('dialog',dialog=>dialog.accept());
    const errors=[];const consoleMessages=[];const failedRequests=[];page.on('pageerror',error=>errors.push(error.message));page.on('console',message=>consoleMessages.push(message.type()+': '+message.text()));page.on('requestfailed',request=>failedRequests.push(request.url()+': '+request.failure()?.errorText));
    await page.goto('http://127.0.0.1:'+server.address().port+'/my-registrations/',{waitUntil:'networkidle'});
    await page.getByRole('heading',{name:'My Registrations'}).waitFor();
    await page.waitForTimeout(500);
    const initialText=await page.locator('#registrations-list').innerText();
    if(!initialText.includes('Hapn Campus Hackathon')) throw new Error('Registration did not render. Text: '+initialText+' Page errors: '+errors.join(' | ')+' Console: '+consoleMessages.join(' | ')+' Failed requests: '+failedRequests.join(' | '));
    await page.getByRole('button',{name:'Cancel registration'}).click();
    await page.getByText('Cancelled',{exact:true}).waitFor();
    assert.equal(await page.getByRole('button',{name:'Cancel registration'}).count(),0);
    assert.deepEqual(errors,[]);
    console.log('Phase 8 My Registrations browser smoke passed.');
  }finally{await browser.close();server.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
