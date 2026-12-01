(function(){
'use strict';
const sb=window.sb;
const $=id=>document.getElementById(id);
const publicId=new URL(location.href).searchParams.get('id')||'';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
function initials(value){return String(value||'Hapn student').trim().split(/\s+/).slice(0,2).map(part=>part[0]||'').join('').toUpperCase()||'H';}
function showUnavailable(){
 $('loading').classList.add('hidden');
 $('profile-card').classList.add('hidden');
 $('not-found').classList.remove('hidden');
}
async function init(){
 if(!uuid.test(publicId)||!sb){showUnavailable();return;}
 try{
  const {data:profile,error}=await sb.from('public_profiles')
   .select('id,full_name,avatar_url,college_id,department,bio,verified_campus_badge')
   .eq('id',publicId).maybeSingle();
  if(error)throw error;
  if(!profile){showUnavailable();return;}
  let collegeName='Hapn Campus';
  if(profile.college_id){
   const {data:college,error:collegeError}=await sb.from('colleges')
    .select('name').eq('id',profile.college_id).maybeSingle();
   if(!collegeError&&college?.name)collegeName=college.name;
  }
  const name=String(profile.full_name||'Hapn student');
  $('name').textContent=name;
  $('college').textContent=collegeName;
  const avatar=$('avatar');
  if(profile.avatar_url){
   const url=sb.storage.from('profile-avatars').getPublicUrl(profile.avatar_url).data.publicUrl;
   const image=document.createElement('img');image.src=url;image.alt='';image.loading='lazy';
   image.onerror=()=>{avatar.replaceChildren();avatar.textContent=initials(name);};
   avatar.replaceChildren(image);
  }else{
   avatar.textContent=initials(name);
  }
  if(profile.verified_campus_badge)$('verified').classList.remove('hidden');
  if(profile.department){
   $('department').textContent=profile.department;
   $('department-section').classList.remove('hidden');
  }
  if(profile.bio){
   $('bio').textContent=profile.bio;
   $('bio-section').classList.remove('hidden');
  }
  $('loading').classList.add('hidden');
  $('profile-card').classList.remove('hidden');
 }catch(error){
  console.warn('[Hapn] Public student profile unavailable:',error?.message||'unknown');
  showUnavailable();
 }
}
init();
})();