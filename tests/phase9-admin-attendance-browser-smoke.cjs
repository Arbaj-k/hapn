'use strict';
const assert=require('node:assert/strict');
const http=require('node:http');
const fs=require('node:fs');
const path=require('node:path');
const {chromium}=require('playwright');
const root=path.join(__dirname,'..');
const eventDate=new Date(Date.now()+86400000).toISOString().slice(0,10);
const sessionOpenedAt=new Date(Date.now()-60000).toISOString();
const qrExpiresAt=new Date(Date.now()+600000).toISOString();
const mime={'.html':'text/html','.js':'text/javascript','.css':'text/css','.svg':'image/svg+xml'};
const server=http.createServer((req,res)=>{
  const pathname=new URL(req.url,'http://localhost').pathname;
  const file=path.join(root,pathname.replace(/^\//,''));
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
    await page.route('**/@supabase/supabase-js@*',route=>route.fulfill({status:200,contentType:'text/javascript',body:''}));
    await page.route('**/qrcode@1.5.4/build/qrcode.min.js',route=>route.fulfill({status:200,contentType:'text/javascript',body:'window.QRCode={toCanvas:async()=>{}};'}));
    await page.route('**/js/config.js',route=>route.fulfill({status:200,contentType:'text/javascript',body:''}));
    await page.route('**/js/common.js*',route=>route.fulfill({status:200,contentType:'text/javascript',body:`
      window.CE={CATEGORIES:['Technical','Workshop','Hackathon','Cultural','Sports','Career','Other'],\n        currentProfile:{role:'college_admin',college_id:'cccccccc-cccc-4ccc-8ccc-cccccccccccc'},
        setupProblem:()=>'',
        auth:{requireAdmin:async()=>{document.getElementById('gate').hidden=true;document.getElementById('admin-content').hidden=false;return {id:'99999999-9999-4999-8999-999999999999'};}},
        esc:v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])),
        posterSrc:v=>v||'',toast:()=>{},showNotice:(el,msg)=>{el.textContent=msg;el.hidden=false;}};
    `}));
    await page.route('**/js/supabase.js',route=>route.fulfill({status:200,contentType:'text/javascript',body:`
      let sessionOpen=true;
      const event={id:'aaaaaaaa-0000-4000-8000-000000000001',title:'Hapn Campus Hackathon',
        date:'${eventDate}',time:'12:00',end_date:'${eventDate}',end_time:'18:00',
        venue:'Main Auditorium',organizer:'Hapn',category:'Technical',is_published:true,
        visibility_scope:'college',registration_mode:'internal',registration_capacity:100,
        internal_registration_deadline:'${eventDate}T12:00:00+05:30'};
      window.sb={
        auth:{getSession:async()=>({data:{session:{user:{id:'99999999-9999-4999-8999-999999999999'}}},error:null}),getUser:async()=>({data:{user:{id:'99999999-9999-4999-8999-999999999999'}},error:null})},
        from:(table)=>{window.__fromCalls=window.__fromCalls||[];window.__fromCalls.push(table);return {select:()=>({eq:()=>({maybeSingle:async()=>({data:table==='events'?event:null,error:null})})})};},
        rpc:async(name)=>{window.__rpcCalls=window.__rpcCalls||[];window.__rpcCalls.push(name);
          if(name==='college_event_registration_roster')return {data:[],error:null};
          if(name==='college_event_attendance_session_status')return {data:sessionOpen?[{session_id:'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',opened_at:'${sessionOpenedAt}'}]:[],error:null};
          if(name==='college_event_attendance_summary')return {data:[{registered_count:2,checked_in_count:1,pending_count:1,attendance_rate:50}],error:null};
          if(name==='college_event_attendance_roster')return {data:[{student_name:'Student One',department:'CS',registered_at:'${sessionOpenedAt}',checked_in_at:'${sessionOpenedAt}'}],error:null};
          if(name==='issue_event_attendance_qr')return {data:[{qr_token:'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',expires_at:'${qrExpiresAt}'}],error:null};
          if(name==='close_event_attendance'){sessionOpen=false;return {data:true,error:null};}
          if(name==='open_event_attendance'){sessionOpen=true;return {data:'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',error:null};}
          return {data:null,error:{message:'Unexpected RPC: '+name}};
        }
      };
    `}));
    await page.route('**/js/auth.js',route=>route.fulfill({status:200,contentType:'text/javascript',body:''}));
    const errors=[];const consoleMessages=[];page.on('pageerror',error=>errors.push(error.message));
    page.on('console',msg=>{if(msg.type()==='error'||msg.type()==='warning')consoleMessages.push(msg.type()+': '+msg.text());});
    await page.goto('http://127.0.0.1:'+server.address().port+'/admin/add-event.html?id=aaaaaaaa-0000-4000-8000-000000000001',{waitUntil:'networkidle'});
    try {\n      await page.getByText('Edit event',{exact:true}).waitFor({timeout:5000});\n      await page.waitForFunction(()=>document.getElementById('registration_mode')?.value==='internal',{timeout:5000});\n      await page.getByText('Attendance is open').waitFor({timeout:10000});\n    }
    catch (error) {
      const diagnostic=await page.evaluate(()=>({
        page:document.body.getAttribute('data-page'),
        status:document.getElementById('attendance-session-status')?.textContent,
        panelHidden:document.getElementById('attendance-panel')?.hidden,
        adminHidden:document.getElementById('admin-content')?.hidden,
        registrationMode:document.getElementById('registration_mode')?.value,
        category:Array.from(document.querySelectorAll('input[name=\"event-category\"]:checked')).map(el=>el.value),
        rpcCalls:window.__rpcCalls||[],fromCalls:window.__fromCalls||[]
      }));
      throw new Error('Attendance panel diagnostic: '+JSON.stringify({diagnostic,errors,consoleMessages})+'; original: '+error.message);
    }
    assert.equal(await page.locator('#attendance-qr-token').textContent(),'a'.repeat(64));
    assert.equal(await page.locator('#attendance-qr-wrap').isVisible(),true);
    assert.equal(await page.locator('#attendance-summary').innerText(),'1 checked in · 1 not yet checked in · 2 active registrations · 50% attendance');
    await page.getByRole('button',{name:'Close attendance'}).click();
    await page.getByRole('button',{name:'Start attendance'}).waitFor();
    assert.equal(await page.locator('#attendance-qr-wrap').isVisible(),false);
    await page.getByRole('button',{name:'Start attendance'}).click();
    await page.getByRole('button',{name:'Close attendance'}).waitFor();
    assert.equal(await page.locator('#attendance-qr-wrap').isVisible(),true);
    assert.deepEqual(errors,[]);
    console.log('Phase 9 College Admin QR attendance browser smoke passed.');
  }finally{await browser.close();server.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
