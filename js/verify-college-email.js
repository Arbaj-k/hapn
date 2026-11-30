(async function(){
'use strict';
const el=document.getElementById('account-notice');
const show=(message,kind)=>{el.textContent=message;el.className='account-notice show'+(kind?' '+kind:'');};
const token=new URL(location.href).searchParams.get('token')||'';
history.replaceState(null,document.title,location.pathname);
if(!/^[0-9a-f]{64}$/.test(token)){show('This verification link is invalid. Request a new link from your Hapn profile.','error');return;}
if(!window.sb){show('Hapn account service is unavailable. Please try again later.','error');return;}
const {data,error}=await sb.auth.getSession();
if(error||!data.session){
 const next='/verify-college-email/?token='+encodeURIComponent(token);
 location.replace('/login/?next='+encodeURIComponent(next));return;
}
try{
 const {data:result,error:invokeError}=await sb.functions.invoke('college-verification',{body:{action:'confirm',token}});
 if(invokeError)throw invokeError;
 if(!result?.success)throw new Error(result?.error||'This verification link could not be confirmed.');
 show('Your college email is verified. Your campus badge is now active.','success');
 const returnPath=typeof result.return_path==='string'&&result.return_path.startsWith('/')&&!result.return_path.startsWith('//')?result.return_path:'/profile/?college_verified=1';
 setTimeout(()=>location.replace(returnPath),1200);
}catch(error){show(error.message||'This verification link is invalid, expired, or already used. Request a new link from your profile.','error');}
})();