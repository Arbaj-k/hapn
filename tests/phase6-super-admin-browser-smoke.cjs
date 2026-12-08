const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { chromium } = require('playwright');

const root = process.cwd();
const mime = { '.html':'text/html', '.js':'text/javascript', '.css':'text/css', '.svg':'image/svg+xml' };
const server = http.createServer((req,res)=>{
  const pathname=decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
  const file=path.resolve(root,'.'+pathname);
  if(!file.startsWith(root+path.sep)){res.writeHead(403).end();return;}
  fs.readFile(file,(err,body)=>{if(err){res.writeHead(404).end('not found');return;}res.writeHead(200,{'Content-Type':mime[path.extname(file)]||'application/octet-stream'}).end(body);});
});
function mockClient(){
  return `(() => {
    const user={id:'owner-1',email:'owner@example.test'};
    const profiles=[
      {user_id:'owner-1',email:user.email,role:'super_admin',is_active:true,created_at:'2026-11-30T10:00:00Z'},
      {user_id:'admin-1',email:'college-admin@example.test',full_name:'College Admin',role:'college_admin',is_active:true,college_id:'college-1',created_at:'2026-11-29T10:00:00Z'},
      {user_id:'student-1',role:'student',is_active:true,created_at:'2026-11-28T10:00:00Z'}
    ];
    let collegeMfaRequired=true;
    const rows={
      colleges:[{id:'college-1',name:'Test College',is_active:true,description:'',logo_url:null,website_url:null}],
      profiles,events:[],college_email_domains:[],admin_invitations:[],
      admin_audit_log:[{id:1,actor_user_id:'owner-1',action:'colleges.update',target_table:'colleges',target_id:'college-1',before_data:{is_active:false},after_data:{is_active:true},created_at:'2026-11-30T10:00:00Z'}]
    };
    function query(table){
      let filters=[],head=false;
      const q={
        select(columns,options){head=options?.head===true;return q;},order(){return q;},range(){return q;},limit(){return q;},
        eq(k,v){filters.push(row=>row[k]===v);return q;},
        gte(k,v){filters.push(row=>String(row[k]||'')>=v);return q;},
        maybeSingle(){const item=(rows[table]||[]).find(row=>filters.every(test=>test(row)));return Promise.resolve({data:item||null,error:null});},
        then(resolve,reject){const result=(rows[table]||[]).filter(row=>filters.every(test=>test(row)));return Promise.resolve({data:head?null:result,count:result.length,error:null}).then(resolve,reject);}
      };return q;
    }
    const client={
      from:query,
      auth:{
        getSession:async()=>({data:{session:{user,access_token:'browser-token'}},error:null}),
        getUser:async()=>({data:{user},error:null}),
        signOut:async()=>({error:null}),
        mfa:{getAuthenticatorAssuranceLevel:async()=>({data:{currentLevel:'aal2',nextLevel:'aal2'},error:null})}
      },
      functions:{invoke:async(name,args)=>({data:{ok:true,checks:{api:'ok',database:'ok',session:'ok',events:'ok',audit:'ok'}},error:null})},
      rpc:async(name,args)=>{
        if(name==='get_college_admin_mfa_policies')return {data:[{college_id:'college-1',college_name:'Test College',mfa_required:collegeMfaRequired,has_override:false}],error:null};
        if(name==='set_college_admin_mfa_policy'){collegeMfaRequired=args.p_mfa_required;window.__collegeMfaSaved=collegeMfaRequired;return {data:collegeMfaRequired,error:null};}
        if(name==='super_admin_attendance_analytics')return {data:[{registered_count:3,checked_in_count:2,pending_count:1,attendance_rate:66.7,events_with_attendance:2}],error:null};
        if(name==='super_admin_attendance_by_college')return {data:[{college_id:'college-1',college_name:'Test College',events_with_registrations:2,registered_count:3,checked_in_count:2,pending_count:1,attendance_rate:66.7}],error:null};
        return {data:name==='get_platform_maintenance_mode'?false:args?.p_enabled,error:null};
      }
    };
    window.supabase={createClient:()=>client};
    window.CE_CONFIG={SUPABASE_URL:'http://127.0.0.1:54321',SUPABASE_ANON_KEY:'browser-test-key'};
  })();`;
}
async function run(){
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const base='http://127.0.0.1:'+server.address().port;
  const browser=await chromium.launch({headless:true});
  try{
    const page=await browser.newPage();
    await page.route('https://cdn.jsdelivr.net/**',route=>route.fulfill({status:200,contentType:'application/javascript',body:mockClient()}));
    await page.route('**/js/config.js',route=>route.fulfill({status:200,contentType:'application/javascript',body:"window.CE_CONFIG={SUPABASE_URL:'http://127.0.0.1:54321',SUPABASE_ANON_KEY:'browser-test-key'};"}));
    await page.goto(base+'/admin/super-admin.html');
    await page.waitForFunction(()=>document.querySelector('#app')?.hidden===false);
    await page.waitForFunction(()=>document.querySelector('#a-students-active')?.textContent==='1');
    await page.waitForFunction(()=>document.querySelector('#a-attendance-registered')?.textContent==='3');
    await page.waitForFunction(()=>document.querySelector('#college-attendance-analytics')?.textContent.includes('Test College'));
    assert.equal(await page.locator('#a-attendance-registered').innerText(),'3');
    assert.match(await page.locator('#college-attendance-analytics').innerText(),/Test College[\s\S]*66\.7%/);
    assert.equal(await page.locator('#a-events-7d').innerText(),'0');
    assert.equal(await page.locator('#a-events-30d').innerText(),'0');
    await page.locator('[data-view="audit"]').click();
    await page.locator('#audit-list').getByText('colleges.update').waitFor();
    assert.match(await page.locator('#audit-list').innerText(),/Test|owner-1|colleges.update/);
    await page.locator('[data-view="security"]').click();
    await page.waitForFunction(()=>document.querySelector('#security-mfa-status')?.textContent.startsWith('AAL2'));
    assert.equal(await page.locator('#security-account-status').innerText(),'Active Super Admin');
    await page.locator('#college-mfa-policy-list').getByText('Test College').waitFor();
    await page.locator('[data-college-mfa="college-1"]').uncheck();
    await page.waitForFunction(()=>window.__collegeMfaSaved===false);
    await page.waitForFunction(()=>document.querySelector('[data-college-mfa="college-1"]')?.checked===false);
    await page.locator('[data-view="system"]').click();
    await page.waitForFunction(()=>document.querySelector('#health-api-status')?.textContent==='Healthy');
    assert.equal(await page.locator('#health-db-status').innerText(),'Healthy');
    assert.equal(await page.locator('#health-events-status').innerText(),'Healthy');
    assert.equal(await page.locator('#health-audit-status').innerText(),'Healthy');
    await page.locator('[data-view="admins"]').click();
    await page.locator('[data-reassign="admin-1"]').click();
    await page.locator('#reassign-dialog').waitFor({state:'visible'});
    assert.equal(await page.locator('#reassign-college option').count(),2);
    assert.equal(await page.locator('#reassign-college').inputValue(),'college-1');
    await page.locator('#reassign-dialog button.close').click();
    await page.locator('[data-delete-admin="admin-1"]').click();
    await page.locator('#delete-admin-dialog').waitFor({state:'visible'});
    assert.equal(await page.locator('#delete-admin-submit').isDisabled(),true);
    await page.locator('#delete-admin-confirm').fill('DELETE college-admin@example.test');
    assert.equal(await page.locator('#delete-admin-submit').isDisabled(),false);
    await page.locator('#delete-admin-submit').click();
    await page.getByText('College Admin permanently deleted.').waitFor();
    await page.locator('[data-view="settings"]').click();
    await page.waitForFunction(()=>document.querySelector('#maintenance-status')?.textContent.includes('disabled'));
    await page.locator('#maintenance-enabled').check();
    await page.locator('#save-maintenance').click();
    await page.getByText('Maintenance setting saved and audited.').waitFor();
    console.log('Phase 6 Chromium smoke passed: audit history, AAL2 security centre, college-wise MFA switch, protected health status, and accessible admin reassignment dialog.');
  }finally{await browser.close();server.close();}
}
run().catch(error=>{console.error(error);process.exitCode=1;server.close();});
