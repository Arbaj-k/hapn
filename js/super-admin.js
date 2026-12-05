(function(){
'use strict';
const $=id=>document.getElementById(id), esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
let user=null, colleges=[], admins=[], invitations=[], events=[], collegeDomains=[], auditRows=[], featureRows=[], studentCount=null, currentView='overview', adminTab='admins';
const titles={overview:'Overview',colleges:'Colleges',admins:'College Admins',features:'College Features',events:'All Events',analytics:'Analytics',audit:'Audit History',security:'Security Centre',system:'System Health',settings:'Settings'};
const FEATURE_CATALOG=[['anonchat','Anonymous Chat'],['hapnx','HapnX Marketplace'],['explore','Hapn Connect / Share N Care']];
function note(t,ok=false){$('notice').hidden=false;$('notice').className='notice'+(ok?' success':'');$('notice').textContent=t;}
function clearNote(){$('notice').hidden=true;}
async function checkAccess(){
 if(!window.sb){$('gate').textContent='Supabase is not configured.';return false;}
 const {data:{session}}=await sb.auth.getSession();if(!session){location.replace('/admin/super-admin-login.html');return false;}
 const {data:u,error:ue}=await sb.auth.getUser();if(ue||!u.user){await sb.auth.signOut();location.replace('/admin/super-admin-login.html');return false;}
 const {data:p,error}=await sb.from('profiles').select('role,is_active').eq('user_id',u.user.id).maybeSingle();
 if(error||p?.role!=='super_admin'||p.is_active!==true){$('gate').textContent='Access denied. This page is restricted to approved Super Admin accounts.';await sb.auth.signOut();return false;}
 const {data:assurance, error:assuranceError}=await sb.auth.mfa.getAuthenticatorAssuranceLevel();
 if(assuranceError){$('gate').textContent='Could not verify your security level. Please reload and try again.';return false;}
 if(assurance.currentLevel!=='aal2'){location.replace('/admin/mfa.html?next='+encodeURIComponent('/admin/super-admin.html'));return false;}
 user=u.user;$('user-email').textContent=user.email||'';$('gate').hidden=true;$('app').hidden=false;return true;
}
function go(view){currentView=view;document.querySelectorAll('.view').forEach(x=>x.classList.toggle('active',x.id==='view-'+view));document.querySelectorAll('.nav-item').forEach(x=>x.classList.toggle('active',x.dataset.view===view));$('page-title').textContent=titles[view];$('sidebar').classList.remove('open');if(view==='colleges')renderColleges();if(view==='admins')loadAdmins();if(view==='features')loadCollegeFeatures();if(view==='events')renderEvents();if(view==='analytics')renderAnalytics();if(view==='audit')loadAudit();if(view==='security'){loadSecurity();loadCollegeMfaPolicies();}if(view==='system')loadSystemHealth();if(view==='settings')loadMaintenanceMode();}
async function fetchAll(table,columns,orderBy,ascending,filter){
 let rows=[],offset=0;
 while(offset<50000){let query=sb.from(table).select(columns).order(orderBy,{ascending}).range(offset,offset+999);if(filter)query=filter(query);const {data,error}=await query;if(error)throw error;rows=rows.concat(data||[]);if(!data||data.length<1000)break;offset+=1000;}
 return rows;
}
async function loadBase(){
 const [c,a,e,d,students]=await Promise.all([
 fetchAll('colleges','*','name',true),
 fetchAll('profiles','user_id,email,full_name,college_id,is_active,created_at','created_at',false,q=>q.eq('role','college_admin')),
 fetchAll('events','id,title,date,end_date,is_published,college_id,created_at','created_at',false),
 fetchAll('college_email_domains','id,college_id,domain,is_active,created_at','domain',true),
 sb.from('profiles').select('user_id',{count:'exact',head:true}).eq('role','student')
 ]);
 if(students.error)throw students.error;
 studentCount=Number.isFinite(students.count)?students.count:null;
 colleges=c;admins=a;events=e;collegeDomains=d;
 $('metric-students').textContent=studentCount===null?'—':studentCount;
 $('a-students').textContent=studentCount===null?'—':studentCount;
 $('metric-colleges').textContent=colleges.length;$('metric-admins').textContent=admins.filter(x=>x.is_active).length;$('metric-events').textContent=events.length;$('metric-published').textContent=events.filter(x=>x.is_published).length;
 $('a-colleges').textContent=colleges.length;$('a-admins').textContent=admins.filter(x=>x.is_active).length;$('a-events').textContent=events.length;$('a-published').textContent=events.filter(x=>x.is_published).length;
 const collegeName=id=>colleges.find(c=>c.id===id)?.name||'Unassigned';
 $('recent-events').innerHTML=events.slice(0,6).length?table(['EVENT','COLLEGE','DATE','STATUS'],events.slice(0,6).map(e=>[esc(e.title||'Untitled'),esc(collegeName(e.college_id)),esc(e.date||'—'),e.is_published?'<span class="pill">Published</span>':'<span class="pill off">Draft</span>'])):'<div class="empty">No events found.</div>';
 $('event-college-filter').innerHTML='<option value="">All colleges</option>'+colleges.map(c=>'<option value="'+c.id+'">'+esc(c.name)+'</option>').join('');
 $('invite-college').innerHTML='<option value="">Select college</option>'+colleges.filter(c=>c.is_active).map(c=>'<option value="'+c.id+'">'+esc(c.name)+'</option>').join('');
 await loadAggregateAnalytics();
 renderAnalytics();
}
async function loadAggregateAnalytics(){
 const since7=new Date(Date.now()-7*86400000).toISOString(),since30=new Date(Date.now()-30*86400000).toISOString();
 const [activeStudents,events7,events30,attendance,attendanceByCollege]=await Promise.all([
  sb.from('profiles').select('user_id',{count:'exact',head:true}).eq('role','student').eq('is_active',true),
  sb.from('events').select('id',{count:'exact',head:true}).gte('created_at',since7),
  sb.from('events').select('id',{count:'exact',head:true}).gte('created_at',since30),
  sb.rpc('super_admin_attendance_analytics'),
  sb.rpc('super_admin_attendance_by_college')
 ]);
 const setCount=(id,result)=>$(id).textContent=result.error||!Number.isFinite(result.count)?'—':String(result.count);
 setCount('a-students-active',activeStudents);setCount('a-events-7d',events7);setCount('a-events-30d',events30);
 const attendanceRow=Array.isArray(attendance.data)?attendance.data[0]:attendance.data;
 const attendanceOk=!attendance.error&&attendanceRow;
 $('a-attendance-registered').textContent=attendanceOk?String(attendanceRow.registered_count):'—';
 $('a-attendance-checked').textContent=attendanceOk?String(attendanceRow.checked_in_count):'—';
 $('a-attendance-pending').textContent=attendanceOk?String(attendanceRow.pending_count):'—';
 $('a-attendance-rate').textContent=attendanceOk?String(attendanceRow.attendance_rate)+'%':'—';
 $('a-attendance-events').textContent=attendanceOk?String(attendanceRow.events_with_attendance):'—';
 const collegeAttendanceRows=Array.isArray(attendanceByCollege.data)?attendanceByCollege.data:[];
 $('college-attendance-analytics').innerHTML=attendanceByCollege.error
  ? '<div class="empty">Attendance by college is unavailable.</div>'
  : (collegeAttendanceRows.length
    ? table(['COLLEGE','EVENTS','REGISTERED','CHECKED IN','PENDING','RATE'],collegeAttendanceRows.map(row=>[
      esc(row.college_name||'Unassigned'),String(row.events_with_registrations),String(row.registered_count),
      String(row.checked_in_count),String(row.pending_count),String(row.attendance_rate)+'%'
    ]))
    : '<div class="empty">No active Hapn event registrations yet.</div>');
 await loadCollegeUserAnalytics();
 await loadStudentGrowthAnalytics();
 const failures=[activeStudents,events7,events30].filter(x=>x.error||!Number.isFinite(x.count)).length+(attendanceOk?0:1)+(attendanceByCollege.error?1:0);
 $('analytics-status').textContent=(failures?failures+' aggregate metric(s) unavailable. ':'')+'Updated '+new Date().toLocaleString()+'. Counts use database aggregates only; no student rows are loaded.';
}
function table(headers,rows){return '<table class="data-table"><thead><tr>'+headers.map(h=>'<th>'+h+'</th>').join('')+'</tr></thead><tbody>'+rows.map(r=>'<tr>'+r.map(v=>'<td>'+v+'</td>').join('')+'</tr>').join('')+'</tbody></table>';}
function renderColleges(){
 const q=$('college-search').value.toLowerCase();const list=colleges.filter(c=>c.name.toLowerCase().includes(q));
 $('college-count').textContent=list.length+' colleges';
 $('colleges-list').innerHTML=list.map(c=>{const count=events.filter(e=>e.college_id===c.id).length,adminCount=admins.filter(a=>a.college_id===c.id).length,domains=collegeDomains.filter(d=>d.college_id===c.id&&d.is_active);return '<article class="college-card"><div class="college-top">'+(c.logo_url?'<img class="college-logo" src="'+esc(c.logo_url)+'" alt="">':'<span class="college-logo college-logo-fallback">'+esc(c.name.slice(0,1).toUpperCase())+'</span>')+'<div><h3>'+esc(c.name)+'</h3><span class="pill '+(c.is_active?'':'off')+'">'+(c.is_active?'Active':'Inactive')+'</span></div></div><p>'+esc(c.description||'No description added.')+'</p><div class="domain-list">'+(domains.length?domains.map(d=>'<span class="pill">@'+esc(d.domain)+'</span>').join(' '):'<span class="pill off">No approved student domains</span>')+'</div><div class="college-meta"><span>'+count+' events</span><span>'+adminCount+' admins</span></div><div class="card-actions"><button class="small-btn" data-edit-college="'+c.id+'">Edit</button><button class="small-btn" data-toggle-college="'+c.id+'">'+(c.is_active?'Deactivate':'Activate')+'</button><button class="small-btn danger" data-delete-college="'+c.id+'">Delete</button></div></article>';}).join('')||'<div class="empty">No colleges match your search.</div>';
}
function renderAdmins(){
 if(adminTab==='admins'){$('admins-list').innerHTML=admins.length?table(['ADMINISTRATOR','EMAIL','COLLEGE','STATUS','ACTIONS'],admins.map(a=>[esc(a.full_name||'—'),esc(a.email),esc(colleges.find(c=>c.id===a.college_id)?.name||'—'),a.is_active?'<span class="pill">Active</span>':'<span class="pill off">Inactive</span>','<button class="small-btn" data-reassign="'+a.user_id+'">Reassign</button> <button class="small-btn" data-admin-status="'+a.user_id+'" data-active="'+(!a.is_active)+'">'+(a.is_active?'Deactivate':'Activate')+'</button> <button class="small-btn danger" data-delete-admin="'+a.user_id+'">Delete permanently</button>'])):'<div class="empty">No College Admins yet.</div>';}
 else $('admins-list').innerHTML=invitations.length?table(['EMAIL','COLLEGE','STATUS','EXPIRES','ACTION'],invitations.map(i=>[esc(i.email),esc(colleges.find(c=>c.id===i.college_id)?.name||'—'),esc(i.status),new Date(i.expires_at).toLocaleDateString(),i.status==='pending'?'<button class="small-btn danger" data-revoke="'+i.id+'">Revoke</button>':'—'])):'<div class="empty">No invitations found.</div>';
}
async function loadAdmins(){try{const [a,i]=await Promise.all([fetchAll('profiles','user_id,email,full_name,college_id,is_active,created_at','created_at',false,q=>q.eq('role','college_admin')),fetchAll('admin_invitations','*','created_at',false)]);admins=a;invitations=i;renderAdmins();}catch(err){note(err.message);}}
function renderEvents(){const q=$('event-search').value.toLowerCase(),college=$('event-college-filter').value;const list=events.filter(e=>(!college||e.college_id===college)&&(!q||String(e.title).toLowerCase().includes(q)));$('events-list').innerHTML=list.length?table(['EVENT','COLLEGE','DATE','STATUS','ACTIONS'],list.map(e=>[esc(e.title||'Untitled'),esc(colleges.find(c=>c.id===e.college_id)?.name||'Unassigned'),esc(e.date||'—'),e.is_published?'<span class="pill">Published</span>':'<span class="pill off">Draft</span>','<button class="small-btn" data-edit-event="'+e.id+'">Edit</button> <button class="small-btn danger" data-delete-event="'+e.id+'">Delete</button>'])):'<div class="empty">No events found.</div>';}
async function loadCollegeUserAnalytics(){
 const holder=$('college-user-analytics');
 try{
  const rows=await Promise.all(colleges.map(async c=>{
   const [total,active]=await Promise.all([
    sb.from('profiles').select('user_id',{count:'exact',head:true}).eq('role','student').eq('college_id',c.id),
    sb.from('profiles').select('user_id',{count:'exact',head:true}).eq('role','student').eq('college_id',c.id).eq('is_active',true)
   ]);
   return {name:c.name,total:total.count,active:active.count,error:total.error||active.error};
  }));
  holder.innerHTML=rows.length?table(['COLLEGE','TOTAL STUDENTS','ACTIVE STUDENTS'],rows.map(r=>[esc(r.name),r.error?'—':String(r.total??0),r.error?'—':String(r.active??0)])):'<div class="empty">No colleges found.</div>';
 }catch(_){holder.innerHTML='<div class="empty">College user analytics are unavailable.</div>';}
}
async function loadCollegeFeatures(){
 const select=$('feature-college-select'),holder=$('feature-controls');
 select.innerHTML='<option value="">Select a college</option>'+colleges.map(c=>'<option value="'+c.id+'">'+esc(c.name)+'</option>').join('');
 if(!select.value&&colleges.length)select.value=colleges[0].id;
 holder.innerHTML='<div class="empty">Loading feature settings…</div>';
 try{
  const {data,error}=await sb.from('college_feature_flags').select('feature_key,college_id,enabled,description,updated_at').order('feature_key');
  if(error)throw error;featureRows=data||[];renderCollegeFeatures();
 }catch(err){holder.innerHTML='<div class="empty">Could not load feature settings: '+esc(err.message||'Unknown error')+'</div>';}
}
function renderCollegeFeatures(){
 const collegeId=$('feature-college-select').value,holder=$('feature-controls');
 if(!collegeId){holder.innerHTML='<div class="empty">Select a college to manage its features.</div>';return;}
 const rows=FEATURE_CATALOG.map(([key,label])=>{
  const specific=featureRows.find(r=>r.feature_key===key&&r.college_id===collegeId);
  const global=featureRows.find(r=>r.feature_key===key&&r.college_id===null);
  const enabled=specific?specific.enabled:(global?global.enabled:true);
  return '<div class="feature-row"><div><b>'+esc(label)+'</b><small>'+esc(key)+' · '+(specific?'College override':global?'Global default':'Default ON')+'</small></div><label class="feature-switch"><input type="checkbox" data-feature-key="'+esc(key)+'" '+(enabled?'checked':'')+'><span>'+ (enabled?'Enabled':'Disabled')+'</span></label></div>';
 }).join('');
 holder.innerHTML=rows||'<div class="empty">No feature controls configured.</div>';
}
async function saveCollegeFeature(key,enabled){
 const collegeId=$('feature-college-select').value;if(!collegeId)return;
 const button=$('feature-controls').querySelector('[data-feature-key="'+key+'"]');if(button)button.disabled=true;
 try{
  const label=FEATURE_CATALOG.find(x=>x[0]===key)?.[1]||key;
  const {data,error}=await sb.rpc('set_college_feature_flag',{p_feature_key:key,p_enabled:enabled,p_college_id:collegeId,p_description:label});
  if(error)throw error;
  const idx=featureRows.findIndex(r=>r.feature_key===key&&r.college_id===collegeId);
  const saved=data&&Array.isArray(data)?data[0]:data;
  if(idx>=0)featureRows[idx]={...featureRows[idx],enabled};else featureRows.push({feature_key:key,college_id:collegeId,enabled,description:label});
  note(label+' '+(enabled?'enabled':'disabled')+' for '+(colleges.find(c=>c.id===collegeId)?.name||'college')+'.',true);
  renderCollegeFeatures();
 }catch(err){note('Feature setting was not saved: '+(err.message||'Check Super Admin MFA and permissions.'));renderCollegeFeatures();}
}

async function loadStudentGrowthAnalytics(){
 const period=$('growth-period').value||'daily',days=Number($('growth-range').value||30);
 const status=$('growth-status'),chart=$('student-growth-chart'),summary=$('student-growth-summary');
 status.textContent='Loading '+period+' student registrations…';
 chart.innerHTML='<div class="empty">Loading growth chart…</div>';summary.innerHTML='';
 try{
  const {data,error}=await sb.rpc('super_admin_student_growth_analytics',{p_period:period,p_days:days});
  if(error)throw error;
  const rows=Array.isArray(data)?data:[];
  if(!rows.length){chart.innerHTML='<div class="empty">No college growth data is available for this range.</div>';status.textContent='Updated '+new Date().toLocaleString()+'.';return;}
  const bucketMap=new Map(),collegeMap=new Map();
  rows.forEach(r=>{
   const key=String(r.bucket_start);
   if(!bucketMap.has(key))bucketMap.set(key,{});
   bucketMap.get(key)[r.college_id]=Number(r.new_students)||0;
   if(!collegeMap.has(r.college_id))collegeMap.set(r.college_id,{id:r.college_id,name:r.college_name||'Unknown college',total:0});
   collegeMap.get(r.college_id).total+=Number(r.new_students)||0;
  });
  const buckets=[...bucketMap.keys()].sort();
  const collegesGrowth=[...collegeMap.values()].sort((a,b)=>b.total-a.total);
  const max=Math.max(1,...rows.map(r=>Number(r.new_students)||0));
  const width=900,height=300,left=48,right=18,top=22,bottom=42;
  const x=i=>left+(buckets.length<=1?0:i*(width-left-right)/(buckets.length-1));
  const y=v=>height-bottom-(v/max)*(height-top-bottom);
  const palette=['#8292ff','#42c7b8','#f2b66d','#d58bff','#ed8294','#77b9ec','#c3d66b','#e6a0c8'];
  const lines=collegesGrowth.map((c,idx)=>{
   const points=buckets.map((b,i)=>x(i)+','+y(bucketMap.get(b)?.[c.id]||0)).join(' ');
   return '<polyline fill="none" stroke="'+palette[idx%palette.length]+'" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" points="'+points+'"></polyline>'+buckets.map((b,i)=>'<circle cx="'+x(i)+'" cy="'+y(bucketMap.get(b)?.[c.id]||0)+'" r="2.8" fill="'+palette[idx%palette.length]+'"><title>'+esc(c.name)+' · '+esc(b)+': '+(bucketMap.get(b)?.[c.id]||0)+'</title></circle>').join('');
  }).join('');
  const ticks=[0,Math.round(max/2),max].filter((v,i,a)=>a.indexOf(v)===i);
  const grid=ticks.map(v=>'<line x1="'+left+'" y1="'+y(v)+'" x2="'+(width-right)+'" y2="'+y(v)+'" stroke="#34415a" stroke-dasharray="4 5"></line><text x="'+(left-10)+'" y="'+(y(v)+4)+'" fill="#9aa7c0" text-anchor="end" font-size="11">'+v+'</text>').join('');
  const labelIndexes=[...new Set([0,Math.floor((buckets.length-1)/4),Math.floor((buckets.length-1)/2),Math.floor((3*(buckets.length-1))/4),buckets.length-1])];
  const labels=labelIndexes.map(i=>'<text x="'+x(i)+'" y="'+(height-12)+'" fill="#9aa7c0" text-anchor="middle" font-size="11">'+esc(buckets[i])+'</text>').join('');
  chart.innerHTML='<div class="growth-legend">'+collegesGrowth.map((c,i)=>'<span><i style="background:'+palette[i%palette.length]+'"></i>'+esc(c.name)+'</span>').join('')+'</div><div class="growth-svg-wrap"><svg viewBox="0 0 '+width+' '+height+'" role="img" aria-label="New student registrations over time by college">'+grid+lines+labels+'</svg></div>';
  const total=collegesGrowth.reduce((n,c)=>n+c.total,0);
  summary.innerHTML=table(['COLLEGE','NEW STUDENTS','SHARE'],collegesGrowth.map(c=>[esc(c.name),String(c.total),total?(c.total/total*100).toFixed(1)+'%':'0%']));
  status.textContent='Showing '+period+' registrations for the last '+days+' days. Updated '+new Date().toLocaleString()+'. Aggregated counts only; no individual student records are returned.';
 }catch(err){
  chart.innerHTML='<div class="empty">Student growth analytics are unavailable. Confirm your Super Admin AAL2 session and growth analytics migration.</div>';
  status.textContent=err.message||'Could not load student growth analytics.';
 }
}
function renderAnalytics(){const rows=colleges.map(c=>({name:c.name,n:events.filter(e=>e.college_id===c.id).length})).sort((a,b)=>b.n-a.n),max=Math.max(1,...rows.map(r=>r.n));$('college-analytics').innerHTML=rows.map(r=>'<div class="bar-row"><span>'+esc(r.name)+'</span><div class="bar-track"><div class="bar-fill" style="width:'+(r.n/max*100)+'%"></div></div><b>'+r.n+'</b></div>').join('')||'<div class="empty">Add colleges and events to see analytics.</div>';}
function openCollege(c){$('college-dialog-title').textContent=c?'Edit college':'Add college';$('college-id').value=c?.id||'';$('college-name').value=c?.name||'';$('college-logo').value=c?.logo_url||'';$('college-website').value=c?.website_url||'';$('college-description').value=c?.description||'';$('college-active').checked=c?.is_active!==false;$('college-domains').value=c?collegeDomains.filter(d=>d.college_id===c.id&&d.is_active).map(d=>d.domain).join('\\n'):'';$('college-dialog').showModal();}
async function callApi(body){const {data:{session}}=await sb.auth.getSession();const {data,error}=await sb.functions.invoke('super-admin-api',{body,headers:{Authorization:'Bearer '+session.access_token}});if(error)throw error;if(data?.error)throw new Error(data.error);if(data?.audit_warning)throw new Error(data.message||'Action completed, but audit logging failed. Do not repeat it.');return data;}

async function loadAudit(){
 const holder=$('audit-list');holder.innerHTML='<div class="empty">Loading audit history…</div>';
 try{
  let query=sb.from('admin_audit_log').select('id,actor_user_id,action,target_table,target_id,before_data,after_data,created_at').order('created_at',{ascending:false}).limit(200);
  const {data,error}=await query;if(error)throw error;auditRows=data||[];
  const actions=[...new Set(auditRows.map(x=>x.action).filter(Boolean))].sort();
  const targets=[...new Set(auditRows.map(x=>x.target_table).filter(Boolean))].sort();
  const actionSelect=$('audit-action-filter'),targetSelect=$('audit-target-filter');
  const keepAction=actionSelect.value,keepTarget=targetSelect.value;
  actionSelect.innerHTML='<option value="">All actions</option>'+actions.map(x=>'<option value="'+esc(x)+'">'+esc(x)+'</option>').join('');
  targetSelect.innerHTML='<option value="">All target types</option>'+targets.map(x=>'<option value="'+esc(x)+'">'+esc(x)+'</option>').join('');
  actionSelect.value=keepAction;targetSelect.value=keepTarget;renderAudit();
 }catch(error){
  auditRows=[];holder.innerHTML='<div class="empty">Audit history is unavailable. Confirm the reviewed Phase 2 audit migration is present and your Super Admin access is active.</div>';
 }
}
function renderAudit(){
 const q=$('audit-search').value.trim().toLowerCase(),action=$('audit-action-filter').value,target=$('audit-target-filter').value;
 const rows=auditRows.filter(x=>(!action||x.action===action)&&(!target||x.target_table===target)&&(!q||[x.actor_user_id,x.action,x.target_table,x.target_id].some(v=>String(v||'').toLowerCase().includes(q))));
 $('audit-list').innerHTML=rows.length?table(['TIME','ACTOR','ACTION','TARGET','CHANGE SUMMARY'],rows.map(x=>{
  const before=x.before_data&&typeof x.before_data==='object'?JSON.stringify(x.before_data):'—';
  const after=x.after_data&&typeof x.after_data==='object'?JSON.stringify(x.after_data):'—';
  const summary='Before: '+before+' | After: '+after;
  return [esc(new Date(x.created_at).toLocaleString()),esc(x.actor_user_id||'System / unavailable'),esc(x.action),esc((x.target_table||'—')+(x.target_id?' · '+x.target_id:'')),'<span class="audit-summary" title="'+esc(summary)+'">'+esc(summary)+'</span>'];
 })):'<div class="empty">No audit entries match these filters.</div>';
}
function securityErrorText(error){
 const code=String(error?.code||'');
 if(code==='PGRST202'||code==='42883'||/get_college_admin_mfa_policies/i.test(String(error?.message||''))){
  return 'Database migration pending: apply supabase/migrations/20261205060000_college_admin_mfa_policy.sql, then refresh. Existing college policies have not been changed.';
 }
 if(code==='42501')return 'Access denied. Sign in again with an active Super Admin account and complete authenticator MFA.';
 return 'Could not load college MFA settings'+(code?' ('+esc(code)+')':'')+'. Check the database migration and your Super Admin session, then retry.';
}
async function loadSecurity(){
 const mfa=$('security-mfa-status'),sessionStatus=$('security-session-status'),account=$('security-account-status');
 mfa.textContent='Checking…';sessionStatus.textContent='Checking…';account.textContent='Checking…';
 const checks=await Promise.allSettled([
  sb.auth.getSession(),
  sb.auth.mfa.getAuthenticatorAssuranceLevel(),
  sb.from('profiles').select('role,is_active').eq('user_id',user.id).maybeSingle()
 ]);
 const [sessionResult,assuranceResult,profileResult]=checks;
 if(sessionResult.status==='fulfilled'&&!sessionResult.value.error){
  const session=sessionResult.value.data?.session;
  sessionStatus.textContent=session?.user?.id===user.id?'Signed in':'No active session';
 }else sessionStatus.textContent='Could not verify';
 if(assuranceResult.status==='fulfilled'&&!assuranceResult.value.error){
  const level=assuranceResult.value.data?.currentLevel;
  mfa.textContent=level==='aal2'?'AAL2 · verified':level==='aal1'?'AAL1 · MFA required':'Unavailable';
 }else mfa.textContent='Could not verify';
 if(profileResult.status==='fulfilled'&&!profileResult.value.error){
  const profile=profileResult.value.data;
  account.textContent=profile?.role==='super_admin'&&profile?.is_active===true?'Active Super Admin':'Restricted';
 }else account.textContent='Could not verify';
 try{
  const liveCheck=await callApi({action:'health_check'});
  if(liveCheck.checks?.session!=='ok')sessionStatus.textContent='Session check failed';
  else if(sessionResult.status==='fulfilled'&&sessionResult.value.data?.session?.user?.id===user.id)sessionStatus.textContent='Active · live session verified';
 }catch(_){
  if(sessionStatus.textContent==='Signed in')sessionStatus.textContent='Signed in · live check unavailable';
 }
 const failed=checks.some(x=>x.status==='rejected'||x.value?.error);
 if(failed)note('Some security signals could not be verified. Review each status above and refresh.',false);
}
async function loadCollegeMfaPolicies(){
 const holder=$('college-mfa-policy-list');
 holder.innerHTML='<div class="empty">Loading college MFA policies…</div>';
 try{
  const {data,error}=await sb.rpc('get_college_admin_mfa_policies');
  if(error)throw error;
  const rows=Array.isArray(data)?data:[];
  holder.innerHTML=rows.length?table(['COLLEGE','COLLEGE ADMIN MFA','POLICY'],rows.map(row=>[
   esc(row.college_name),
   '<label class="inline"><input type="checkbox" data-college-mfa="'+esc(row.college_id)+'" '+(row.mfa_required?'checked':'')+'> '+(row.mfa_required?'Required':'Off')+'</label>',
   row.has_override?'<span class="pill">Custom policy</span>':'<span class="pill off">Default · Required</span>'
  ])):'<div class="empty">No colleges found. Add an active college before configuring College Admin MFA.</div>';
 }catch(error){
  holder.innerHTML='<div class="empty">'+securityErrorText(error)+'</div>';
 }
}
async function saveCollegeMfaPolicy(collegeId,required){
 const input=$('college-mfa-policy-list').querySelector('[data-college-mfa="'+CSS.escape(collegeId)+'"]');
 if(input)input.disabled=true;
 try{
  const {data,error}=await sb.rpc('set_college_admin_mfa_policy',{p_college_id:collegeId,p_mfa_required:required});
  if(error)throw error;
  if(data!==required)throw new Error('Saved policy could not be confirmed.');
  note('College Admin MFA policy updated and audited.',true);
  await loadCollegeMfaPolicies();
 }catch(error){
  if(input){input.checked=!required;input.disabled=false;}
  note(securityErrorText(error),false);
 }
}
async function loadSystemHealth(){
 $('health-api-status').textContent='Checking…';$('health-db-status').textContent='Checking…';$('health-session-status').textContent='Checking…';
 try{
  const result=await callApi({action:'health_check'});
  $('health-api-status').textContent=result.checks?.api==='ok'?'Healthy':'Unknown';
  $('health-db-status').textContent=result.checks?.database==='ok'?'Healthy':result.checks?.database==='degraded'?'Degraded':'Unknown';
  $('health-session-status').textContent=result.checks?.session==='ok'?'Valid':'Unknown';
  $('health-events-status').textContent=result.checks?.events==='ok'?'Healthy':'Unavailable';
  $('health-audit-status').textContent=result.checks?.audit==='ok'?'Healthy':'Unavailable';
  $('health-checked-at').textContent='Last checked: '+new Date().toLocaleString();
 }catch(_){
  $('health-api-status').textContent='Unavailable';$('health-db-status').textContent='Unknown';$('health-session-status').textContent='Unknown';$('health-events-status').textContent='Unknown';$('health-audit-status').textContent='Unknown';
  $('health-checked-at').textContent='Health check failed. Retry after checking the protected API deployment.';
 }
}

async function loadMaintenanceMode(){
 const input=$('maintenance-enabled'),button=$('save-maintenance'),status=$('maintenance-status');
 input.disabled=true;button.disabled=true;status.textContent='Checking setting…';
 try{
  const {data,error}=await sb.rpc('get_platform_maintenance_mode');
  if(error)throw error;
  input.checked=data===true;input.disabled=false;button.disabled=false;
  status.textContent=input.checked?'Maintenance mode is configured as enabled.':'Maintenance mode is configured as disabled.';
 }catch(_){
  input.checked=false;status.textContent='Maintenance setting is unavailable. Apply the reviewed Phase 6 migration first.';
 }
}

async function init(){
 document.querySelectorAll('[data-view]').forEach(b=>b.addEventListener('click',()=>go(b.dataset.view)));
 document.querySelectorAll('[data-go]').forEach(b=>b.addEventListener('click',()=>go(b.dataset.go)));
 $('menu-toggle').onclick=()=>$('sidebar').classList.toggle('open');
 $('logout').onclick=async()=>{await sb.auth.signOut();location.replace('/admin/super-admin-login.html');};
 $('new-college').onclick=()=>openCollege(null);$('new-invite').onclick=()=>{$('invite-dialog').showModal();};
 document.querySelectorAll('[data-close]').forEach(b=>b.onclick=()=>b.closest('dialog').close());
 $('college-search').oninput=renderColleges;$('event-search').oninput=renderEvents;$('event-college-filter').onchange=renderEvents;
 $('side-nav').addEventListener('click',async e=>{
 const edit=e.target.closest('[data-edit-college]');if(edit)openCollege(colleges.find(c=>c.id===edit.dataset.editCollege));
 const toggle=e.target.closest('[data-toggle-college]');if(toggle){const c=colleges.find(x=>x.id===toggle.dataset.toggleCollege);const {error}=await sb.from('colleges').update({is_active:!c.is_active}).eq('id',c.id);if(error)note(error.message);else{note('College updated.',true);await refresh();}}
 });
 $('colleges-list').addEventListener('click',async e=>{
  const edit=e.target.closest('[data-edit-college]');
  if(edit){openCollege(colleges.find(x=>x.id===edit.dataset.editCollege));return;}
  const toggle=e.target.closest('[data-toggle-college]');
  if(toggle){const college=colleges.find(x=>x.id===toggle.dataset.toggleCollege);const {error}=await sb.from('colleges').update({is_active:!college.is_active}).eq('id',college.id);if(error)note(error.message);else{note('College updated.',true);await refresh();}return;}
  const del=e.target.closest('[data-delete-college]');
  if(del){const college=colleges.find(x=>x.id===del.dataset.deleteCollege);if(admins.some(a=>a.college_id===college.id)||events.some(ev=>ev.college_id===college.id)){note('Reassign or remove this college’s admins and events before deleting it.');return;}if(confirm('Delete college "'+college.name+'"?')){const {error}=await sb.from('colleges').delete().eq('id',college.id);if(error)note(error.message);else{note('College deleted.',true);await refresh();}}}
 });
 $('college-form').onsubmit=async e=>{e.preventDefault();const id=$('college-id').value,payload={name:$('college-name').value.trim(),logo_url:$('college-logo').value.trim()||null,website_url:$('college-website').value.trim()||null,description:$('college-description').value.trim()||null,is_active:$('college-active').checked};const r=id?await sb.from('colleges').update(payload).eq('id',id):await sb.from('colleges').insert(payload).select('id').single();if(r.error){note(r.error.message);return;}const collegeId=id||r.data.id;const domains=$('college-domains').value.split(/[\n,;]+/).map(x=>x.trim().toLowerCase().replace(/^@/,'' )).filter(Boolean);const domainSave=await sb.rpc('set_college_email_domains',{p_college_id:collegeId,p_domains:domains});if(domainSave.error){note('College saved, but domain allowlist was not saved: '+domainSave.error.message);return;} $('college-dialog').close();note('College and approved email domains saved.',true);await refresh();};
 $('invite-form').onsubmit=async e=>{e.preventDefault();try{await callApi({action:'invite_college_admin',college_id:$('invite-college').value,email:$('invite-email').value,full_name:$('invite-name').value});$('invite-dialog').close();note('Invitation email sent.',true);await loadAdmins();}catch(err){note(err.message||'Could not send invitation.');}};
 $('delete-admin-confirm').oninput=()=>{$('delete-admin-submit').disabled=$('delete-admin-confirm').value!==$('delete-admin-confirm').dataset.expected;};
 $('delete-admin-form').onsubmit=async e=>{e.preventDefault();if($('delete-admin-submit').disabled)return;const userId=$('delete-admin-user-id').value;try{await callApi({action:'delete_college_admin',user_id:userId,confirmation_phrase:$('delete-admin-confirm').value});$('delete-admin-dialog').close();note('College Admin permanently deleted.',true);await refresh();}catch(err){note(err.message||'Could not delete College Admin.');}};
  $('reassign-form').onsubmit=async e=>{e.preventDefault();const userId=$('reassign-user-id').value,collegeId=$('reassign-college').value;if(!userId||!collegeId)return;try{await callApi({action:'reassign_admin',user_id:userId,college_id:collegeId});$('reassign-dialog').close();note('Administrator reassigned.',true);await refresh();}catch(err){note(err.message||'Could not reassign administrator.');}};
 document.querySelectorAll('[data-admin-tab]').forEach(b=>b.onclick=()=>{adminTab=b.dataset.adminTab;document.querySelectorAll('[data-admin-tab]').forEach(x=>x.classList.toggle('active',x===b));renderAdmins();});
 $('events-list').addEventListener('click',async e=>{
 const edit=e.target.closest('[data-edit-event]');if(edit){const ev=events.find(x=>x.id===edit.dataset.editEvent);$('manage-event-id').value=ev.id;$('manage-event-title').value=ev.title||'';$('manage-event-date').value=ev.date||'';$('manage-event-end-date').value=ev.end_date||'';$('manage-event-time').value=ev.time||'';$('manage-event-category').value=ev.category||'';$('manage-event-venue').value=ev.venue||'';$('manage-event-organizer').value=ev.organizer||'';$('manage-event-poster').value=ev.poster_url||'';$('manage-event-link').value=ev.registration_link||'';$('manage-event-short').value=ev.short_description||'';$('manage-event-description').value=ev.description||'';$('manage-event-published').checked=!!ev.is_published;$('event-dialog').querySelector('h2').textContent='Edit event';$('manage-event-college').innerHTML='<option value="">Select college</option>'+colleges.map(c=>'<option value="'+c.id+'">'+esc(c.name)+'</option>').join('');$('manage-event-college').value=ev.college_id||'';$('event-dialog').showModal();}
 const del=e.target.closest('[data-delete-event]');if(del){const ev=events.find(x=>x.id===del.dataset.deleteEvent);if(confirm('Permanently delete "'+(ev.title||'this event')+'"?')){const {error}=await sb.from('events').delete().eq('id',ev.id);if(error)note(error.message);else{note('Event deleted.',true);await refresh();}}}
 });
 $('new-event').onclick=()=>{$('manage-event-id').value='';$('manage-event-title').value='';$('manage-event-date').value='';$('manage-event-end-date').value='';$('manage-event-time').value='';$('manage-event-category').value='Other';$('manage-event-venue').value='';$('manage-event-organizer').value='';$('manage-event-poster').value='';$('manage-event-link').value='';$('manage-event-short').value='';$('manage-event-description').value='';$('manage-event-published').checked=true;$('event-dialog').querySelector('h2').textContent='Add event';$('manage-event-college').innerHTML='<option value="">Select college</option>'+colleges.filter(c=>c.is_active).map(c=>'<option value="'+c.id+'">'+esc(c.name)+'</option>').join('');$('event-dialog').showModal();};
 $('event-form').onsubmit=async e=>{e.preventDefault();const id=$('manage-event-id').value,payload={title:$('manage-event-title').value.trim(),college_id:$('manage-event-college').value,date:$('manage-event-date').value,end_date:$('manage-event-end-date').value||null,time:$('manage-event-time').value||null,category:$('manage-event-category').value.trim()||null,venue:$('manage-event-venue').value.trim()||null,organizer:$('manage-event-organizer').value.trim()||null,poster_url:$('manage-event-poster').value.trim()||null,registration_link:$('manage-event-link').value.trim()||null,short_description:$('manage-event-short').value.trim()||null,description:$('manage-event-description').value.trim()||null,is_published:$('manage-event-published').checked};const result=id?await sb.from('events').update(payload).eq('id',id):await sb.from('events').insert(payload);if(result.error){note(result.error.message);return;}$('event-dialog').close();note(id?'Event updated.':'Event created.',true);await refresh();};
 $('admins-list').addEventListener('click',async e=>{
 const status=e.target.closest('[data-admin-status]');if(status){try{await callApi({action:'set_admin_status',user_id:status.dataset.adminStatus,is_active:status.dataset.active==='true'});note('Admin status updated.',true);await loadAdmins();}catch(err){note(err.message);}}
 const remove=e.target.closest('[data-delete-admin]');if(remove){const target=admins.find(x=>x.user_id===remove.dataset.deleteAdmin);if(!target)return;$('delete-admin-user-id').value=target.user_id;$('delete-admin-confirm').value='';$('delete-admin-expected').textContent='Type: DELETE '+target.email;$('delete-admin-confirm').dataset.expected='DELETE '+target.email;$('delete-admin-submit').disabled=true;$('delete-admin-dialog').showModal();}

 const revoke=e.target.closest('[data-revoke]');if(revoke){try{await callApi({action:'revoke_invitation',invitation_id:revoke.dataset.revoke});note('Invitation revoked.',true);await loadAdmins();}catch(err){note(err.message);}}
 const reassign=e.target.closest('[data-reassign]');if(reassign){const a=admins.find(x=>x.user_id===reassign.dataset.reassign);if(!a)return;$('reassign-user-id').value=a.user_id;$('reassign-college').innerHTML='<option value="">Select active college</option>'+colleges.filter(c=>c.is_active).map(c=>'<option value="'+c.id+'">'+esc(c.name)+'</option>').join('');$('reassign-college').value=a.college_id||'';$('reassign-dialog').showModal();}
 });
 $('maintenance-form').onsubmit=async e=>{e.preventDefault();const button=$('save-maintenance'),status=$('maintenance-status');button.disabled=true;status.textContent='Saving…';try{const {data,error}=await sb.rpc('set_platform_maintenance_mode',{p_enabled:$('maintenance-enabled').checked});if(error)throw error;if(data!==$('maintenance-enabled').checked)throw new Error('The saved setting could not be confirmed.');status.textContent=data?'Maintenance mode configured as enabled. Public traffic is unchanged.':'Maintenance mode configured as disabled.';note('Maintenance setting saved and audited.',true);}catch(_){status.textContent='Could not save maintenance setting. Confirm your AAL2 session and Phase 6 migration.';note('Maintenance setting was not confirmed.');}finally{button.disabled=false;}};
 $('refresh-analytics').onclick=refresh;
 $('growth-period').onchange=loadStudentGrowthAnalytics;$('growth-range').onchange=loadStudentGrowthAnalytics;
 $('feature-college-select').onchange=renderCollegeFeatures;
 $('feature-controls').addEventListener('change',e=>{const input=e.target.closest('[data-feature-key]');if(input)saveCollegeFeature(input.dataset.featureKey,input.checked);});
 $('refresh-features').onclick=loadCollegeFeatures;
 $('refresh-audit').onclick=loadAudit;$('audit-search').oninput=renderAudit;$('audit-action-filter').onchange=loadAudit;$('audit-target-filter').onchange=loadAudit;$('refresh-security').onclick=()=>{loadSecurity();loadCollegeMfaPolicies();};
 $('college-mfa-policy-list').addEventListener('change',e=>{const input=e.target.closest('[data-college-mfa]');if(input)saveCollegeMfaPolicy(input.dataset.collegeMfa,input.checked);});$('refresh-system-health').onclick=loadSystemHealth;
 if(!await checkAccess())return;
 try{await refresh();go('overview');}catch(err){note(err.message||'Could not load platform data.');}
}
async function refresh(){await loadBase();if(currentView==='colleges')renderColleges();if(currentView==='admins')await loadAdmins();if(currentView==='events')renderEvents();}
document.addEventListener('DOMContentLoaded',init);
})();