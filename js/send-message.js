(function(){
'use strict';
const $=id=>document.getElementById(id),form=$('inbox-form'),status=$('inbox-status'),button=$('send-button');
const params=new URLSearchParams(location.search),sourceType=['event_report','campus_post_report'].includes(params.get('source'))?params.get('source'):'message',sourceId=params.get('id')||null,sourceLabel=params.get('label')||'',esc=s=>String(s||'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const TURNSTILE_SITEKEY='0x4AAAAAAGZcszvUjRbQM44Q'; // Existing Cloudflare Managed widget: Hapn Public Contact Form.
let turnstileWidget=null,turnstileToken='',submissionInFlight=false,submissionAttempted=false,memorySubmissionKey='';
function note(text,error){status.hidden=false;status.className='inbox-status'+(error?' error':'');status.textContent=text;}
function submissionKeyFor(){
 if(memorySubmissionKey)return memorySubmissionKey;
 try{
  const saved=sessionStorage.getItem('hapn_inbox_submission');
  if(saved&&/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(saved)){
   memorySubmissionKey=saved;return saved;
  }
 }catch(_){}
 const key=crypto.randomUUID();memorySubmissionKey=key;
 try{sessionStorage.setItem('hapn_inbox_submission',key);}catch(_){}
 return key;
}
function clearSubmissionKey(){
 memorySubmissionKey='';
 try{sessionStorage.removeItem('hapn_inbox_submission');}catch(_){}
}
function hasSubmissionKey(){
 if(memorySubmissionKey)return true;
 try{return !!sessionStorage.getItem('hapn_inbox_submission');}catch(_){return false;}
}
function resetChallenge(){turnstileToken='';button.disabled=true;if(turnstileWidget!==null&&window.turnstile)window.turnstile.reset(turnstileWidget);}
function mountTurnstile(){
 if(!TURNSTILE_SITEKEY){note('Security verification is not configured yet. Please try again later.',true);button.disabled=true;return;}
 if(!window.turnstile||turnstileWidget!==null)return;
 const target=$('turnstile-widget');if(!target)return;
 try{
  turnstileWidget=window.turnstile.render(target,{
   sitekey:TURNSTILE_SITEKEY,action:'hapn_contact',theme:'auto',
   callback(token){turnstileToken=token;button.disabled=false;},
   'expired-callback'(){resetChallenge();note('Security check expired. Please complete it again.',true);},
   'error-callback'(){resetChallenge();note('Security check could not load. Please refresh and try again.',true);}
  });
 }catch(_){note('Security check could not load. Please refresh and try again.',true);}
}
const turnstileScript=document.getElementById('turnstile-api');
if(turnstileScript)turnstileScript.addEventListener('load',mountTurnstile);
if(sourceType==='event_report')$('form-lead').textContent='Report an incorrect, outdated or concerning detail about this Hapn event. Your report will be sent to the relevant college administrator.';
if(sourceType==='campus_post_report')$('form-lead').textContent='Report a concern about this Campus Board post. Your report will be sent to the post owner’s college administrator.';
async function init(){
 if(!window.sb||!window.sbPublic){note(window.CE?.setupProblem?.()||'Hapn is temporarily unavailable. Please try again.',true);button.disabled=true;return;}
 mountTurnstile();
 let colleges,error;({data:colleges,error}=await sbPublic.from('colleges').select('id,name').eq('is_active',true).order('name'));
 if(error||!colleges?.length){$('college').innerHTML='<option value="">College list unavailable</option>';note('We could not load the college list. Please refresh and try again.',true);button.disabled=true;return;}
 $('college').innerHTML='<option value="">Choose your college</option>'+colleges.map(c=>'<option value="'+esc(c.id)+'">'+esc(c.name)+'</option>').join('');
 try{const requested=params.get('college'),saved=localStorage.getItem('hapn_selected_college_id');if(requested&&colleges.some(c=>c.id===requested))$('college').value=requested;else if(saved&&colleges.some(c=>c.id===saved))$('college').value=saved;}catch(_){}
 const {data:{user}}=await sb.auth.getUser().catch(()=>({data:{user:null}}));
 if(user){
  const {data:m}=await sb.from('campus_members').select('full_name,email,college_id').eq('user_id',user.id).maybeSingle();
  const full=(m?.full_name||user.user_metadata?.full_name||user.user_metadata?.name||'').trim().split(/\s+/);
  if(!full[0]){const {data:profile}=await sb.from('profiles').select('full_name,college_id,email').eq('user_id',user.id).maybeSingle();if(profile?.full_name)full.push(...profile.full_name.trim().split(/\s+/));if(profile?.college_id)$('college').value=profile.college_id;}
  if(full[0])$('first-name').value=full.shift();
  if(full.length)$('last-name').value=full.join(' ');
  $('email').value=m?.email||user.email||'';
  if(m?.college_id)$('college').value=m.college_id;
  const {data:p}=await sb.from('campus_member_private').select('whatsapp_phone').eq('user_id',user.id).maybeSingle();
  if(p?.whatsapp_phone)$('phone').value=p.whatsapp_phone;
 }
 form.addEventListener('input',()=>{if(hasSubmissionKey()&&!submissionInFlight){clearSubmissionKey();submissionAttempted=false;}});
 form.addEventListener('change',()=>{if(hasSubmissionKey()&&!submissionInFlight){clearSubmissionKey();submissionAttempted=false;}});
 form.addEventListener('submit',async e=>{
  e.preventDefault();
  if(submissionInFlight)return;
  if(!turnstileToken){note('Please complete the security check before sending.',true);button.disabled=true;return;}
  submissionInFlight=true;submissionAttempted=true;button.disabled=true;button.textContent='Sending…';status.hidden=true;
  try{
   const requestPayload={
    p_college_id:$('college').value||null,p_first_name:$('first-name').value.trim(),p_last_name:$('last-name').value.trim(),
    p_email:$('email').value.trim(),p_phone:$('phone').value.trim()||null,p_message:$('message').value.trim(),
    p_source_type:sourceType,p_source_id:sourceId,p_source_label:sourceLabel||null
   };
   requestPayload.p_idempotency_key=submissionKeyFor();
   requestPayload.turnstile_token=turnstileToken;
   const {data,error}=await sb.functions.invoke('submit-hapn-inbox',{body:requestPayload});
   if(error)throw error;
   if(!data?.success)throw new Error(data?.error||'Could not submit your message.');
   clearSubmissionKey();submissionAttempted=false;form.reset();$('college').value='';note('Your message has been sent. Thank you for contacting Hapn.');window.scrollTo({top:0,behavior:'smooth'});
  }catch(err){if(err?.context?.status===409){clearSubmissionKey();submissionAttempted=false;}note(err.message||'Could not send your message. Please try again.',true);}
  finally{submissionInFlight=false;button.textContent='Send Message';resetChallenge();}
 });
}
init().catch(()=>note('Could not load the message form. Please refresh.',true));
})();
