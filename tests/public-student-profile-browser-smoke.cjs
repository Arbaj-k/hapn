'use strict';
const http=require('node:http');
const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {chromium}=require('playwright');

const root=process.cwd();
const mime={'.html':'text/html','.js':'text/javascript','.css':'text/css','.svg':'image/svg+xml'};
const server=http.createServer((req,res)=>{
 const pathname=decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
 const requested=path.resolve(root,'.'+pathname);
 const file=pathname.endsWith('/')?path.join(requested,'index.html'):requested;
 if(pathname==='/js/config.js'){res.writeHead(200,{'Content-Type':'text/javascript'}).end("window.CE_CONFIG={SUPABASE_URL:'https://test.supabase.co',SUPABASE_ANON_KEY:'test-anon-key'};");return;}
 if(!file.startsWith(root+path.sep)){res.writeHead(403).end();return;}
 fs.readFile(file,(err,body)=>{if(err){res.writeHead(404).end('not found');return;}res.writeHead(200,{'Content-Type':mime[path.extname(file)]||'application/octet-stream'}).end(body);});
});
const mock=String.raw`(() => {
 window.__profileQueries=[];
 const client={
  auth:{getSession:async()=>({data:{session:null},error:null})},
  from(table){
   let columns='',field='',value='';
   const q={
    select(v){columns=v;return q;},
    eq(k,v){field=k;value=v;return q;},
    maybeSingle:async()=>{
     window.__profileQueries.push({table,columns,field,value});
     if(table==='public_profiles'&&field==='id')return {data:value==='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'?{
      id:value,full_name:'Aarav Student',avatar_url:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/avatar.jpg',
      college_id:'college-1',department:'Computer Science',bio:'Campus volunteer.',verified_campus_badge:true
     }:null,error:null};
     if(table==='colleges')return {data:{name:'Hapn Test College'},error:null};
     throw new Error('Unexpected public profile table '+table);
    }
   };
   return q;
  },
  storage:{from:()=>({getPublicUrl:path=>{window.__avatarPath=path;return {data:{publicUrl:'data:image/gif;base64,R0lGODlhAQABAAD/ACwAAAAAAQABAAACADs='}};}})}
 };
 window.supabase={createClient:()=>client};
})();`;
async function run(){
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 const browser=await chromium.launch({headless:true});
 try{
  const page=await browser.newPage();
  await page.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.118.0',route=>route.fulfill({status:200,contentType:'application/javascript',body:mock}));
  await page.goto('http://127.0.0.1:'+server.address().port+'/student/?id=aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
  await page.waitForFunction(()=>!document.querySelector('#profile-card')?.classList.contains('hidden'));
  assert.equal(await page.locator('#name').innerText(),'Aarav Student');
  assert.equal(await page.locator('#college').innerText(),'Hapn Test College');
  assert.equal(await page.locator('#department').innerText(),'Computer Science');
  assert.equal(await page.locator('#bio').innerText(),'Campus volunteer.');
  assert.equal(await page.locator('#verified').isVisible(),true);
  assert.equal(await page.evaluate(()=>window.__avatarPath),'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/avatar.jpg');
  assert.match(await page.locator('#avatar img').getAttribute('src'),/^data:image\/gif;base64,/);
  const queries=await page.evaluate(()=>window.__profileQueries);
  assert.deepEqual(queries[0].columns,'id,full_name,avatar_url,college_id,department,bio,verified_campus_badge');
  assert.doesNotMatch(await page.locator('body').innerText(),/student@example|@college|phone|roll number/i);
  await page.goto('http://127.0.0.1:'+server.address().port+'/student/?id=not-a-uuid');
  await page.waitForFunction(()=>!document.querySelector('#not-found')?.classList.contains('hidden'));
  console.log('Public student profile browser smoke passed: guest view, avatar, badge, public fields only, and invalid ID handling.');
 }finally{await browser.close();server.close();}
}
run().catch(error=>{console.error(error);process.exitCode=1;server.close();});
