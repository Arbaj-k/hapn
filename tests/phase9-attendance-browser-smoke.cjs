'use strict';
const assert=require('node:assert/strict');
const http=require('node:http');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require('playwright');
const root=path.join(__dirname,'..');
const mime={'.html':'text/html','.js':'text/javascript','.css':'text/css','.svg':'image/svg+xml'};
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
    await page.route('**/supabase-js@*',route=>route.fulfill({status:200,contentType:'text/javascript',body:''}));
    await page.route('**/js/config.js',route=>route.fulfill({status:200,contentType:'text/javascript',body:''}));
    await page.route('**/js/supabase.js',route=>route.fulfill({status:200,contentType:'text/javascript',body:`
      window.sb={auth:{getUser:async()=>({data:{user:{id:'11111111-1111-4111-8111-111111111111'}},error:null})},
        rpc:async(name,args)=>name==='check_in_event_with_qr'
          ? {data:[{attendance_id:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',event_title:'Hapn Campus Hackathon',checked_in_at:'2026-11-30T10:30:00Z'}],error:null}
          : {data:null,error:{message:'Unexpected RPC'}}};
    `}));
    const errors=[];page.on('pageerror',error=>errors.push(error.message));
    await page.goto('http://127.0.0.1:'+server.address().port+'/attendance/',{waitUntil:'networkidle'});
    await page.getByText('Signed in. Your verified student registration will be checked securely.').waitFor();
    const token='a'.repeat(64);
    await page.getByLabel('QR code').fill(token);
    await page.getByRole('button',{name:'Confirm check-in'}).click();
    await page.getByRole('heading',{name:'Attendance confirmed'}).waitFor();
    await page.getByText('Hapn Campus Hackathon').waitFor();
    assert.equal(await page.locator('#qr-token').inputValue(),'');
    assert.deepEqual(errors,[]);
    console.log('Phase 9 student QR check-in browser smoke passed.');
  }finally{await browser.close();server.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
