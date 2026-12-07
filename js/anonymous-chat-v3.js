(function(){

const cfg=window.CE_CONFIG;
if(!cfg||!cfg.SUPABASE_URL||!cfg.SUPABASE_ANON_KEY){const n=document.getElementById("connectionNotice");if(n)n.textContent="Chat configuration did not load. Check js/config.js.";throw new Error("Hapn chat config missing");}
if(!window.supabase||typeof window.supabase.createClient!=="function"){const n=document.getElementById("connectionNotice");if(n)n.textContent="Chat library failed to load. Check your connection and reload.";throw new Error("Supabase JS library missing");}
let supabase=window.sb||null;
let currentUser=null, nickname="", currentRoom="campus", channel=null, sending=false, privateConversation=null, matchTimer=null, privateEndTimer=null, matching=false, isSearching=false, typingTimer=null, typingHideTimer=null, replyTo=null;
const blockedUsers=new Set();
const roomIds={group:"group",help:"help"};
// Cache room controls before any room-selection handler can call setRoomView.
const communityTools=document.getElementById('communityTools'),communityList=document.getElementById('communityList'),postTitle=document.getElementById('postTitle'),postBody=document.getElementById('postBody'),publishPost=document.getElementById('publishPost'),communityFeedToolbar=document.getElementById('communityFeedToolbar'),openCreatePost=document.getElementById('openCreatePost');
nickname='';
const rooms={
 campus:{title:'Campus Lounge',description:'Random private one-to-one chat',icon:'🏫',messages:[['BlueMango','Anyone going to the next campus fest?'],['You','I’m thinking about it! What time does it start?']]},
 group:{title:'Group Chat',description:'Everyone in one shared room',icon:'👥',messages:[['QuietComet','Welcome to the group chat 👋'],['BlueMango','Keep it friendly and include everyone.']]},
 help:{title:'Ask the Community',description:'Questions, help and advice',icon:'🙋',messages:[['CuriousPanda','Any tips for preparing for the first hackathon?'],['HelpfulFox','Start with a small idea and find teammates with different skills.']]}
};
document.querySelectorAll('.room').forEach(button=>button.addEventListener('click',async()=>{
 const key=button.dataset.room,room=rooms[key];if(!window.location.pathname.startsWith('/chat/room/')){window.location.href='/chat/room/?room='+encodeURIComponent(key);return;} currentRoom=key;document.querySelector('.room-grid').hidden=true;document.querySelector('.section-heading').hidden=true;document.getElementById('chatLayout').hidden=false;document.getElementById('connectionNotice').hidden=false;
 document.querySelectorAll('.room').forEach(b=>{const active=b===button;b.classList.toggle('active',active);b.setAttribute('aria-pressed',String(active));const mark=b.querySelector('.check');if(mark)mark.remove();if(active){const check=document.createElement('span');check.className='check';check.textContent='✓';b.append(check)}});
 document.getElementById('roomTitle').textContent=room.title;const waName=document.getElementById('waRoomName');if(waName)waName.textContent=room.title;document.getElementById('roomDescription').textContent=room.description;document.getElementById('currentIcon').textContent=room.icon;
 const box=document.getElementById('messages');box.replaceChildren();const note=document.createElement('div');note.className='sample-note';note.textContent=currentUser?'Loading messages…':'Connecting to chat…';box.append(note);
 setRoomView();requestAnimationFrame(()=>{const panel=document.querySelector('.chat-card');if(panel){const top=panel.getBoundingClientRect().top+window.scrollY-12;window.scrollTo({top,behavior:'smooth'});}});if(currentUser){if(currentRoom==='help'){await closeChannel();await loadCommunity();}else if(currentRoom==='campus'){await leaveRandom();status.textContent='Ready for private matching';const box=document.getElementById('messages');box.replaceChildren();const n=document.createElement('div');n.className='sample-note';n.textContent='Campus Lounge is private. Press Start Chatting to be matched.';box.append(n);randomUi();}else{if(matchTimer||privateConversation){await leaveRandom();}else{await closeChannel();}await joinRoom();randomUi();}}
}));
const roomPageBack=document.getElementById('roomPageBack');if(roomPageBack)roomPageBack.addEventListener('click',()=>{window.location.href='/chat/';});
document.getElementById('backToRooms').addEventListener('click',()=>{window.location.href='/chat/';document.getElementById('chatLayout').hidden=true;document.getElementById('connectionNotice').hidden=true;document.querySelector('.room-grid').hidden=false;document.querySelector('.section-heading').hidden=false;window.scrollTo({top:0,behavior:'smooth'});});


document.getElementById('safetyInfo').addEventListener('click',()=>alert('Your chat nickname is assigned by Hapn and stays separate from your public display name. A temporary guest session is used for secure access, moderation and blocking. Your selected college is fixed for the session. Never share personal details. Report or block users who behave badly.'));
const manageBlocks=document.getElementById('manageBlocks');
const blockedUsersDialog=document.getElementById('blockedUsersDialog');
const blockedUsersList=document.getElementById('blockedUsersList');
const blockedUsersEmpty=document.getElementById('blockedUsersEmpty');
const closeBlockedUsers=document.getElementById('closeBlockedUsers');
async function renderBlockedUsers(){
 if(!currentUser){showNotice('Chat is still connecting. Please try again.');return;}
 blockedUsersList.replaceChildren();
 blockedUsersEmpty.hidden=true;
 const {data,error}=await supabase.from('chat_user_blocks').select('blocked_id,blocked_nickname').eq('blocker_id',currentUser.id).order('created_at',{ascending:true});
 if(error){showNotice('Your blocked list could not be loaded.');return;}
 if(!data?.length){blockedUsersEmpty.hidden=false;blockedUsersEmpty.textContent='You have not blocked anyone.';return;}
 for(const row of data){
  const item=document.createElement('div');item.className='blocked-user-item';
  const name=document.createElement('span');name.textContent=row.blocked_nickname||'Blocked user';
  const unblock=document.createElement('button');unblock.type='button';unblock.textContent='Unblock';unblock.setAttribute('aria-label','Unblock '+(row.blocked_nickname||'user'));
  unblock.addEventListener('click',async()=>{
   unblock.disabled=true;
   const result=await supabase.from('chat_user_blocks').delete().eq('blocker_id',currentUser.id).eq('blocked_id',row.blocked_id);
   if(result.error){unblock.disabled=false;showNotice('Could not unblock this user. Please try again.');return;}
   blockedUsers.delete(row.blocked_id);
   showNotice((row.blocked_nickname||'User')+' was unblocked.');
   await renderBlockedUsers();
   if(currentRoom==='help')await loadCommunity();else if(currentRoom==='campus'&&privateConversation)await joinPrivate();else if(currentRoom!=='campus')await joinRoom();
  });
  item.append(name,unblock);blockedUsersList.append(item);
 }
}
if(manageBlocks)manageBlocks.addEventListener('click',async()=>{
 if(!currentUser){showNotice('Chat is still connecting. Please try again.');return;}
 if(!blockedUsersDialog){showNotice('Blocked users controls are unavailable. Please reload.');return;}
 await renderBlockedUsers();
 if(typeof blockedUsersDialog.showModal==='function')blockedUsersDialog.showModal();
 else blockedUsersDialog.setAttribute('open','');
});
if(closeBlockedUsers)closeBlockedUsers.addEventListener('click',()=>blockedUsersDialog?.close?.());
const form=document.querySelector('.compose'), input=document.getElementById('message'), sendButton=document.getElementById('sendButton'), status=document.querySelector('.status');
input.disabled=true;sendButton.disabled=true;input.placeholder='Connecting to anonymous chat…';
let noticeTimer=null;
function showNotice(text){const notice=document.getElementById('connectionNotice');if(!notice)return;notice.textContent=text;notice.hidden=false;notice.setAttribute('role','status');notice.setAttribute('aria-live','polite');notice.classList.add('notice-toast');if(noticeTimer)clearTimeout(noticeTimer);noticeTimer=setTimeout(()=>{notice.hidden=true;noticeTimer=null;},4200);}
function showFeatureDisabled(){if(noticeTimer)clearTimeout(noticeTimer);noticeTimer=null;const notice=document.getElementById('connectionNotice');if(notice){notice.textContent='Anonymous Chat is currently disabled for your college by Hapn. Please contact your College Admin for more information.';notice.hidden=false;notice.setAttribute('role','alert');notice.setAttribute('aria-live','assertive');notice.classList.add('notice-toast');}const roomsGrid=document.querySelector('.room-grid'),heading=document.querySelector('.section-heading'),layout=document.getElementById('chatLayout');if(roomsGrid)roomsGrid.hidden=true;if(heading)heading.hidden=true;if(layout)layout.hidden=true;input.disabled=true;sendButton.disabled=true;startRandomButton.disabled=true;status.textContent='Unavailable';}
const piiPatterns=[/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/ig,/(?:\+?\d[\d\s().-]{7,}\d)/g,/(?:\b\d{10,12}\b)/g];
const adultPattern=/\b(?:porn|xxx|nudes?|naked pics?|sex chat|send nudes|blowjob|handjob|fuck(?:ing|ed)?|dick pic|pussy|cumshot|masturbat(?:e|ion)|hookup for sex)\b/i;
function containsPersonalDetails(text){return piiPatterns.some(re=>{re.lastIndex=0;return re.test(text);});}
function hasAdultTalk(text){return adultPattern.test(text);}
function protectText(el,text){const re=/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}|(?:\+?\d[\d\s().-]{7,}\d)|\b\d{10,12}\b/ig;let last=0,m;while((m=re.exec(text))){el.append(document.createTextNode(text.slice(last,m.index)));const span=document.createElement('span');span.className='sensitive-blur';span.textContent=m[0];span.title='Personal detail hidden for safety';el.append(span);last=re.lastIndex;}el.append(document.createTextNode(text.slice(last)));}
function checkSafeText(text){if(containsPersonalDetails(text)){showNotice('For your safety, don’t share phone numbers, email addresses or other personal contact details. Message not sent.');return false;}if(hasAdultTalk(text)){showNotice('Adult or sexual messages are not allowed in Hapn Chat. Message not sent.');return false;}return true;}
async function loadBlockedUsers(){
 try{
  const {data,error}=await supabase.from('chat_user_blocks').select('blocked_id').eq('blocker_id',currentUser.id);
  if(error)throw error;
  blockedUsers.clear();
  (data||[]).forEach(row=>blockedUsers.add(row.blocked_id));
 }catch(error){showNotice('Block list could not load. Chat is still available; blocking may require a refresh.');}
}
function addBlockControl(container,userId,displayName,privateMode){
 if(!userId||userId===currentUser?.id||blockedUsers.has(userId))return;
 const button=document.createElement('button');
 button.type='button';button.textContent='Block';button.setAttribute('aria-label','Block '+(displayName||'this user'));
 button.style.cssText='display:inline-block;margin:5px 0 0 10px;border:0;background:transparent;color:#8a5260;font-size:.75rem;text-decoration:underline;cursor:pointer';
 button.addEventListener('click',async()=>{
  if(!window.confirm('Block '+(displayName||'this user')+'? Their messages will be hidden and you will not be matched again.'))return;
  button.disabled=true;
  const {error}=await supabase.from('chat_user_blocks').insert({blocker_id:currentUser.id,blocked_id:userId,blocked_nickname:String(displayName||'Student').slice(0,20)});
  if(error){button.disabled=false;showNotice(error.code==='23505'?'This person is already blocked.':'Could not block this person. Please try again.');return;}
  blockedUsers.add(userId);
  document.querySelectorAll('[data-author-id]').forEach(node=>{if(node.dataset.authorId===userId)node.remove();});
  showNotice('User blocked. Their content is hidden and future random matches are prevented.');
  if(privateMode&&privateConversation){await leaveRandom();status.textContent='Chat ended';}
 });
 container.append(button);
}

document.addEventListener('visibilitychange',()=>{document.documentElement.classList.toggle('chat-hidden',document.hidden);});

const typingIndicator=document.getElementById('typingIndicator'),typingText=document.getElementById('typingText');
function showTyping(typing){if(!typingIndicator)return;if(typing){typingText.textContent='Someone is typing…';typingIndicator.hidden=false;if(typingHideTimer)clearTimeout(typingHideTimer);typingHideTimer=setTimeout(()=>typingIndicator.hidden=true,2200);}else{typingIndicator.hidden=true;if(typingHideTimer)clearTimeout(typingHideTimer);}}
function sendTyping(){if(!channel||currentRoom==='help'||!currentUser)return;channel.send({type:'broadcast',event:'typing',payload:{user_id:currentUser.id,typing:!!input.value.trim()}}).catch(()=>{});}
input.addEventListener('input',()=>{if(typingTimer)clearTimeout(typingTimer);sendTyping();typingTimer=setTimeout(()=>{if(channel&&currentUser)channel.send({type:'broadcast',event:'typing',payload:{user_id:currentUser.id,typing:false}}).catch(()=>{})},1200);});

function setRoomView(){const community=currentRoom==='help';document.body.classList.toggle('community-mode',community);if(communityTools)communityTools.hidden=!community||communityTools.dataset.open!=='true';if(communityList)communityList.hidden=!community;const messages=document.querySelector('.messages'),compose=document.querySelector('.compose');if(messages)messages.hidden=community;if(compose)compose.hidden=community;if(openCreatePost){openCreatePost.hidden=!community;}}
if(openCreatePost)openCreatePost.addEventListener('click',()=>{const isOpen=communityTools.dataset.open==='true';communityTools.dataset.open=String(!isOpen);openCreatePost.setAttribute('aria-expanded',String(!isOpen));openCreatePost.textContent='＋';setRoomView();if(!isOpen)postTitle.focus();});
document.addEventListener('click',e=>{const close=e.target.closest('#closeCreatePost');if(!close)return;e.preventDefault();e.stopPropagation();communityTools.dataset.open='false';communityTools.hidden=true;openCreatePost?.setAttribute('aria-expanded','false');setRoomView();});
const initialRoom=new URLSearchParams(window.location.search).get('room');if(initialRoom&&rooms[initialRoom]){const initialButton=document.querySelector('.room[data-room="'+initialRoom+'"]');if(initialButton)initialButton.click();}
function communityComment(c){if(blockedUsers.has(c.author_id))return null;const el=document.createElement('div');el.className='community-comment';el.dataset.authorId=c.author_id||'';addBlockControl(el,c.author_id,c.nickname||'Student',false);const meta=document.createElement('small');meta.textContent=(c.nickname||'Student')+' · '+new Date(c.created_at).toLocaleString([], {dateStyle:'medium',timeStyle:'short'});const body=document.createElement('div');protectText(body,c.body);el.append(meta,body);return el;}
async function loadCommunity(){setRoomView();communityList.scrollTop=0;communityList.replaceChildren();const loading=document.createElement('div');loading.className='community-empty';loading.textContent='Loading community posts…';communityList.append(loading);const {data:posts,error}=await supabase.from('chat_community_posts').select('id,author_id,nickname,title,body,created_at').is('deleted_at',null).order('created_at',{ascending:false}).limit(100);if(error){communityList.replaceChildren();const e=document.createElement('div');e.className='community-empty';e.textContent='Community posts could not load. Please reload or try again.';communityList.append(e);showNotice('Community is temporarily unavailable.');return;}communityList.replaceChildren();if(!posts.length){const e=document.createElement('div');e.className='community-empty';e.textContent='No posts yet. Be the first to ask for help or share advice 💙';communityList.append(e);return;}for(const p of posts){if(blockedUsers.has(p.author_id))continue;const card=document.createElement('article');card.className='community-post';card.dataset.authorId=p.author_id||'';const title=document.createElement('h3');title.textContent=p.title;const meta=document.createElement('div');meta.className='post-meta';meta.textContent=(p.nickname||'Student')+' · '+new Date(p.created_at).toLocaleString([], {dateStyle:'medium',timeStyle:'short'});const body=document.createElement('p');body.className='post-body';protectText(body,p.body);const actions=document.createElement('div');actions.className='community-post-actions';if(p.author_id!==currentUser.id)addBlockControl(actions,p.author_id,p.nickname||'Student',false);if(p.author_id===currentUser.id){const editPost=document.createElement('button');editPost.type='button';editPost.textContent='Edit';const deletePost=document.createElement('button');deletePost.type='button';deletePost.textContent='Delete';actions.append(editPost,deletePost);editPost.addEventListener('click',()=>{communityTools.dataset.open='true';setRoomView();postTitle.value=p.title;postBody.value=p.body;publishPost.textContent='Save changes';publishPost.dataset.editId=p.id;document.querySelector('.community-composer-head strong').textContent='Edit post';postTitle.focus();});deletePost.addEventListener('click',async()=>{if(!confirm('Delete this post?'))return;deletePost.disabled=true;const {error}=await supabase.from('chat_community_posts').delete().eq('id',p.id).eq('author_id',currentUser.id);deletePost.disabled=false;if(error){showNotice('Could not delete post. Check Supabase DELETE policy for the post author.');return;}card.remove();showNotice('Post deleted successfully.');});}const shareButton=document.createElement('button');shareButton.type='button';shareButton.textContent='↗ Share';shareButton.setAttribute('aria-label','Share post: '+p.title);shareButton.addEventListener('click',async()=>{const shareUrl=new URL(window.location.href);shareUrl.searchParams.set('room','help');shareUrl.hash='post-'+encodeURIComponent(p.id);const shareData={title:p.title,text:p.title+'\\n\\n'+p.body,url:shareUrl.toString()};try{if(navigator.share){await navigator.share(shareData);showNotice('Post shared.');}else if(navigator.clipboard&&navigator.clipboard.writeText){await navigator.clipboard.writeText(shareData.text+'\\n\\n'+shareData.url);showNotice('Post link copied.');}else{window.prompt('Copy this post link:',shareData.url);}}catch(err){if(err?.name!=='AbortError')showNotice('Could not share this post. Please try again.');}});actions.append(shareButton);const comments=document.createElement('div');comments.className='comment-list';comments.hidden=true;const {data:cs,error:ce}=await supabase.from('chat_community_comments').select('id,author_id,nickname,body,created_at').eq('post_id',p.id).is('deleted_at',null).order('created_at',{ascending:true}).limit(100);if(!ce&&cs?.length)cs.forEach(c=>{const item=communityComment(c);if(item)comments.append(item);});else if(!cs?.length){const no=document.createElement('small');no.style.color='var(--muted)';no.textContent='No comments yet — share helpful advice.';comments.append(no);}const commentToggle=document.createElement('button');commentToggle.type='button';commentToggle.className='comment-toggle';commentToggle.textContent='Comments ('+(cs?.length||0)+')';commentToggle.setAttribute('aria-expanded','false');commentToggle.addEventListener('click',()=>{const open=comments.hidden;comments.hidden=!open;form.hidden=!open;commentToggle.setAttribute('aria-expanded',String(open));});const form=document.createElement('form');form.className='comment-form';form.hidden=true;const input=document.createElement('input');input.maxLength=1000;input.placeholder='Write a helpful comment…';input.setAttribute('aria-label','Comment on '+p.title);const btn=document.createElement('button');btn.type='submit';btn.textContent='Comment';form.append(input,btn);form.addEventListener('submit',async e=>{e.preventDefault();const text=input.value.trim();if(!text)return;if(!checkSafeText(text))return;btn.disabled=true;const {error}=await supabase.from('chat_community_comments').insert({post_id:p.id,author_id:currentUser.id,nickname,body:text});btn.disabled=false;if(error){showNotice('Comment could not be posted. Please try again.');return;}input.value='';await loadCommunity();});actions.append(commentToggle);card.append(title,meta,body,actions,comments,form);communityList.append(card);}}
publishPost.type='button';publishPost.addEventListener('click',async()=>{const title=postTitle.value.trim(),body=postBody.value.trim(),editId=publishPost.dataset.editId;if(title.length<3||!body){showNotice('Add a short title and details before publishing.');return;}if(!checkSafeText(title+' '+body))return;publishPost.disabled=true;const result=editId?await supabase.from('chat_community_posts').update({title,body,updated_at:new Date().toISOString()}).eq('id',editId).eq('author_id',currentUser.id):await supabase.from('chat_community_posts').insert({author_id:currentUser.id,nickname,title,body});publishPost.disabled=false;if(result.error){showNotice(editId?'Post could not be updated. Check Supabase update policy.':'Post could not be published. Please try again.');return;}postTitle.value='';postBody.value='';delete publishPost.dataset.editId;publishPost.textContent='Post';document.querySelector('.community-composer-head strong').textContent='Create a post';communityTools.dataset.open='false';openCreatePost?.setAttribute('aria-expanded','false');setRoomView();showNotice(editId?'Post updated successfully!':'Published successfully!');await loadCommunity();});
const startRandomButton=document.getElementById('startRandom'),nextRandom=document.getElementById('nextRandom'),endRandom=document.getElementById('endRandom');
function randomUi(){
 const on=currentRoom==='campus';
 const controls=document.getElementById('campusActions');
 if(controls)controls.hidden=!on;
 startRandomButton.hidden=!on||!!privateConversation;
 startRandomButton.disabled=isSearching||!!privateConversation;
 startRandomButton.textContent=isSearching?'Finding a student…':'Start Chatting';
 nextRandom.hidden=!on||!privateConversation;
 endRandom.hidden=!on||(!isSearching&&!privateConversation);
 input.disabled=on?!privateConversation:false;
 sendButton.disabled=input.disabled;
 input.placeholder=on?(privateConversation?'Message your match privately…':(isSearching?'Waiting for another student…':'Tap Start Chatting to find a student…')):'Write a message…';
}
async function closeChannel(){if(channel){await supabase.removeChannel(channel);channel=null;}}
async function leaveRandom(){isSearching=false;if(matchTimer){clearInterval(matchTimer);matchTimer=null;}if(privateEndTimer){clearInterval(privateEndTimer);privateEndTimer=null;}await closeChannel();try{if(currentUser)await supabase.rpc('chat_match_leave')}catch{}privateConversation=null;randomUi();}
function drawPrivate(m){if(blockedUsers.has(m.sender_id))return;const box=document.getElementById('messages');const note=box.querySelector('.sample-note');if(note)note.remove();if(box.querySelector('[data-message-id="'+m.id+'"]'))return;const article=document.createElement('div');article.dataset.messageId=m.id;article.dataset.authorId=m.sender_id;article.className='message'+(m.sender_id===currentUser?.id?' mine':'');const meta=document.createElement('div');meta.className='message-meta';meta.textContent=m.nickname+' · '+new Date(m.created_at).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'});const bubble=document.createElement('div');bubble.className='bubble';protectText(bubble,m.body);article.append(meta,bubble);if(m.sender_id!==currentUser?.id)addBlockControl(article,m.sender_id,m.nickname,true);if(m.sender_id!==currentUser?.id){const report=document.createElement('button');report.type='button';report.textContent='Report';report.style.cssText='display:block;margin:5px 0 0 auto;border:0;background:transparent;color:#8a5260;font-size:.75rem;text-decoration:underline;cursor:pointer';report.addEventListener('click',async()=>{const choice=prompt('Report reason:\\n1 = Spam\\n2 = Harassment\\n3 = Hate or abuse\\n4 = Personal information\\n5 = Other');const reasons={'1':'spam','2':'harassment','3':'hate','4':'personal_information','5':'other'};const reason=reasons[(choice||'').trim()];if(!reason)return;report.disabled=true;const {error}=await supabase.from('chat_private_reports').insert({reporter_id:currentUser.id,message_id:m.id,reason});if(error){report.disabled=false;showNotice('Report could not be sent. Please try again.')}else{report.textContent='Reported';showNotice('Private message reported to moderation.')}});article.append(report);}box.append(article);requestAnimationFrame(()=>{box.scrollTop=box.scrollHeight;});}
async function joinPrivate(){showTyping(false);await closeChannel();if(privateEndTimer){clearInterval(privateEndTimer);privateEndTimer=null;}const conversationId=privateConversation;const box=document.getElementById('messages');box.replaceChildren();const {data,error}=await supabase.from('chat_private_messages').select('id,conversation_id,sender_id,nickname,body,created_at,deleted_at').eq('conversation_id',conversationId).is('deleted_at',null).order('created_at',{ascending:true}).limit(100);if(error){showNotice('Could not load private messages.');return;}if(!data.length){const n=document.createElement('div');n.className='sample-note';n.textContent='You are matched! Say hello 👋';box.append(n);}else data.forEach(drawPrivate);channel=supabase.channel('hapn-private-'+conversationId,{config:{presence:{key:currentUser.id}}});channel.on('postgres_changes',{event:'INSERT',schema:'public',table:'chat_private_messages',filter:'conversation_id=eq.'+conversationId},payload=>{if(privateConversation===conversationId&&payload.new&&!payload.new.deleted_at)drawPrivate(payload.new)}).on('broadcast',{event:'typing'},({payload})=>{if(payload?.user_id!==currentUser?.id)showTyping(payload?.typing)}).subscribe();privateEndTimer=setInterval(async()=>{if(privateConversation!==conversationId||currentRoom!=='campus'){clearInterval(privateEndTimer);privateEndTimer=null;return;}const {data:conv,error:convError}=await supabase.from('chat_private_conversations').select('ended_at').eq('id',conversationId).maybeSingle();if(convError){return;}if(!conv||conv.ended_at){clearInterval(privateEndTimer);privateEndTimer=null;await closeChannel();privateConversation=null;randomUi();status.textContent='Ready to match';showNotice('The other student ended this chat. You can start a new match whenever you are ready.');const messages=document.getElementById('messages');messages.replaceChildren();const n=document.createElement('div');n.className='sample-note';n.textContent='Chat ended. Press Start Chatting to meet another student.';messages.append(n);}},2500);}
async function beginRandomChat(){if(!currentUser||currentRoom!=='campus'||matching||isSearching||privateConversation)return;matching=true;isSearching=true;randomUi();status.textContent='Finding a student…';showNotice('Looking for another student. Keep this page open while matching.');try{const {data,error}=await supabase.rpc('chat_match_start',{p_nickname:nickname});if(error)throw error;const row=Array.isArray(data)?data[0]:data;if(row?.matched&&row.out_conversation_id){isSearching=false;privateConversation=row.out_conversation_id;status.textContent='Matched privately';randomUi();await joinPrivate();showNotice('Connected privately. Only you and your match can see this conversation.');return;}if(matchTimer)clearInterval(matchTimer);matchTimer=setInterval(async()=>{if(!isSearching||!currentUser||currentRoom!=='campus'||privateConversation||matching)return;matching=true;try{const {data:d,error:e}=await supabase.rpc('chat_match_start',{p_nickname:nickname});if(e){clearInterval(matchTimer);matchTimer=null;isSearching=false;status.textContent='Matching error';randomUi();showNotice('Matching failed: '+(e.message||'please try again'));return;}const x=Array.isArray(d)?d[0]:d;if(x?.matched&&x.out_conversation_id){clearInterval(matchTimer);matchTimer=null;isSearching=false;privateConversation=x.out_conversation_id;status.textContent='Matched privately';randomUi();await joinPrivate();showNotice('Connected privately. Only you and your match can see this conversation.');}}finally{matching=false;}},2500);status.textContent='Waiting for a student…';randomUi();}catch(e){isSearching=false;status.textContent='Could not match';randomUi();showNotice('Random matching failed: '+(e?.message||'please try again'));}finally{matching=false;randomUi();}}
startRandomButton.addEventListener('click',beginRandomChat);
nextRandom.addEventListener('click',async()=>{await leaveRandom();status.textContent='Finding next student…';await beginRandomChat();});
endRandom.addEventListener('click',async()=>{await leaveRandom();status.textContent='Ready';showNotice('You left the private chat and matching queue.');const box=document.getElementById('messages');box.replaceChildren();const n=document.createElement('div');n.className='sample-note';n.textContent='Chat ended. Press Start Chatting when you are ready.';box.append(n);});

function setReplyTarget(m){
 if(currentRoom!=='group')return;
 replyTo={id:m.id,nickname:m.nickname||'Student',body:m.body||''};
 let preview=document.getElementById('replyPreview');
 if(!preview){preview=document.createElement('div');preview.id='replyPreview';preview.style.cssText='display:flex;align-items:center;gap:10px;padding:9px 12px;margin:0 0 8px;background:#eef0ff;border-left:3px solid var(--blue);border-radius:8px;color:var(--ink)';document.querySelector('.compose').before(preview);}
 preview.replaceChildren();
 const text=document.createElement('div');text.style.cssText='min-width:0;flex:1;font-size:.84rem';
 const who=document.createElement('strong');who.textContent='Replying to '+replyTo.nickname;who.style.display='block';
 const quote=document.createElement('span');quote.textContent=replyTo.body;quote.style.cssText='display:block;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:var(--muted)';
 text.append(who,quote);
 const cancel=document.createElement('button');cancel.type='button';cancel.textContent='×';cancel.setAttribute('aria-label','Cancel reply');cancel.style.cssText='background:transparent;color:var(--ink);font-size:1.35rem;padding:2px 8px';
 cancel.addEventListener('click',clearReplyTarget);preview.append(text,cancel);input.focus();
}
function clearReplyTarget(){replyTo=null;const preview=document.getElementById('replyPreview');if(preview)preview.remove();}
function drawMessage(m){
 if(blockedUsers.has(m.user_id))return;
 const box=document.getElementById('messages');const note=box.querySelector('.sample-note');if(note)note.remove();if(box.querySelector('[data-message-id="'+m.id+'"]'))return;
 const isEcho=m.nickname==='Echo';const article=document.createElement('div');article.dataset.messageId=m.id;article.dataset.authorId=m.user_id||'';article.className='message'+(m.user_id===currentUser?.id&&!isEcho?' mine':'')+(isEcho?' echo-message':'');
 const meta=document.createElement('div');meta.className='message-meta';meta.textContent=(isEcho?'👤 Echo · AI':m.nickname)+' · '+new Date(m.created_at).toLocaleTimeString([], {hour:'2-digit',minute:'2-digit'});
 const bubble=document.createElement('div');bubble.className='bubble';
 if(currentRoom==='group'&&m.reply_to_id){
  const quote=document.createElement('div');quote.style.cssText='border-left:3px solid var(--blue);background:#eef0ff;padding:6px 9px;margin-bottom:7px;border-radius:5px;font-size:.78rem;color:var(--muted)';
  const who=document.createElement('strong');who.textContent=m.reply_to_nickname||'Student';who.style.display='block';
  const body=document.createElement('span');body.textContent=m.reply_to_body||'Original message';body.style.cssText='display:block;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;max-width:240px';
  quote.append(who,body);bubble.append(quote);
 }
 const body=document.createElement('div');protectText(body,m.body);bubble.append(body);article.append(meta,bubble);if(!isEcho&&m.user_id!==currentUser?.id)addBlockControl(article,m.user_id,m.nickname,false);
 if(currentRoom==='group'&&!isEcho){
  const reply=document.createElement('button');reply.type='button';reply.textContent='↩ Reply';reply.setAttribute('aria-label','Reply to '+(m.nickname||'this message'));reply.style.cssText='display:inline-block;margin:5px 0 0 4px;border:0;background:transparent;color:var(--blue);font-size:.78rem;font-weight:700;cursor:pointer';
  reply.addEventListener('click',()=>setReplyTarget(m));article.append(reply);
 }
 if(m.user_id!==currentUser?.id&&!isEcho){const report=document.createElement('button');report.type='button';report.textContent='Report';report.setAttribute('aria-label','Report this message');report.style.cssText='display:inline-block;margin:5px 0 0 10px;border:0;background:transparent;color:#8a5260;font-size:.75rem;text-decoration:underline;cursor:pointer';report.addEventListener('click',async()=>{const choice=prompt('Report reason:\\n1 = Spam\\n2 = Harassment\\n3 = Hate or abuse\\n4 = Personal information\\n5 = Other');const reasons={'1':'spam','2':'harassment','3':'hate','4':'personal_information','5':'other'};const reason=reasons[(choice||'').trim()];if(!reason)return;report.disabled=true;const {error}=await supabase.from('chat_reports').insert({reporter_id:currentUser.id,message_id:m.id,reason});if(error){report.disabled=false;showNotice('Report could not be sent. Please try again.');}else{report.textContent='Reported';showNotice('Report submitted. Thank you.');}});article.append(report);}
 box.append(article);requestAnimationFrame(()=>{box.scrollTop=box.scrollHeight;});
}
async function loadMessages(){const box=document.getElementById('messages');box.replaceChildren();const n=document.createElement('div');n.className='sample-note';n.textContent='Loading recent messages…';box.append(n);let query=supabase.from('chat_messages').select('id,room_id,user_id,nickname,body,created_at,reply_to_id,reply_to_nickname,reply_to_body').eq('room_id',roomIds[currentRoom]).is('deleted_at',null);if(currentRoom==='group')query=query.gte('created_at',new Date(Date.now()-12*60*60*1000).toISOString());const {data,error}=await query.order('created_at',{ascending:false}).limit(100);if(error){box.replaceChildren();showNotice('Could not load messages. Check your Hapn sign-in, Realtime and RLS settings.');return;}box.replaceChildren();if(!data||!data.length){n.textContent='No recent messages yet. Be the first to say hello 👋';box.append(n);}else{data.reverse().forEach(drawMessage);const scrollLatest=()=>{box.scrollTop=box.scrollHeight;};requestAnimationFrame(()=>{scrollLatest();requestAnimationFrame(scrollLatest);});setTimeout(scrollLatest,250);} }
async function joinRoom(){showTyping(false);if(channel){await supabase.removeChannel(channel);channel=null;}const roomId=roomIds[currentRoom];channel=supabase.channel('hapn-chat-'+roomId,{config:{presence:{key:currentUser.id}}});channel.on('postgres_changes',{event:'INSERT',schema:'public',table:'chat_messages',filter:'room_id=eq.'+roomId},payload=>{if(payload.new&&!payload.new.deleted_at)drawMessage(payload.new);}).on('broadcast',{event:'typing'},({payload})=>{if(payload?.user_id!==currentUser.id)showTyping(payload?.typing)}).on('presence',{event:'sync'},()=>{status.textContent=Object.keys(channel.presenceState()).length+' online';}).subscribe(async state=>{if(state==='SUBSCRIBED'){await channel.track({online:true});status.textContent='Online';}});await loadMessages();}
let echoReplyInFlight=false;
const echoReplyQueue=[];
function echoShouldReply(){
 if(currentRoom!=='group'||!channel)return false;
 return Object.keys(channel.presenceState()).length===1;
}
async function maybeEchoReply(studentMessage){
 if(!echoShouldReply()||!currentUser||!roomIds.group)return;
 // Recheck immediately before generation, then again before posting.
 const history=Array.from(document.querySelectorAll('#messages .message')).slice(-8).map(el=>{
  const meta=el.querySelector('.message-meta')?.textContent||'Student';
  const body=el.querySelector('.bubble')?.textContent||'';
  return (meta.includes('Echo')?'Echo':meta.split(' · ')[0])+': '+body.slice(0,280);
 }).filter(Boolean);
 try{
  const {data,error}=await supabase.functions.invoke('anonymous-chat-ai',{body:{message:String(studentMessage).slice(0,800),history}});
  if(error||!data?.reply||!echoShouldReply())return;
  // Echo is a local helper response, not a user-authored database message.
  // Keeping it local prevents a browser client from impersonating a system sender.
  drawMessage({id:'echo-'+Date.now(),room_id:roomIds.group,user_id:null,nickname:'Echo',body:String(data.reply).slice(0,300),created_at:new Date().toISOString()});
 }catch(err){console.error('Echo reply failed',err);}
}
form.addEventListener('submit',async e=>{e.preventDefault();if(currentRoom==='help')return;if(!currentUser||sending)return;const body=input.value.trim();if(!body)return;if(!checkSafeText(body))return;sending=true;sendButton.disabled=true;let error;if(currentRoom==='campus'){if(!privateConversation){showNotice('Start Chatting and wait for a match first.');sending=false;sendButton.disabled=false;return;}({error}=await supabase.from('chat_private_messages').insert({conversation_id:privateConversation,sender_id:currentUser.id,nickname,body}));}else{({error}=await supabase.from('chat_messages').insert({room_id:roomIds[currentRoom],user_id:currentUser.id,nickname,body,...(currentRoom==='group'&&replyTo?{reply_to_id:replyTo.id,reply_to_nickname:replyTo.nickname,reply_to_body:replyTo.body}:{})}));}sending=false;sendButton.disabled=false;if(error){showNotice(error.code==='23514'?'Message was rejected by chat safety rules.':(error.message&&error.message.toLowerCase().includes('rate')?'Please slow down before sending another message.':'Message not sent. Please wait a moment and try again.'));return;}input.value='';if(currentRoom==='group'){clearReplyTarget();if(nickname!=='Echo')void maybeEchoReply(body);}});
async function chooseGuestCollege(){
 const listResult=await supabase.rpc('get_active_anon_chat_colleges');
 if(listResult.error||!Array.isArray(listResult.data)||!listResult.data.length)throw new Error('Active colleges could not be loaded. Please retry later.');
 const existing=await supabase.rpc('get_my_anon_chat_guest_session');
 if(existing.error)throw existing.error;
 if(Array.isArray(existing.data)&&existing.data.length&&existing.data[0].college_id)return existing.data[0].college_id;
 const options=listResult.data;
 const layer=document.createElement('div');
 layer.setAttribute('role','dialog');layer.setAttribute('aria-modal','true');layer.setAttribute('aria-labelledby','guestCollegeTitle');
 layer.style.cssText='position:fixed;inset:0;z-index:99999;display:grid;place-items:center;padding:18px;background:#101936b8;backdrop-filter:blur(5px)';
 const panel=document.createElement('div');panel.style.cssText='width:min(100%,440px);padding:25px;border-radius:20px;background:#fff;color:#17213d;box-shadow:0 24px 70px #07102d55;font-family:system-ui,sans-serif';
 const title=document.createElement('h2');title.id='guestCollegeTitle';title.textContent='Choose your college';title.style.cssText='margin:0 0 8px;font-size:1.35rem';
 const copy=document.createElement('p');copy.textContent='Your guest session will be connected to this college for 12 hours. You can chat without Gmail or password login. College selection is self-declared and does not verify student enrollment.';copy.style.cssText='margin:0 0 18px;color:#65708d;font-size:.92rem;line-height:1.5';
 const select=document.createElement('select');select.id='guestCollegeSelect';select.setAttribute('aria-label','Select your college');select.style.cssText='width:100%;padding:13px;border:1px solid #dce2f0;border-radius:12px;background:#fff;color:#17213d;font:inherit';
 for(const item of options){const option=document.createElement('option');option.value=item.college_id;option.textContent=item.college_name;select.append(option);if(/vgu/i.test(item.college_name))select.value=item.college_id;}
 const submit=document.createElement('button');submit.type='button';submit.textContent='Continue to Anonymous Chat';submit.style.cssText='width:100%;margin-top:14px;padding:13px;border:0;border-radius:12px;background:#3048f5;color:#fff;font:700 1rem system-ui;cursor:pointer';
 const error=document.createElement('p');error.setAttribute('role','alert');error.style.cssText='min-height:1.2em;margin:10px 0 0;color:#b42318;font-size:.85rem';
 panel.append(title,copy,select,submit,error);layer.append(panel);document.body.append(layer);submit.focus();
 return await new Promise((resolve,reject)=>{submit.addEventListener('click',async()=>{submit.disabled=true;submit.textContent='Connecting…';error.textContent='';const result=await supabase.rpc('initialize_anon_chat_guest',{p_college_id:select.value});if(result.error){error.textContent=result.error.message||'This college is not available for Anonymous Chat.';submit.disabled=false;submit.textContent='Continue to Anonymous Chat';return;}layer.remove();resolve(result.data?.[0]?.college_id||select.value);});});
}

(async()=>{try{
 if(!window.sb||!window.sb.auth)throw new Error('Hapn chat service is unavailable.');
 const primary=await window.sb.auth.getSession();
 if(primary.error)throw primary.error;
 supabase=window.sb;
 if(primary.data&&primary.data.session&&primary.data.session.user){
  currentUser=primary.data.session.user;
  if(currentUser.is_anonymous||currentUser.app_metadata?.provider==='anonymous'){
   await chooseGuestCollege();
  }
 }else{
  const guest=await supabase.auth.signInAnonymously();
  if(guest.error)throw new Error('Guest access is not enabled yet. Please try again later.');
  currentUser=guest.data.user||guest.data.session?.user;
  if(!currentUser)throw new Error('Could not start a temporary guest session.');
  await chooseGuestCollege();
 }
 const featureAccess=await supabase.rpc('is_my_college_feature_enabled',{p_feature_key:'anonchat'});
 if(featureAccess.error)throw featureAccess.error;
 if(featureAccess.data!==true){showFeatureDisabled();return;}
 const identity=await supabase.rpc('get_or_create_chat_nickname');
 if(identity.error)throw identity.error;
 if(!identity.data||typeof identity.data!=='string')throw new Error('Could not load your private chat nickname.');
 nickname=identity.data;
 await loadBlockedUsers();
 input.disabled=false;sendButton.disabled=false;input.placeholder='Write a message…';status.textContent='Connecting…';setRoomView();
 if(currentRoom==='campus'){randomUi();const box=document.getElementById('messages');box.replaceChildren();const n=document.createElement('div');n.className='sample-note';n.textContent='Campus Lounge is private. Press Start Chatting to be matched.';box.append(n);status.textContent='Ready for private matching';}
 else if(currentRoom==='help'){await loadCommunity();}
 else{await joinRoom();}
 randomUi();status.textContent=currentRoom==='campus'?'Ready to match':(currentRoom==='help'?'Community ready':'Connected');
 }catch(e){console.error('[Hapn Chat] initialization failed:',e);status.textContent='Offline';showNotice('Chat could not connect: '+(e?.message||'unknown error')+'. Please retry the guest connection.');input.disabled=true;sendButton.disabled=true;startRandomButton.disabled=false;}})();

})();
