(function(){
'use strict';
const $=id=>document.getElementById(id);const sb=window.sb;let currentUser=null;
function notice(message,kind){const el=$('queue-notice');el.hidden=false;el.textContent=message;el.className='notice notice-'+(kind||'info');}
function node(tag,className,text){const el=document.createElement(tag);if(className)el.className=className;if(text!=null)el.textContent=text;return el;}
async function loadQueue(){
 const list=$('verification-list');list.replaceChildren(node('p','muted','Loading requests…'));
 const {data,error}=await sb.rpc('get_college_verification_queue');
 if(error){list.replaceChildren(node('div','verification-empty','Could not load the verification queue. Check that the Phase 4 migration has been applied.'));notice(error.message||'Queue unavailable.','error');return;}
 if(!data?.length){list.replaceChildren(node('div','verification-empty','No pending college verification requests.'));return;}
 list.replaceChildren();
 for(const item of data){
  const card=node('article','verification-card');
  const head=node('div','verification-head');
  const title=node('div');title.append(node('strong','',item.student_name||'Hapn student'));title.append(node('div','verification-meta',item.college_name+' · '+new Date(item.created_at).toLocaleString()));
  const email=node('div','verification-meta',item.college_email);
  head.append(title,email);card.append(head);
  if(item.student_note)card.append(node('div','verification-note',item.student_note));
  const actions=node('div','verification-actions');
  const note=document.createElement('textarea');note.maxLength=1000;note.placeholder='Optional note for the student';
  const approve=node('button','btn btn-primary','Approve');approve.type='button';
  const reject=node('button','btn btn-danger','Reject');reject.type='button';
  async function review(approved,button){
   button.disabled=true;
   try{
    const {data:result,error:rpcError}=await sb.rpc('review_college_verification_request',{p_request_id:item.request_id,p_approve:approved,p_admin_note:note.value.trim()||null});
    if(rpcError)throw rpcError;
    if(!result?.success)throw new Error('The request could not be reviewed.');
    notice('Request '+(approved?'approved':'rejected')+'.','success');await loadQueue();
   }catch(error){notice(error.message||'Could not review this request.','error');button.disabled=false;}
  }
  approve.addEventListener('click',()=>review(true,approve));reject.addEventListener('click',()=>review(false,reject));
  actions.append(note,approve,reject);card.append(actions);list.append(card);
 }
}
async function init(){
 if(!sb){$('gate').textContent=window.CE?.setupProblem?.()||'Supabase unavailable.';return;}
 const {data,error}=await sb.auth.getSession();
 if(error||!data.session){location.replace('login.html');return;}
 const {data:auth,error:authError}=await sb.auth.getUser();if(authError||!auth.user){await sb.auth.signOut();location.replace('login.html');return;}
 currentUser=auth.user;
 const {data:profile,error:profileError}=await sb.from('profiles').select('role,college_id,is_active').eq('user_id',currentUser.id).maybeSingle();
 if(profileError||!profile||!profile.is_active||!['college_admin','super_admin'].includes(profile.role)){$('gate').textContent='Access denied. Active College Admin or Super Admin permission is required.';return;}
 let mfaRequired=true;
 if(profile.role==='college_admin'){
  const policy=await sb.rpc('is_my_college_admin_mfa_required');
  if(policy.error||typeof policy.data!=='boolean'){$('gate').textContent='Could not verify your college MFA policy. Please reload.';return;}
  mfaRequired=policy.data;
 }
 if(mfaRequired){
  const {data:assurance,error:assuranceError}=await sb.auth.mfa.getAuthenticatorAssuranceLevel();
  if(assuranceError||assurance.currentLevel!=='aal2'){location.replace('/admin/mfa.html?next='+encodeURIComponent(location.pathname));return;}
 }
 $('admin-email').textContent=currentUser.email||'';$('gate').hidden=true;$('admin-content').hidden=false;
 $('logout-btn').addEventListener('click',async()=>{await sb.auth.signOut();location.replace('login.html');});
 $('refresh-queue').addEventListener('click',loadQueue);await loadQueue();
}
document.addEventListener('DOMContentLoaded',init);
})();