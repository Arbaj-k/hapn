'use strict';
const assert = require('node:assert/strict');
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const root = process.cwd();
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.svg':'image/svg+xml' };
const rows = {
  clubs: [],
  club_memberships: [
    { id:'membership-1', user_id:'student-12345678', status:'pending', club_role:'member', created_at:'2026-11-30T10:00:00Z', club_id:'club-1' }
  ]
};
const server = http.createServer((req,res)=>{
  const pathname=decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
  let file=path.resolve(root,'.'+pathname);
  if(!file.startsWith(root+path.sep)){res.writeHead(403).end();return;}
  if(pathname.endsWith('/'))file=path.join(file,'index.html');
  fs.readFile(file,(err,body)=>{if(err){res.writeHead(404).end('not found');return;}res.writeHead(200,{'Content-Type':mime[path.extname(file)]||'application/octet-stream'}).end(body);});
});
const supabaseMock = [
  '(() => {',
  'const rows=window.__phase7Rows;',
  'function query(table){let filters=[],operation="select",payload=null;',
  'const q={select(){return q;},order(){return q;},eq(k,v){filters.push(row=>row[k]===v);return q;},',
  'insert(v){operation="insert";payload=v;return q;},update(v){operation="update";payload=v;return q;},delete(){operation="delete";return q;},',
  'then(resolve,reject){try{const list=rows[table]||[];let result;',
  'if(operation==="insert"){const values=Array.isArray(payload)?payload:[payload];values.forEach(v=>list.push({...v,id:v.id||table+"-"+(list.length+1)}));result={data:values,error:null};}',
  'else if(operation==="update"){const matched=list.filter(row=>filters.every(test=>test(row)));matched.forEach(row=>Object.assign(row,payload));result={data:matched,error:null};}',
  'else if(operation==="delete"){const matched=list.filter(row=>filters.every(test=>test(row)));rows[table]=list.filter(row=>!filters.every(test=>test(row)));result={data:matched,error:null};}',
  'else{const matched=list.filter(row=>filters.every(test=>test(row))).map(row=>table==="club_memberships"?{...row,clubs:{name:"Robotics Club"}}:{...row});result={data:matched,error:null};}',
  'return Promise.resolve(result).then(resolve,reject);}catch(error){return Promise.reject(error).then(resolve,reject);}}};return q;}',
  "window.sb={from:query,auth:{getUser:async()=>({data:{user:{id:'admin-1',email:'admin@example.test'}},error:null}),mfa:{getAuthenticatorAssuranceLevel:async()=>({data:{currentLevel:'aal2'},error:null})}},rpc:async(name)=>({data:name==='current_college_id'?'college-1':name==='list_college_staff_management'?{staff:[],invitations:[]}:name==='current_college_staff_clubs_context'?{college_id:'college-1',permission:'clubs_manage'}:null,error:null}),functions:{invoke:async()=>({data:{sent:true},error:null})}};",
  '})();'
].join('\n');
const commonStub = 'window.CE = window.CE || {};';
const authStub = "window.CE.currentProfile={role:'college_admin',college_id:'college-1'};window.CE.auth={getProfile:async()=>({role:'college_admin',is_active:true,college_id:'college-1'}),requireAdmin:async()=>({id:'admin-1',email:'admin@example.test'})};";
const staffAuthStub = "window.CE.currentProfile={role:'student',college_id:'college-1'};window.CE.auth={getProfile:async()=>({role:'student',is_active:true,college_id:'college-1'}),requireAdmin:async()=>null};";
async function run(){
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const base='http://127.0.0.1:'+server.address().port;
  const browser=await chromium.launch({headless:true});
  try{
    const page=await browser.newPage();
    await page.addInitScript({content:'window.__phase7Rows='+JSON.stringify(rows)+';'});
    await page.route('https://cdn.jsdelivr.net/**',route=>route.fulfill({status:200,contentType:'application/javascript',body:''}));
    await page.route('**/js/config.js',route=>route.fulfill({status:200,contentType:'application/javascript',body:'window.CE_CONFIG={};'}));
    await page.route('**/js/supabase.js*',route=>route.fulfill({status:200,contentType:'application/javascript',body:supabaseMock}));
    await page.route('**/js/common.js',route=>route.fulfill({status:200,contentType:'application/javascript',body:commonStub}));
    await page.route('**/js/auth.js*',route=>route.fulfill({status:200,contentType:'application/javascript',body:authStub}));
    await page.goto(base+'/admin/clubs.html');
    await page.waitForFunction(()=>document.querySelector('#admin-content')?.hidden===false);
    await page.getByRole('heading',{name:'College staff access'}).waitFor();
    await page.locator('#staff-invite-email').fill('staff@example.test');
    await page.locator('#staff-invite-submit').click();
    await page.getByText(/Invitation sent/).waitFor();
    await page.locator('#club-name').fill('Robotics Club');
    await page.locator('#club-slug').fill('robotics-club');
    await page.locator('#club-category').fill('Technology');
    await page.locator('#club-description').fill('Build, learn and compete together.');
    await page.locator('#club-form button[type="submit"]').click();
    await page.getByText('Club created.').waitFor();
    await page.locator('#clubs-list').getByText('Robotics Club').waitFor();
    await page.locator('#club-memberships-list').getByText('student-…').waitFor();
    await page.locator('#club-memberships-list').getByRole('button',{name:'Approve'}).click();
    await page.getByText('Membership updated.').waitFor();
    await page.locator('#club-memberships-list').getByText('active').waitFor();
    const staffPage = await browser.newPage();
    const staffRows = {...rows, clubs:[{id:'club-1',college_id:'college-1',name:'Robotics Club',slug:'robotics-club',description:'Build and learn.',category:'Technology',status:'pending',created_by:'admin-1'}]};
    await staffPage.addInitScript({content:'window.__phase7Rows='+JSON.stringify(staffRows)+';'});
    await staffPage.route('https://cdn.jsdelivr.net/**',route=>route.fulfill({status:200,contentType:'application/javascript',body:''}));
    await staffPage.route('**/js/config.js',route=>route.fulfill({status:200,contentType:'application/javascript',body:'window.CE_CONFIG={};'}));
    await staffPage.route('**/js/supabase.js*',route=>route.fulfill({status:200,contentType:'application/javascript',body:supabaseMock}));
    await staffPage.route('**/js/common.js',route=>route.fulfill({status:200,contentType:'application/javascript',body:commonStub}));
    await staffPage.route('**/js/auth.js*',route=>route.fulfill({status:200,contentType:'application/javascript',body:staffAuthStub}));
    await staffPage.goto(base+'/admin/clubs.html');
    await staffPage.waitForFunction(()=>document.querySelector('#admin-content')?.hidden===false);
    assert.equal(await staffPage.locator('#staff-management').isHidden(),true);
    await staffPage.locator('#clubs-list').getByText('Robotics Club').waitFor();
    const studentPage = await browser.newPage();
    const studentRows = { clubs:[{id:'club-1',college_id:'college-1',name:'Robotics Club',slug:'robotics',description:'Build and learn together.',category:'Technology',logo_url:null,status:'approved'}], club_memberships:[], profiles:[{user_id:'student-1',role:'student',is_active:true,college_id:'college-1',college_email_verified:true}] };
    const studentMock = `(() => {
      const rows=${JSON.stringify(studentRows)};
      function client(){
        function from(table){let filters=[],operation='select',payload=null,single=false;
          const q={select(){return q;},eq(k,v){filters.push(row=>row[k]===v);return q;},order(){return q;},maybeSingle(){single=true;return q;},insert(v){operation='insert';payload=v;return q;},
            then(resolve,reject){try{const list=rows[table]||[];let data;
              if(operation==='insert'){const values=Array.isArray(payload)?payload:[payload];values.forEach(v=>list.push({...v,id:'membership-'+(list.length+1)}));data=values;}
              else data=list.filter(row=>filters.every(test=>test(row)));
              return Promise.resolve({data:single?(data[0]||null):data,error:null}).then(resolve,reject);
            }catch(error){return Promise.reject(error).then(resolve,reject);}}
          };return q;
        }
        return {from,auth:{getUser:async()=>({data:{user:{id:'student-1',email:'student@example.test'}},error:null})}};
      }
      window.sb=client();window.sbPublic=client();window.__studentRows=rows;
    })();`;
    await studentPage.route('https://cdn.jsdelivr.net/**',route=>route.fulfill({status:200,contentType:'application/javascript',body:''}));
    await studentPage.route('**/js/config.js',route=>route.fulfill({status:200,contentType:'application/javascript',body:'window.CE_CONFIG={};'}));
    await studentPage.route('**/js/supabase.js*',route=>route.fulfill({status:200,contentType:'application/javascript',body:studentMock}));
    await studentPage.route('**/js/common.js',route=>route.fulfill({status:200,contentType:'application/javascript',body:commonStub}));
    await studentPage.route('**/js/college-selection.js*',route=>route.fulfill({status:200,contentType:'application/javascript',body:"window.HapnCollegeSelection={ready:Promise.resolve(),get:()=> 'college-1',getName:()=> 'College One',set:()=>true};"}));
    await studentPage.goto(base+'/clubs/');
    await studentPage.getByRole('heading',{name:'Robotics Club'}).waitFor();
    await studentPage.getByRole('button',{name:'Request to join'}).click();
    await studentPage.getByText(/Request sent/).waitFor();
    assert.equal(await studentPage.evaluate(()=>window.__studentRows.club_memberships.length),1);
    assert.equal(await studentPage.evaluate(()=>window.__studentRows.club_memberships[0].user_id),'student-1');
    console.log('Phase 7 Chromium smoke passed: College Admin, delegated staff and student Clubs discovery/join request flows.');
  } finally { await browser.close(); server.close(); }
}
run().catch(error=>{console.error(error);process.exitCode=1;server.close();});
