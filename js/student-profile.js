(function(){
'use strict';
const $=id=>document.getElementById(id);
const sb=window.sb;
let user=null,profile=null,colleges=[],legacyProfileSchema=false;
function notice(message,kind){
 const el=$('account-notice');if(!el)return;
 el.textContent=message;el.className='account-notice show'+(kind?' '+kind:'');
}
function setBusy(id,busy,label){
 const b=$(id);if(!b)return;
 if(busy){b.disabled=true;b.dataset.oldText=b.textContent;b.textContent=label||'Please wait…';}
 else{b.disabled=false;if(b.dataset.oldText){b.textContent=b.dataset.oldText;delete b.dataset.oldText;}}
}
function avatarUrl(path){
 if(!path)return '/assets/images/pwa-icon.svg';
 return sb.storage.from('profile-avatars').getPublicUrl(path).data.publicUrl;
}
function paintStatus(){
 const box=$('verification-status');
 if(!box||!profile)return;
 if(profile.college_email_verified&&profile.verified_campus_badge){
  box.className='account-status verified';
  box.innerHTML='<strong>Verified Campus Student ✓</strong>Your college email has been verified. Your campus badge is active.';
  $('college-email').value=profile.college_email||'';
  $('manual-email').value=profile.college_email||'';
  $('college-email').disabled=true;
  $('send-verification').disabled=true;
  $('manual-submit').disabled=true;
 }else{
  box.className='account-status pending';
  box.innerHTML='<strong>College verification pending</strong>'+(profile.college_id?'Your college is selected, but your campus status is not verified yet.':'Choose your college, then verify your college email or request admin review.');
  $('college-email').disabled=false;
  $('send-verification').disabled=!profile.college_id;
  $('manual-submit').disabled=!profile.college_id;
 }
}
async function refreshProfile(){
 const core=await sb.from('profiles')
  .select('user_id,email,full_name,role,is_active,college_id')
  .eq('user_id',user.id).maybeSingle();
 if(core.error)throw core.error;
 if(!core.data){
  const pending=new Error('Your student profile has not been provisioned yet. Hapn account setup is awaiting the required profile database migration. Your sign-in is safe; please try again later.');
  pending.code='PROFILE_PROVISIONING_PENDING';throw pending;
 }
 if(core.data.role!=='student'||!core.data.is_active){throw new Error('Your student profile is not available. Please contact Hapn support.');}
 const optional=await sb.from('profiles')
  .select('phone,department,graduation_year,bio,avatar_path,college_email,college_email_verified,verified_campus_badge,campus_verified_at,verification_method')
  .eq('user_id',user.id).maybeSingle();
 legacyProfileSchema=Boolean(optional.error&&optional.error.code==='42703');
 if(optional.error&&!legacyProfileSchema)throw optional.error;
 profile={...core.data,...(optional.data||{})};
 if(legacyProfileSchema){
  Object.assign(profile,{phone:null,department:null,graduation_year:null,bio:null,avatar_path:null,college_email:null,college_email_verified:false,verified_campus_badge:false,campus_verified_at:null,verification_method:null});
  ['phone','department','graduation-year','bio','avatar-file','college-email','manual-email','send-verification','manual-submit'].forEach(id=>{const el=$(id);if(el)el.disabled=true;});
 }else{
  ['phone','department','graduation-year','bio','avatar-file'].forEach(id=>{const el=$(id);if(el)el.disabled=false;});
 }
 $('full-name').value=profile.full_name||'';
 $('phone').value=profile.phone||'';
 $('department').value=profile.department||'';
 $('graduation-year').value=profile.graduation_year||'';
 $('bio').value=profile.bio||'';
 $('account-email').value=profile.email||user.email||'';
 $('profile-display-name').textContent=profile.full_name||'Hapn student';
 $('avatar-preview').src=avatarUrl(profile.avatar_path);
 if(profile.college_id)$('college-select').value=profile.college_id;
 $('college-email').value=profile.college_email||'';
 $('manual-email').value=profile.college_email||'';
 paintStatus();
 if(legacyProfileSchema){['phone','department','graduation-year','bio','avatar-file','college-select','college-email','manual-email','send-verification','manual-submit'].forEach(id=>{const el=$(id);if(el)el.disabled=true;});}
}
async function loadColleges(){
 const {data,error}=await sb.from('colleges').select('id,name').eq('is_active',true).order('name');
 if(error)throw error;
 colleges=data||[];
 if(!colleges.length){$('college-select').innerHTML='<option value="">No active colleges are available right now.</option>';$('college-select').disabled=true;return;}
 $('college-select').disabled=false;
 $('college-select').innerHTML='<option value="">Choose your college</option>'+colleges.map(c=>'<option value="'+c.id+'">'+window.CE.esc(c.name)+'</option>').join('');
 if(profile?.college_id)$('college-select').value=profile.college_id;
}
async function loadManualStatus(){
 try{
  const {data,error}=await sb.rpc('get_my_college_verification_request');
  if(error||!data?.length)return;
  const latest=data[0];
  if(latest.status==='pending'){
   $('verification-status').className='account-status pending';
   $('verification-status').innerHTML='<strong>Manual review in progress</strong>Your request has been sent to your college admin. You will see the result here.';
   $('manual-submit').disabled=true;
  }else if(latest.status==='rejected'&&profile&&!profile.college_email_verified){
   notice('Your previous manual verification request was not approved. '+(latest.admin_note||'You can update your details and submit a new request.'),'error');
  }
  else if(latest.status==='cancelled'&&profile&&!profile.college_email_verified){
   notice(latest.admin_note||'Your previous verification request was closed because your college or verification status changed. You can submit a new request if needed.','info');
  }
 }catch(_){}
}
async function saveProfile(event){
 event.preventDefault();setBusy('save-profile',true,'Saving…');
 try{
  const fullName=$('full-name').value.trim(),phone=$('phone').value.trim(),department=$('department').value.trim();
  const year=$('graduation-year').value?Number($('graduation-year').value):null,bio=$('bio').value.trim();
  if(fullName.length<2||fullName.length>100)throw new Error('Enter your full name (2–100 characters).');
  if(phone.length>24||department.length>120||bio.length>500)throw new Error('One or more fields exceed the allowed length.');
  if(year!==null&&(!Number.isInteger(year)||year<2000||year>2100))throw new Error('Enter a valid graduation year.');
  const changes=legacyProfileSchema
   ? {full_name:fullName}
   : {full_name:fullName,phone:phone||null,department:department||null,graduation_year:year,bio:bio||null};
  const {data:updated,error}=await sb.from('profiles').update(changes).eq('user_id',user.id).select('user_id').maybeSingle();
  if(error)throw error;
  if(!updated)throw new Error('Your profile was not updated. Refresh the page and try again.');
  await refreshProfile();
  notice(legacyProfileSchema?'Your name was saved. Other profile fields will unlock after the Hapn profile database update.':'Your profile has been saved.','success');
 }catch(error){notice(error.message||'Could not save your profile.','error');}
 finally{setBusy('save-profile',false);}
}
async function changeCollege(){
 const next=$('college-select').value||null;
 if(next===profile.college_id)return;
 $('college-select').disabled=true;
 try{
  const {data:updated,error}=await sb.from('profiles').update({college_id:next}).eq('user_id',user.id).select('user_id').maybeSingle();
  if(error)throw error;
  if(!updated)throw new Error('Your college selection was not saved. Refresh the page and try again.');
  await refreshProfile();
  if(window.HapnCollegeSelection){
   await window.HapnCollegeSelection.ready;
   window.HapnCollegeSelection.set(next||'');
  }else{
   try{if(next)localStorage.setItem('hapn_selected_college_id',next);else localStorage.removeItem('hapn_selected_college_id');}catch(_){}
   try{document.cookie='hapn_college_id='+(next?encodeURIComponent(next):'')+'; Path=/; Max-Age='+(next?31536000:0)+'; SameSite=Lax; Secure';}catch(_){}
  }
  notice('College updated. Any previous campus verification has been reset. Verify your new college to restore your badge.','success');
 }catch(error){$('college-select').value=profile.college_id||'';notice(error.message||'Could not update your college.','error');}
 finally{$('college-select').disabled=false;paintStatus();}
}
async function sendVerification(event){
 event.preventDefault();
 if(!profile?.college_id){notice('Choose your college first.','error');return;}
 setBusy('send-verification',true,'Sending verification email…');
 try{
  const requestedNext=new URL(location.href).searchParams.get('next')||'/profile/';
  const returnTo=requestedNext.startsWith('/connect/board/')?requestedNext:'/profile/';
  const {data,error}=await sb.functions.invoke('college-verification',{body:{action:'request',college_id:profile.college_id,college_email:$('college-email').value.trim().toLowerCase(),return_to:returnTo}});
  if(error)throw error;
  if(!data?.success)throw new Error(data?.error||'Could not send verification email.');
  notice(data.message||'Verification link sent. Check your college inbox.','success');
 }catch(error){
  let serverMessage='';
  try{
   if(error?.context&&typeof error.context.json==='function'){
    const payload=await error.context.json();serverMessage=payload?.error||'';
   }
  }catch(_){}
  notice((serverMessage||error.message||'Could not send verification email.')+' You can use manual verification if your college domain is not configured.','error');
 }finally{setBusy('send-verification',false);paintStatus();}
}
async function requestManual(event){
 event.preventDefault();
 if(!profile?.college_id){notice('Choose your college first.','error');return;}
 setBusy('manual-submit',true,'Submitting request…');
 try{
  const email=$('manual-email').value.trim().toLowerCase(),note=$('student-note').value.trim();
  const {data,error}=await sb.rpc('request_manual_college_verification',{p_college_email:email,p_student_note:note||null});
  if(error)throw error;
  notice('Manual verification request submitted. Your assigned College Admin will review it.','success');
 }catch(error){notice(error.message||'Could not submit your manual verification request.','error');}
 finally{setBusy('manual-submit',false);await loadManualStatus();}
}
async function uploadAvatar(event){
 if(legacyProfileSchema){notice('Photo uploads are temporarily unavailable until the Hapn profile database update is activated.','error');event.target.value='';return;}
 const file=event.target.files?.[0];if(!file)return;
 try{
  if(!['image/jpeg','image/png','image/webp'].includes(file.type))throw new Error('Upload a JPG, PNG or WebP image.');
  if(file.size>2*1024*1024)throw new Error('Your avatar must be 2 MB or smaller.');
  const ext=file.type==='image/jpeg'?'jpg':file.type==='image/png'?'png':'webp';
  const path=user.id+'/'+crypto.randomUUID()+'.'+ext;
  const {error:uploadError}=await sb.storage.from('profile-avatars').upload(path,file,{cacheControl:'3600',upsert:false,contentType:file.type});
  if(uploadError)throw uploadError;
  const previous=profile.avatar_path;
  const {data:updated,error:updateError}=await sb.from('profiles').update({avatar_path:path}).eq('user_id',user.id).select('user_id').maybeSingle();
  if(updateError||!updated){await sb.storage.from('profile-avatars').remove([path]);throw updateError||new Error('Your profile photo was not saved. Refresh the page and try again.');}
  if(previous&&previous!==path)await sb.storage.from('profile-avatars').remove([previous]).catch(()=>{});
  await refreshProfile();notice('Profile photo updated.','success');
 }catch(error){notice(error.message||'Could not upload your profile photo.','error');}
 finally{event.target.value='';}
}
function disableProfileControls(){
 ['save-profile','full-name','phone','department','graduation-year','bio','avatar-file','college-select','college-email','manual-email','student-note','send-verification','manual-submit'].forEach(id=>{
  const el=$(id);if(el)el.disabled=true;
 });
}
function showProvisioningPending(error){
 disableProfileControls();
 const box=$('verification-status');
 if(box){
  box.className='account-status pending';
  box.textContent='Student profile setup is still pending. Your Hapn sign-in is safe. The profile database update must finish before you can edit profile details or verify your college.';
 }
 notice(error?.message||'Your student profile is not ready yet. Your sign-in is safe; please try again shortly.','info');
}

async function loadProfileRegistrations(){
 const root=$('profile-registrations');if(!root||!user)return;
 root.innerHTML='<p class="account-small">Loading your registrations…</p>';
 try{
  const [registrations,attendance]=await Promise.all([
   sb.rpc('my_event_registrations'),
   sb.rpc('my_event_attendance')
  ]);
  if(registrations.error)throw registrations.error;
  const rows=Array.isArray(registrations.data)?registrations.data:[];
  const attended=new Set((attendance.error?[]:(attendance.data||[])).map(x=>x.event_id));
  if(!rows.length){root.innerHTML='<div style="padding:16px 0"><strong>No event registrations yet</strong><p class="account-small" style="margin:5px 0 12px">Events you register for will appear here.</p><a class="account-btn light" href="/events/" style="display:inline-flex;align-items:center;text-decoration:none">Explore events</a></div>';return;}
  root.innerHTML='<div style="display:grid;gap:10px">'+rows.slice(0,4).map(row=>{
   const active=row.registration_status==='registered';
   const date=row.event_date?new Date(row.event_date+'T12:00:00').toLocaleDateString(undefined,{day:'numeric',month:'short',year:'numeric'}):'Date to be announced';
   return '<article style="display:flex;align-items:center;justify-content:space-between;gap:12px;padding:12px 0;border-top:1px solid #e7e9ee;flex-wrap:wrap"><div style="min-width:0;flex:1"><strong>'+window.CE.esc(row.event_title||'Campus event')+'</strong><p class="account-small" style="margin-top:4px">'+window.CE.esc(date)+' · '+window.CE.esc(row.event_venue||'Venue to be announced')+'</p></div><div style="display:flex;gap:7px;align-items:center;flex-wrap:wrap"><span class="account-small">'+(active?'Confirmed':'Cancelled')+(attended.has(row.event_id)?' · Checked in':'')+'</span><a class="account-btn light" href="/event/?id='+encodeURIComponent(row.event_id)+'" style="text-decoration:none;display:inline-flex;align-items:center;min-height:36px;padding:7px 11px">View</a></div></article>';
  }).join('')+'</div>'+(rows.length>4?'<p class="account-small" style="margin-top:10px">Showing 4 of '+rows.length+' registrations.</p>':'');
 }catch(error){
  root.innerHTML='<p class="account-small">Your registrations could not be loaded right now. Open <a href="/my-registrations/">My Registrations</a> to retry.</p>';
  console.warn('Profile registrations unavailable:',error);
 }
}

async function init(){
 if(!sb){notice(window.CE?.setupProblem?.()||'Hapn account service is unavailable.','error');return;}
 const {data,error}=await sb.auth.getSession();
 if(error||!data.session){location.replace('/login/?next='+encodeURIComponent(location.pathname+location.search+location.hash));return;}
 user=data.session.user;
 const {data:verified,error:authError}=await sb.auth.getUser();
 if(authError||!verified.user){
  // A stale session on this browser must not revoke sessions on the user's other devices.
  await sb.auth.signOut({scope:'local'});
  location.replace('/login/?next='+encodeURIComponent(location.pathname+location.search+location.hash));
  return;
 }
 user=verified.user;

 // Keep logout available even when a profile migration or college query is pending.
 // Local logout clears this browser only; the all-device action revokes every session.
 $('logout-btn').addEventListener('click',async()=>{
  const button=$('logout-btn');
  button.disabled=true;button.textContent='Signing out…';
  try{
   const {error:signOutError}=await sb.auth.signOut({scope:'local'});
   if(signOutError)throw signOutError;
   location.replace('/');
  }catch(error){
   button.disabled=false;button.textContent='Log out';
   notice('Could not sign out on this device. Please try again.','error');
  }
 });
 $('logout-all-devices-btn')?.addEventListener('click',async()=>{
  const button=$('logout-all-devices-btn');
  if(!window.confirm('Sign out of Hapn on all devices, including this one?'))return;
  button.disabled=true;button.textContent='Signing out everywhere…';
  try{
   const {error:signOutError}=await sb.auth.signOut({scope:'global'});
   if(signOutError)throw signOutError;
   location.replace('/');
  }catch(error){
   button.disabled=false;button.textContent='Sign out all devices';
   notice('Could not sign out all devices. Please try again.','error');
  }
 });

 let collegeLoadError=null;
 try{
  // Load the college catalogue independently; a missing profile row must not
  // leave the selector stuck forever on "Loading colleges…".
  await loadColleges();
 }catch(error){
  collegeLoadError=error;
  const select=$('college-select');
  if(select)select.innerHTML='<option value="">Colleges could not be loaded. Please refresh.</option>';
 }
 try{
  await refreshProfile();
  if(!collegeLoadError)await loadManualStatus();
  await loadProfileRegistrations();
 }catch(error){
  if(error?.code==='PROFILE_PROVISIONING_PENDING'){
   showProvisioningPending(error);
  }else{
   disableProfileControls();
   notice(error.message||'Could not load your student profile.','error');
  }
  if(collegeLoadError)notice('College list could not be loaded. '+(collegeLoadError.message||'Please refresh and try again.'),'error');
  return;
 }

 $('profile-form').addEventListener('submit',saveProfile);
 $('college-select').addEventListener('change',changeCollege);
 $('college-email-form').addEventListener('submit',sendVerification);
 $('manual-verification-form').addEventListener('submit',requestManual);
 $('avatar-file').addEventListener('change',uploadAvatar);
 if(collegeLoadError){
  $('college-select').disabled=true;
  notice('Your profile loaded, but the college list could not be loaded. '+(collegeLoadError.message||'Please refresh and try again.'),'error');
 }
 if(legacyProfileSchema)notice('Your account is using the older profile schema. Basic profile access is available; additional fields and college verification will unlock after the pending database update.','info');
}
document.addEventListener('DOMContentLoaded',init);
})();