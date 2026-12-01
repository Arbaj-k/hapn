(function(){
'use strict';
const KEY='hapn_selected_college_id',COOKIE='hapn_college_id';
let colleges=[],selected='',loading=false,failed=false;
const nodes=()=>[...document.querySelectorAll('[data-college-selector]')];
const status=()=>document.getElementById('college-preference-status');
function read(){
  try{const v=localStorage.getItem(KEY);if(v)return v}catch(_){}
  try{const m=document.cookie.match(new RegExp('(?:^|; )'+COOKIE+'=([^;]*)'));if(m)return decodeURIComponent(m[1])}catch(_){}
  return '';
}
function persist(value){
  selected=value||'';
  try{if(selected)localStorage.setItem(KEY,selected);else localStorage.removeItem(KEY)}catch(e){console.warn('College preference local storage unavailable',e)}
  try{document.cookie=COOKIE+'='+encodeURIComponent(selected)+'; Path=/; Max-Age='+(selected?31536000:0)+'; SameSite=Lax; Secure'}catch(_){}
}
const esc=s=>String(s||'').replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
function retryControl(){
  const select=nodes()[0];if(!select)return;
  let button=document.getElementById('college-retry-load');
  if(!button){
    button=document.createElement('button');button.type='button';button.id='college-retry-load';
    button.textContent='Retry';button.setAttribute('aria-label','Retry loading college list');
    button.style.cssText='margin-inline-start:8px;min-height:36px;padding:6px 12px;border:1px solid #cbd5e1;border-radius:8px;background:#fff;color:#24324a;font:600 13px system-ui;cursor:pointer';
    select.insertAdjacentElement('afterend',button);
    button.addEventListener('click',()=>load(true));
  }
  button.hidden=!failed;
}
function paint(){
  const name=colleges.find(c=>c.id===selected)?.name;
  nodes().forEach(n=>{if(colleges.length)n.value=selected});
  const s=status();
  if(s)s.textContent=name?'Saved on this device':failed?'College list unavailable. Check your connection and retry.':'Choose your college once';
  retryControl();
}
function showFailure(message){
  failed=true;
  nodes().forEach(n=>{n.innerHTML='<option value="">'+esc(message)+'</option>';n.value='';n.disabled=false});
  paint();
}
async function load(force){
  if(loading||(!force&&colleges.length))return;
  loading=true;failed=false;selected=read();
  nodes().forEach(n=>{n.disabled=true;n.innerHTML='<option value="">Loading colleges…</option>'});
  const s=status();if(s)s.textContent='Loading available colleges…';
  try{
    if(!window.CE?.configured||!window.sbPublic){
      showFailure('College service is not configured');
      console.error('College selector: Supabase public client is unavailable.',window.CE?.setupProblem?.()||'Missing public client');
      return;
    }
    const request=window.sbPublic.from('colleges').select('id,name').eq('is_active',true).order('name');
    let timer;
    const timeout=new Promise((_,reject)=>{timer=setTimeout(()=>reject(new Error('College list request timed out after 12 seconds')),12000)});
    let result;
    try{result=await Promise.race([request,timeout])}finally{clearTimeout(timer)}
    const {data,error}=result||{};
    if(error)throw error;
    if(!Array.isArray(data)||!data.length)throw new Error('No active colleges were returned. Check the colleges table SELECT policy and active records.');
    colleges=data;
    const exists=colleges.some(c=>c.id===selected);
    if(!exists)selected='';
    nodes().forEach(n=>{
      n.innerHTML='<option value="">Choose your college</option>'+colleges.map(c=>'<option value="'+esc(c.id)+'">'+esc(c.name)+'</option>').join('');
      n.disabled=false;n.value=selected;
      if(!n.dataset.collegeBound){
        n.dataset.collegeBound='1';
        n.addEventListener('change',()=>api.set(n.value));
      }
    });
    failed=false;paint();
  }catch(error){
    console.warn('College list load failed.',error);
    showFailure(error?.message?.includes('timed out')?'College list timed out — tap Retry':'Could not load colleges — tap Retry');
  }finally{loading=false;retryControl()}
}
const api={
  ready:null,
  get:()=>selected||read(),
  getName:()=>colleges.find(c=>c.id===(selected||read()))?.name||'',
  getColleges:()=>colleges.slice(),
  set:value=>{
    if(value&&!colleges.some(c=>c.id===value))return false;
    persist(value);paint();
    document.dispatchEvent(new CustomEvent('hapn:collegechange',{detail:{collegeId:selected}}));
    return true;
  },
  change:()=>api.set(''),
  reload:()=>load(true)
};
window.HapnCollegeSelection=api;
api.ready=load(false);
window.addEventListener('online',()=>{if(failed)load(true)});
document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible'&&failed)load(true)});
})();