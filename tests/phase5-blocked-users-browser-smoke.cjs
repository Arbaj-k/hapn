'use strict';
const http=require('node:http');
const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const {chromium}=require('playwright');

const root=process.cwd();
const mime={'.html':'text/html','.js':'text/javascript','.css':'text/css'};
const server=http.createServer((req,res)=>{
 const pathname=decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
 const requested=path.resolve(root,'.'+pathname);
 const file=pathname.endsWith('/')?path.join(requested,'index.html'):requested;
 if(pathname==='/js/config.js'){res.writeHead(200,{'Content-Type':'text/javascript'}).end("window.CE_CONFIG={SUPABASE_URL:'https://test.supabase.co',SUPABASE_ANON_KEY:'test-anon-key'};");return;}
 if(!file.startsWith(root+path.sep)){res.writeHead(403).end();return;}
 fs.readFile(file,(err,body)=>{if(err){res.writeHead(404).end('not found');return;}res.writeHead(200,{'Content-Type':mime[path.extname(file)]||'application/octet-stream'}).end(body);});
});
const mock=String.raw`(() => {
 let blocked=[{blocked_id:'blocked-user-1',blocked_nickname:'QuietPanda'}];
 window.__blockCalls=[];
 const makeClient=(anonymous)=>({
  auth:{getSession:async()=>({data:{session:{user:{id:anonymous?'legacy-anonymous-user':'student-user-1',is_anonymous:anonymous}}},error:null})},
  rpc:async name=>name==='is_my_college_feature_enabled'?{data:true,error:null}:name==='get_or_create_chat_nickname'?{data:'BrightFox21',error:null}:{data:null,error:null},
  from:table=>{
   let action='select';
   const q={
    select(){action='select';return q;},
    delete(){action='delete';return q;},
    eq(){return q;},
    order(){return Promise.resolve({data:blocked.slice(),error:null});},
    then(resolve){return Promise.resolve(action==='select'?{data:blocked.slice(),error:null}:{data:null,error:null}).then(resolve);}
   };
   if(table!=='chat_user_blocks')throw new Error('Unexpected table '+table);
   const originalThen=q.then;
   q.then=resolve=>{
    if(action==='delete'){
     const id='blocked-user-1';blocked=blocked.filter(x=>x.blocked_id!==id);window.__blockCalls.push('delete');
     return Promise.resolve({data:null,error:null}).then(resolve);
    }
    return originalThen(resolve);
   };
   return q;
  },
  channel:()=>({on(){return this;},subscribe(){return this;},unsubscribe(){return this;}})
 });
 const primary=makeClient(false);
 const legacy=makeClient(true);
 window.supabase={createClient:(url,key,options)=>options?.auth?.storageKey==='hapn-chat-preview-auth-v1'?legacy:primary};
})();`
async function run(){
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 const browser=await chromium.launch({headless:true});
 try{
  const page=await browser.newPage();
  await page.route('https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.118.0',route=>route.fulfill({status:200,contentType:'application/javascript',body:mock}));
  await page.goto('http://127.0.0.1:'+server.address().port+'/chat/room/?room=campus');
  await page.waitForFunction(()=>document.querySelector('.status')?.textContent==='Ready to match',null,{timeout:10000});
  await page.locator('#manageBlocks').click();
  await page.locator('#blockedUsersDialog[open]').waitFor();
  assert.equal(await page.locator('#blockedUsersList').innerText(),'QuietPanda\nUnblock');
  await page.getByRole('button',{name:'Unblock QuietPanda'}).click();
  await page.waitForFunction(()=>document.querySelector('#blockedUsersEmpty')?.hidden===false);
  assert.deepEqual(await page.evaluate(()=>window.__blockCalls),['delete']);
  assert.match(await page.locator('#blockedUsersEmpty').innerText(),/have not blocked anyone/i);
  await page.locator('#closeBlockedUsers').click();
  await page.waitForFunction(()=>!document.querySelector('#blockedUsersDialog').open);
  console.log('Phase 5 Chromium blocked-user dialog test passed: open, list, unblock, empty state and close.');
 }finally{await browser.close();server.close();}
}
run().catch(error=>{console.error(error);process.exitCode=1;server.close();});
