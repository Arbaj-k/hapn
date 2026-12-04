(function(){
'use strict';
if(location.pathname.startsWith('/admin/'))return;
const sb=window.sb;
function addStyles(){
 if(document.getElementById('hapn-student-header-style'))return;
 const style=document.createElement('style');style.id='hapn-student-header-style';
 style.textContent='.student-header-menu{position:relative;flex:0 0 auto;margin-left:10px;z-index:60}.student-header-trigger{width:40px;height:40px;border:1px solid #e4e6eb;border-radius:50%;background:#f3f5ff;color:#20243a;display:grid;place-items:center;font:800 13px Inter,system-ui,sans-serif;cursor:pointer;overflow:hidden}.student-header-trigger img{width:100%;height:100%;object-fit:cover}.student-header-popover{position:absolute;right:0;top:calc(100% + 10px);width:220px;padding:7px;background:#fff;border:1px solid #e5e7eb;border-radius:14px;box-shadow:0 16px 38px rgba(10,20,40,.16);display:none}.student-header-menu.open .student-header-popover{display:grid;gap:2px}.student-header-popover a,.student-header-popover button{display:block;width:100%;padding:10px 11px;border:0;border-radius:9px;background:transparent;color:#171717;text-align:left;text-decoration:none;font:650 13px Inter,system-ui,sans-serif;cursor:pointer}.student-header-popover a:hover,.student-header-popover button:hover{background:#f1f3f8}.student-header-popover .student-header-email{padding:9px 11px 10px;color:#737985;font-size:11px;overflow-wrap:anywhere;border-bottom:1px solid #eceef2;margin-bottom:3px}@media(max-width:767px){.student-header-menu{margin-left:8px}.student-header-trigger{width:38px;height:38px}}';
 document.head.appendChild(style);
}
async function init(){
 if(window.__hapnStudentHeaderStarted)return;
 window.__hapnStudentHeaderStarted=true;
 const header=document.querySelector('.site-header .header-inner, .header .header-inner, .hapn-global-bar, .sidebar .brand');
 if(!header||!sb?.auth)return;
 try{
  const {data,error}=await sb.auth.getSession();if(error||!data.session?.user)return;
  const user=data.session.user;
  // Student profile fields are read only after the Phase 4 profile migration is active.
  const {data:profile,error:profileError}=await sb.from('profiles').select('role,full_name,is_active').eq('user_id',user.id).maybeSingle();
  if(profileError||!profile||profile.role!=='student'||!profile.is_active)return;
  // Keep the header working before the Phase 4 avatar column is activated.
  const {data:avatarProfile,error:avatarError}=await sb.from('profiles').select('avatar_path').eq('user_id',user.id).maybeSingle();
  profile.avatar_path=avatarError?null:avatarProfile?.avatar_path||null;
  // Public IDs are optional until Phase 4 is activated.
  const {data:publicProfile}=await sb.from('profiles').select('public_id').eq('user_id',user.id).maybeSingle();
  addStyles();
  const menu=document.createElement('div');menu.className='student-header-menu';
  const trigger=document.createElement('button');trigger.type='button';trigger.className='student-header-trigger';trigger.setAttribute('aria-label','Open student account menu');trigger.setAttribute('aria-expanded','false');
  const initials=(profile.full_name||user.email||'H').trim().split(/\s+/).slice(0,2).map(s=>s[0]||'').join('').toUpperCase();
  if(profile.avatar_path){
   const img=document.createElement('img');
   img.src=sb.storage.from('profile-avatars').getPublicUrl(profile.avatar_path).data.publicUrl;
   img.alt='';
   trigger.appendChild(img);
  }else{
   trigger.textContent=initials||'H';
  }
  const pop=document.createElement('div');pop.className='student-header-popover';pop.setAttribute('aria-label','Student account');
  const email=document.createElement('div');email.className='student-header-email';email.textContent=profile.full_name||user.email||'Hapn student';pop.appendChild(email);
  const links=[['Profile','/profile/'],...(publicProfile?.public_id?[['View public profile','/student/?id='+encodeURIComponent(publicProfile.public_id)]]:[]),['My Registrations','/my-registrations/'],['Event Check-in','/attendance/'],['Campus Board','/connect/board/'],['Anonchat','/chat/'],['Account Settings','/profile/#account-settings']];
  for(const [label,href] of links){const a=document.createElement('a');a.href=href;a.textContent=label;pop.appendChild(a);}
  const logout=document.createElement('button');logout.type='button';logout.textContent='Log out';logout.addEventListener('click',async()=>{logout.disabled=true;try{const {error}=await sb.auth.signOut({scope:'local'});if(error)throw error;location.replace('/');}catch(_){logout.disabled=false;if(window.CE?.toast)window.CE.toast('Could not log out on this device. Please try again.','error');else logout.textContent='Try again';}});pop.appendChild(logout);
  menu.append(trigger,pop);header.appendChild(menu);
  trigger.addEventListener('click',()=>{const open=!menu.classList.contains('open');menu.classList.toggle('open',open);trigger.setAttribute('aria-expanded',String(open));});
  document.addEventListener('click',event=>{if(!menu.contains(event.target)){menu.classList.remove('open');trigger.setAttribute('aria-expanded','false');}});
  document.addEventListener('keydown',event=>{if(event.key==='Escape'){menu.classList.remove('open');trigger.setAttribute('aria-expanded','false');}});
 }catch(error){console.warn('[Hapn] Student header could not load:',error?.message||'unknown');}
}
if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init,{once:true});else init();
})();