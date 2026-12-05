(function(){
'use strict';
const $=id=>document.getElementById(id);
const sb=window.sb;
const page=document.body.dataset.accountPage||'';
function notice(message,kind){
 const el=$('account-notice');
 if(!el)return;
 el.textContent=message;
 el.className='account-notice show'+(kind?' '+kind:'');
}
function safeNext(value){
 try{
  const u=new URL(value||'/profile/',location.origin);
  if(u.origin!==location.origin||!u.pathname.startsWith('/')||u.pathname.startsWith('//'))return '/profile/';
  if(/^\/(?:login|signup|forgot-password)(?:\/|$)/.test(u.pathname))return '/profile/';
  return u.pathname+u.search+u.hash;
 }catch(_){return '/profile/';}
}
function getNext(){return safeNext(new URL(location.href).searchParams.get('next')||'/profile/');}
async function continueToNext(destination){
 const requested=safeNext(destination);
 const {data:{user},error:userError}=await sb.auth.getUser();
 if(userError||!user){notice('Your session could not be verified. Please sign in again.','error');return;}
 const {data:profile,error:profileError}=await sb.from('profiles')
  .select('role,is_active,college_id,college_email_verified').eq('user_id',user.id).maybeSingle();
 if(profileError||!profile){
  notice('Hapn could not verify your account role. No protected page has been opened. Please contact support if this continues.','error');return;
 }
 if(profile.is_active!==true){
  notice('This Hapn account is inactive. Please contact support.','error');return;
 }
 if(profile.role==='super_admin'){location.replace('/admin/super-admin-login.html');return;}
 if(profile.role==='college_admin'){location.replace('/admin/login.html');return;}
 if(profile.role!=='student'){
  notice('This login is not assigned to a student account. Please use the correct Hapn sign-in route.','error');return;
 }
 const next=requested.startsWith('/admin/')?'/profile/':requested;
 if(next.startsWith('/connect/board/')){
  if(!profile.college_email_verified||!profile.college_id){location.replace('/profile/?next='+encodeURIComponent(next));return;}
  const {data:member,error:memberError}=await sb.rpc('ensure_campus_member');
  if(memberError||!member){notice(memberError?.message||'Your campus membership could not be verified. Please try again.','error');return;}
 }
 location.replace(next);
}
function setBusy(button,busy,label){
 if(!button)return;
 button.disabled=busy;
 if(busy){button.dataset.oldText=button.textContent;button.textContent=label||'Please wait…';}
 else if(button.dataset.oldText){button.textContent=button.dataset.oldText;delete button.dataset.oldText;}
}
async function googleLogin(button){
 if(!sb){notice(window.CE?.setupProblem?.()||'Hapn account service is unavailable.','error');return;}
 setBusy(button,true,'Connecting to Google…');
 try{
  const redirectTo=location.origin+'/auth/callback/?next='+encodeURIComponent(getNext());
  const {error}=await sb.auth.signInWithOAuth({provider:'google',options:{redirectTo}});
  if(error)throw error;
 }catch(error){notice(error.message||'Google sign-in could not start.','error');setBusy(button,false);}
}
async function init(){
 if(!sb){notice(window.CE?.setupProblem?.()||'Hapn account service is unavailable.','error');return;}
 // Reuse an existing Supabase session instead of prompting an already signed-in
 // visitor to authenticate again. Protected destinations still enforce their own
 // profile/verification checks in continueToNext and on the destination itself.
 if(page==='login'||page==='signup'){
  try{
   const {data,error}=await sb.auth.getSession();
   if(error)throw error;
   if(data?.session){await continueToNext(getNext());return;}
  }catch(error){
   notice('We could not confirm your saved session. You can still sign in again.','error');
  }
 }
 if(page==='login'){
  $('google-login')?.addEventListener('click',e=>googleLogin(e.currentTarget));
  $('login-form')?.addEventListener('submit',async e=>{
   e.preventDefault();const button=$('login-submit');setBusy(button,true,'Signing in…');
   try{
    const {data,error}=await sb.auth.signInWithPassword({email:$('email').value.trim(),password:$('password').value});
    if(error)throw error;
    if(!data.user)throw new Error('Could not sign in. Please try again.');
    await continueToNext(getNext());
   }catch(error){notice(/invalid login credentials/i.test(error.message||'')?'Email or password is incorrect.':(error.message||'Sign-in failed.'),'error');setBusy(button,false);}
  });
 }
 if(page==='signup'){
  $('google-login')?.addEventListener('click',e=>googleLogin(e.currentTarget));
  $('signup-form')?.addEventListener('submit',async e=>{
   e.preventDefault();const button=$('signup-submit');setBusy(button,true,'Creating account…');
   try{
    const name=$('full-name').value.trim(),email=$('email').value.trim().toLowerCase(),password=$('password').value;
    if(name.length<2||name.length>100)throw new Error('Enter your full name (2–100 characters).');
    if(password.length<8)throw new Error('Use a password with at least 8 characters.');
    const {data,error}=await sb.auth.signUp({email,password,options:{data:{full_name:name},emailRedirectTo:location.origin+'/auth/callback/?next='+encodeURIComponent(getNext())}});
    if(error)throw error;
    if(data.session){await continueToNext(getNext());return;}
    notice('Your Hapn account is created. Check your email and confirm it, then sign in to complete your profile.','success');
    $('signup-form').reset();
    setBusy(button,false);
   }catch(error){notice(error.message||'Could not create your account.','error');setBusy(button,false);}
  });
 }
 if(page==='forgot'){
  const recovery=new URL(location.href).searchParams.get('recovery')==='1';
  $('reset-request')?.toggleAttribute('hidden',recovery);
  $('reset-password-form')?.toggleAttribute('hidden',!recovery);
  if(recovery){
   $('reset-password-form')?.addEventListener('submit',async e=>{
    e.preventDefault();const button=$('reset-password-submit');setBusy(button,true,'Updating password…');
    try{const {error}=await sb.auth.updateUser({password:$('new-password').value});if(error)throw error;notice('Password updated. You can continue to your profile.','success');setTimeout(()=>location.replace('/profile/'),900);}
    catch(error){notice(error.message||'Could not update your password.','error');setBusy(button,false);}
   });
  }else{
   $('reset-request')?.addEventListener('submit',async e=>{
    e.preventDefault();const button=$('reset-request-submit');setBusy(button,true,'Sending link…');
    try{
     const redirectTo=location.origin+'/auth/callback/?flow=recovery&next='+encodeURIComponent('/profile/');
     const {error}=await sb.auth.resetPasswordForEmail($('email').value.trim(),{redirectTo});
     if(error)throw error;
     notice('If the account exists, a password recovery link has been sent. Check your inbox and spam folder.','success');
    }catch(error){notice(error.message||'Could not send a recovery email.','error');}
    finally{setBusy(button,false);}
   });
  }
 }
 if(page==='callback'){
  try{
   const url=new URL(location.href),code=url.searchParams.get('code');
   const hash=new URLSearchParams(url.hash.replace(/^#/,''));
   const authError=url.searchParams.get('error_description')||url.searchParams.get('error')||hash.get('error_description')||hash.get('error');
   if(authError)throw new Error(authError);
   if(code){const {error}=await sb.auth.exchangeCodeForSession(code);if(error)throw error;}
   else if(hash.get('access_token')&&hash.get('refresh_token')){
    const {error}=await sb.auth.setSession({access_token:hash.get('access_token'),refresh_token:hash.get('refresh_token')});if(error)throw error;
   }
   const {data,error}=await sb.auth.getSession();if(error)throw error;
   if(!data.session)throw new Error('The sign-in link could not establish a session. Please try again.');
   const flow=url.searchParams.get('flow');
   if(flow==='recovery'){location.replace('/forgot-password/?recovery=1');return;}
   await continueToNext(getNext());
  }catch(error){notice(error.message||'Authentication could not be completed.','error');const link=$('callback-login');if(link)link.href='/login/';}
 }
}
document.addEventListener('DOMContentLoaded',init);
})();