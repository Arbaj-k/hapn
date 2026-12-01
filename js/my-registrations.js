(function(){
'use strict';
const $=id=>document.getElementById(id);
const sb=window.sb;
const esc=value=>window.CE?.esc?window.CE.esc(value):String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
function notice(message,kind){const el=$('registrations-notice');el.textContent=message;el.className='account-notice show'+(kind?' '+kind:'');}
function isMissingRegistrationsRpc(error){const message=String(error?.message||'');return error?.code==='PGRST202'||(/schema cache/i.test(message)&&/my_event_registrations/i.test(message))||(/could not find the function/i.test(message)&&/my_event_registrations/i.test(message));}
function formatDate(value){if(!value)return 'Date to be announced';const d=new Date(value+'T12:00:00');return Number.isNaN(d.getTime())?value:d.toLocaleDateString(undefined,{day:'numeric',month:'short',year:'numeric'});}
function render(rows,attendanceRows){
 const attendanceByEvent=new Map((attendanceRows||[]).map(item=>[item.event_id,item]));
 const root=$('registrations-list');
 if(!rows.length){root.innerHTML='<div class="registrations-empty"><strong>No registrations yet</strong><p>When you register for an event on Hapn, it will appear here.</p><a class="account-btn" href="/events/">Explore events</a></div>';return;}
 root.innerHTML=rows.map(row=>{
  const active=row.registration_status==='registered';
  const title=esc(row.event_title||'Campus event');
  const date=formatDate(row.event_date)+(row.event_end_date?' – '+formatDate(row.event_end_date):'');
  const attendance=attendanceByEvent.get(row.event_id);
  const poster=row.event_poster_url?'<img src="'+esc(row.event_poster_url)+'" alt="" loading="lazy">':'<div class="registration-poster-placeholder">H</div>';
  return '<article class="registration-card"><div class="registration-poster">'+poster+'</div><div class="registration-copy"><div class="registration-status '+(active?'is-active':'is-cancelled')+'">'+(active?'Confirmed':'Cancelled')+'</div>'+(attendance?'<div class="registration-status is-active">Checked in</div>':'')+'<h3>'+title+'</h3><p>'+esc(date)+'</p><p>'+esc(row.event_venue||'Venue to be announced')+'</p><div class="registration-actions"><a class="account-btn light" href="/event/?id='+encodeURIComponent(row.event_id)+'">View event</a>'+(active&&!attendance?'<a class="account-btn light" href="/attendance/">Event check-in</a>':'')+(active?'<button class="account-btn secondary" type="button" data-cancel="'+esc(row.event_id)+'">Cancel registration</button>':'')+'</div></div></article>';
 }).join('');
}
async function load(){
 const root=$('registrations-list');root.innerHTML='<p class="account-small">Loading your registrations…</p>';
 try{
  const {data:userData,error:userError}=await sb.auth.getUser();
  if(userError)throw userError;
  if(!userData?.user){location.replace('/login/?next='+encodeURIComponent('/my-registrations/'));return;}
  const [registrations,attendance]=await Promise.all([
   sb.rpc('my_event_registrations'),
   sb.rpc('my_event_attendance')
  ]);
  if(registrations.error)throw registrations.error;
  render(Array.isArray(registrations.data)?registrations.data:[],attendance.error?[]:(Array.isArray(attendance.data)?attendance.data:[]));
 }catch(error){
  if(isMissingRegistrationsRpc(error)){
   root.innerHTML='<div class="registrations-empty"><strong>My Registrations is temporarily unavailable</strong><p>Hapn event-registration services are not enabled on the database yet. Your sign-in is safe. Please try again after the database update.</p><a class="account-btn" href="/events/">Explore events</a></div>';
   notice('Event registration services are awaiting a database update.','error');
   return;
  }
  root.innerHTML='<p class="account-small">We could not load your registrations. Please refresh and try again.</p>';notice(error?.message||'Could not load registrations.','error');
 }
}
async function cancel(eventId,button){
 if(!window.confirm('Cancel your registration for this event? The seat will be released.'))return;
 button.disabled=true;button.textContent='Cancelling…';
 try{
  const {data,error}=await sb.rpc('cancel_event_registration',{p_event_id:eventId});
  if(error)throw error;
  if(data!==true)throw new Error('Your registration was not cancelled.');
  notice('Your registration has been cancelled.','success');await load();
 }catch(error){notice(error?.message||'Could not cancel this registration.','error');button.disabled=false;button.textContent='Cancel registration';}
}
$('registrations-list').addEventListener('click',event=>{
 const button=event.target.closest('[data-cancel]');if(button)cancel(button.dataset.cancel,button);
});
$('refresh-registrations').addEventListener('click',load);
$('logout-btn').addEventListener('click',async()=>{await sb.auth.signOut();location.replace('/');});
load();
})();