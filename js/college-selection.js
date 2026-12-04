(function(){
'use strict';
const KEY='hapn_selected_college_id',COOKIE='hapn_college_id';
let colleges=[],selected='',loading=false,failed=false,attempt=0;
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
    select.insertAdjacentElement('afterend',button);button.addEventListener('click',()=>load(true));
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
function getClient(){
  if(window.sbPublic)return window.sbPublic;
  const cfg=window.CE_CONFIG||{};
  if(window.supabase?.createClient&&cfg.SUPABASE_URL&&cfg.SUPABASE_ANON_KEY){
    // Isolated anonymous client: college discovery must not inherit a signed-in admin's tenant context.
    window.sbPublic=window.supabase.createClient(cfg.SUPABASE_URL,cfg.SUPABASE_ANON_KEY,{
      auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,storageKey:'hapn-public-college-list'}
    });
    return window.sbPublic;
  }
  return null;
}
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function fetchColleges(){
  let lastError;
  for(let n=0;n<3;n++){
    const client=getClient();
    if(!client){
      const detail=window.CE?.setupProblem?.()||'The public college service is not ready yet.';
      lastError=new Error(detail);
    }else{
      try{
        let timer;
        const query=client.from('colleges').select('id,name').eq('is_active',true).order('name');
        const timeout=new Promise((_,reject)=>{timer=setTimeout(()=>reject(new Error('College list request timed out')),15000)});
        let result;
        try{result=await Promise.race([query,timeout])}finally{clearTimeout(timer)}
        if(result?.error)throw result.error;
        if(!Array.isArray(result?.data)||!result.data.length)throw new Error('No active colleges were returned by Supabase.');
        return result.data;
      }catch(error){lastError=error;console.warn('College list request attempt '+(n+1)+' failed.',error)}
    }
    if(n<2)await wait(700*(n+1));
  }
  throw lastError||new Error('College list could not be loaded.');
}
async function load(force){
  if(loading||(!force&&colleges.length))return;
  loading=true;failed=false;attempt++;
  selected=read();
  nodes().forEach(n=>{n.disabled=true;n.innerHTML='<option value="">Loading colleges…</option>'});
  const s=status();if(s)s.textContent='Loading available colleges…';
  try{
    colleges=await fetchColleges();
    // VGU is the initial default only. A saved college or a later user choice always wins.
    const saved=read();
    const savedExists=colleges.some(c=>c.id===saved);
    const defaultVgu=colleges.find(c=>/\bVGU\b|Vivekananda Global University/i.test(c.name));
    selected=savedExists?saved:(saved?'':(defaultVgu?.id||''));
    if(selected&&!savedExists)persist(selected);
    nodes().forEach(n=>{
      n.innerHTML='<option value="">Choose your college</option>'+colleges.map(c=>'<option value="'+esc(c.id)+'">'+esc(c.name)+'</option>').join('');
      n.disabled=false;n.value=selected;
      if(!n.dataset.collegeBound){n.dataset.collegeBound='1';n.addEventListener('change',()=>api.set(n.value));}
    });
    failed=false;paint();
  }catch(error){
    console.error('College list load failed after retries.',error);
    showFailure(error?.message?.includes('timed out')?'College list timed out — tap Retry':'College list unavailable. Check your connection and retry.');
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