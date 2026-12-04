(function(){
'use strict';
const $=id=>document.getElementById(id);
const sb=window.sb;
let user=null,profile=null,colleges=[],legacyProfileSchema=false;
function showAccess(message, destination, retry=false){
 const gate=$('student-profile-access');
 if(!gate)return;
 gate.replaceChildren();
 const panel=document.createElement('section');panel.className='account-panel';
 const heading=document.createElement('h1');heading.textContent='Student profile access';
 const copy=document.createElement('p');copy.textContent=message;
 panel.append(heading,copy);
 if(destination){
  const link=document.createElement('a');link.className='account-btn';link.href=destination.href;link.textContent=destination.label;panel.append(link);
 }
 if(retry){
  const button=document.createElement('button');button.type='button';button.className='account-btn light';button.textContent='Try again';
  button.addEventListener('click',()=>location.reload());panel.append(button);
 }
 gate.replaceChildren(panel);gate.hidden=false;
}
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

function updateProfileCompletion(){
 const progress=$('profile-completion-progress');
 const value=$('profile-completion-value');
 const message=$('profile-completion-message');
 if(!progress||!value||!message)return;
 const checks=[
  {done:Boolean(($('full-name')?.value||'').trim()),label:'Add your name'},
  {done:Boolean(profile?.avatar_path),label:'Upload a profile photo'},
  {done:Boolean($('college-select')?.value||profile?.college_id),label:'Choose your college'},
  {done:Boolean(($('department')?.value||'').trim()),label:'Add your department'},
  {done:Boolean(($('bio')?.value||'').trim()),label:'Write a short bio'}
 ];
 const completed=checks.filter(item=>item.done).length;
 const percent=Math.round(completed/checks.length*100);
 progress.value=percent;
 progress.textContent=percent+'%';
 progress.setAttribute('aria-valuetext',percent+'% complete');
 value.textContent=percent+'%';
 const remaining=checks.filter(item=>!item.done).map(item=>item.label);
 message.textContent=remaining.length?remaining.join(' · '):'Your profile is complete. Campus verification is managed separately.';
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
  .select('user_id,email,full_name,role,is_active,college_id,public_id')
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
 const sharePanel=$('public-profile-share');
 if(sharePanel)sharePanel.hidden=!profile.public_id;
 $('avatar-preview').onerror=()=>{$('avatar-preview').src='/assets/images/pwa-icon.svg';};
 $('avatar-preview').src=avatarUrl(profile.avatar_path);
 if(profile.college_id)$('college-select').value=profile.college_id;
 $('college-email').value=profile.college_email||'';
 $('manual-email').value=profile.college_email||'';
 paintStatus();
 updateProfileCompletion();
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
  profile.full_name=fullName;
  profile.phone=legacyProfileSchema?profile.phone:(phone||null);
  profile.department=legacyProfileSchema?profile.department:(department||null);
  profile.graduation_year=legacyProfileSchema?profile.graduation_year:year;
  profile.bio=legacyProfileSchema?profile.bio:(bio||null);
  $('profile-display-name').textContent=fullName;
  notice(legacyProfileSchema?'Your name was saved. Other profile fields will unlock after the Hapn profile database update.':'Your profile has been saved.','success');
 }catch(error){notice(error.message||'Could not save your profile.','error');}
 finally{setBusy('save-profile',false);}
}
async function changeCollege(){
 const previous=profile.college_id||null;
 const next=$('college-select').value||null;
 if(next===previous)return;
 $('college-select').disabled=true;
 let persisted=false,refreshError=null,syncError=null;
 try{
  const {data:updated,error}=await sb.from('profiles').update({college_id:next}).eq('user_id',user.id).select('user_id').maybeSingle();
  if(error)throw error;
  if(!updated)throw new Error('Your college selection was not saved. Refresh the page and try again.');
  persisted=true;
  // The database trigger resets college verification on a college change.
  // Reflect the committed selection locally before any optional refresh/sync.
  profile.college_id=next;
  profile.college_email_verified=false;
  profile.verified_campus_badge=false;
  profile.campus_verified_at=null;
  profile.verification_method=null;
  $('college-select').value=next||'';
  $('college-email').disabled=false;
  $('send-verification').disabled=!next;
  $('manual-submit').disabled=!next;
  try{await refreshProfile();}catch(error){refreshError=error;}
  try{
   if(window.HapnCollegeSelection){
    await window.HapnCollegeSelection.ready;
    window.HapnCollegeSelection.set(next||'');
   }else{
    try{if(next)localStorage.setItem('hapn_selected_college_id',next);else localStorage.removeItem('hapn_selected_college_id');}catch(error){syncError=error;}
    try{document.cookie='hapn_college_id='+(next?encodeURIComponent(next):'')+'; Path=/; Max-Age='+(next?31536000:0)+'; SameSite=Lax; Secure';}catch(error){syncError=syncError||error;}
   }
  }catch(error){
   syncError=error;
   // Keep the database as the source of truth; never roll back the visible
   // college selection after the database has already confirmed the update.
   try{if(next)localStorage.setItem('hapn_selected_college_id',next);else localStorage.removeItem('hapn_selected_college_id');}catch(_){}
  }
  if(refreshError||syncError){
   notice('College saved. Some profile or campus selection details could not refresh; reload this page to sync them.','info');
  }else{
   notice('College updated. Any previous campus verification has been reset. Verify your new college to restore your badge.','success');
  }
 }catch(error){
  if(!persisted)$('college-select').value=previous||'';
  notice(error.message||'Could not update your college.','error');
 }finally{
  $('college-select').disabled=false;
  paintStatus();
 }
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
 const input=event.target;
 if(legacyProfileSchema){notice('Photo uploads are temporarily unavailable until the Hapn profile database update is activated.','error');input.value='';return;}
 const file=input.files?.[0];if(!file)return;
 input.disabled=true;
 let uploadedPath=null;
 try{
  if(!['image/jpeg','image/png','image/webp'].includes(file.type))throw new Error('Upload a JPG, PNG or WebP image.');
  if(file.size>2*1024*1024)throw new Error('Your avatar must be 2 MB or smaller.');
  if(!window.crypto?.randomUUID)throw new Error('Secure photo upload is unavailable in this browser. Please update your browser and try again.');
  const ext=file.type==='image/jpeg'?'jpg':file.type==='image/png'?'png':'webp';
  const path=user.id+'/'+crypto.randomUUID()+'.'+ext;
  uploadedPath=path;
  const {error:uploadError}=await sb.storage.from('profile-avatars').upload(path,file,{cacheControl:'3600',upsert:false,contentType:file.type});
  if(uploadError)throw uploadError;
  const previous=profile.avatar_path;
  const {data:updated,error:updateError}=await sb.from('profiles').update({avatar_path:path}).eq('user_id',user.id).select('user_id').maybeSingle();
  if(updateError||!updated)throw updateError||new Error('Your profile photo was not saved. Refresh the page and try again.');
  // Update the local profile immediately after the database confirms the new path.
  // A subsequent profile reload must not turn a successful upload into a false error.
  profile.avatar_path=path;
  $('avatar-preview').src=avatarUrl(path);
  updateProfileCompletion();
  uploadedPath=null;
  if(previous&&previous!==path){
   const {error:removeError}=await sb.storage.from('profile-avatars').remove([previous]);
   if(removeError)console.warn('Previous profile avatar could not be removed:',removeError);
  }
  notice('Profile photo updated.','success');
 }catch(error){
  if(uploadedPath){
   const {error:cleanupError}=await sb.storage.from('profile-avatars').remove([uploadedPath]);
   if(cleanupError)console.warn('Unlinked avatar cleanup failed:',cleanupError);
  }
  notice(error.message||'Could not upload your profile photo.','error');
 }finally{
  input.value='';
  input.disabled=legacyProfileSchema;
 }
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



async function sharePublicProfile(){
 const status=$('public-profile-share-status');
 const button=$('share-public-profile');
 if(!profile?.public_id){if(status)status.textContent='Public profile link is not available yet.';return;}
 const url=new URL('/student/',location.origin);
 url.searchParams.set('id',profile.public_id);
 const link=url.toString();
 if(button){button.disabled=true;button.textContent='Copying…';}
 try{
  if(navigator.clipboard?.writeText){
   await navigator.clipboard.writeText(link);
   if(status)status.textContent='Profile link copied. You can share it with classmates.';
  }else{
   const field=document.createElement('textarea');
   field.value=link;field.setAttribute('readonly','');
   field.style.position='fixed';field.style.opacity='0';
   document.body.appendChild(field);field.select();
   const copied=document.execCommand('copy');field.remove();
   if(!copied)throw new Error('Copy is unavailable in this browser.');
   if(status)status.textContent='Profile link copied. You can share it with classmates.';
  }
 }catch(error){
  if(status)status.textContent='Could not copy automatically. Your browser may block clipboard access.';
  notice('Could not copy your public profile link. Please try again or use a secure browser connection.','error');
 }finally{
  if(button){button.disabled=false;button.textContent='Copy public profile link';}
 }
}

async function init(){
 $('profile-retry')?.addEventListener('click',()=>location.reload());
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

 // Student routes must reject administrator identities before rendering any
 // profile content or starting student-only activity queries.
 const accessCheck=await sb.from('profiles').select('role,is_active').eq('user_id',user.id).maybeSingle();
 if(accessCheck.error){
  showAccess('We could not verify your account role. No student profile data has been loaded. Please try again later.',{href:'/login/',label:'Return to login'});
  return;
 }
 if(accessCheck.data?.role==='super_admin'&&accessCheck.data.is_active===true){
  location.replace('/admin/super-admin.html');return;
 }
 if(accessCheck.data?.role==='college_admin'&&accessCheck.data.is_active===true){
  location.replace('/admin/dashboard.html');return;
 }
 if(!accessCheck.data||accessCheck.data.role!=='student'||accessCheck.data.is_active!==true){
  showAccess('This page is only available to active student accounts. Your administrator account has not been changed.',{href:'/',label:'Back to Hapn'});
  return;
 }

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
  $('student-profile-access').hidden=true;
  document.querySelector('main.account-shell').hidden=false;
  document.querySelector('.account-skip-link').hidden=false;
  window.HapnStudentProfileAuthorized=true;
  window.dispatchEvent(new Event('hapn:student-profile-authorized'));
 }catch(error){
  if(error?.code==='PROFILE_PROVISIONING_PENDING'){
   showAccess(error.message||'Your student profile is still being set up. Please try again later.',{href:'/login/',label:'Return to login'},true);
  }else{
   showAccess(error.message||'Could not load your student profile. No profile data was displayed.',{href:'/',label:'Back to Hapn'});
  }
  if(collegeLoadError)notice('College list could not be loaded. '+(collegeLoadError.message||'Please refresh and try again.'),'error');
  return;
 }

 $('profile-form').addEventListener('submit',saveProfile);
 $('share-public-profile')?.addEventListener('click',sharePublicProfile);
 ['full-name','department','bio'].forEach(id=>$(id).addEventListener('input',updateProfileCompletion));
 $('college-select').addEventListener('change',()=>{updateProfileCompletion();changeCollege();});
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