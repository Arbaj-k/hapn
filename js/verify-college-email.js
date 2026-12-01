(async function(){
'use strict';
const el=document.getElementById('account-notice');
const show=(message,kind)=>{el.textContent=message;el.className='account-notice show'+(kind?' '+kind:'');};
const TOKEN_KEY='hapn-college-verification-token';
const params=new URL(location.href).searchParams;
const tokenFromUrl=params.get('token')||'';
if(tokenFromUrl)sessionStorage.setItem(TOKEN_KEY,tokenFromUrl);
history.replaceState(null,document.title,location.pathname);
const token=sessionStorage.getItem(TOKEN_KEY)||'';
if(!/^[0-9a-f]{64}$/.test(token)){sessionStorage.removeItem(TOKEN_KEY);show('This verification link is invalid. Request a new link from your Hapn profile.','error');return;}
if(!window.sb){show('Hapn account service is unavailable. Please try again later.','error');return;}
const {data,error}=await sb.auth.getSession();
if(error||!data.session){
 location.replace('/login/?next='+encodeURIComponent('/verify-college-email/'));return;
}
try{
 const {data:result,error:invokeError}=await sb.functions.invoke('college-verification',{body:{action:'confirm',token}});
 if(invokeError)throw invokeError;
 if(!result?.success)throw new Error(result?.error||'This verification link could not be confirmed.');
 sessionStorage.removeItem(TOKEN_KEY);
 show('Your college email is verified. Your campus badge is now active.','success');
 const returnPath=result.return_path==='/profile/'||result.return_path==='/connect/board/'?result.return_path:'/profile/?college_verified=1';
 setTimeout(()=>location.replace(returnPath),1200);
}catch(error){
 let message=error.message||'This verification link is invalid, expired, or already used. Request a new link from your profile.';
 // Supabase FunctionsHttpError exposes the Edge Function JSON response on context.
 // Surface the actionable server message instead of the generic non-2xx wrapper.
 try{
  if(error?.context&&typeof error.context.json==='function'){
   const payload=await error.context.json();
   if(typeof payload?.error==='string'&&payload.error.trim())message=payload.error;
  }
 }catch(_){}
 if(/invalid|expired|already used|not found/i.test(message))sessionStorage.removeItem(TOKEN_KEY);
 show(message,'error');
}
})();