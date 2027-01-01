"use strict";
// The bot tab of the Telegram window. Messages come from strangers: they are only ever set as text, never as HTML.
const $=id=>document.getElementById(id),app=window.chrome.webview,say=(what,more)=>app.postMessage({do:what,...more});
let late=false,s=null,sending=false,sentText="",sure=0;const typed={};let shown=null;
const el=(p,tag,cls,text)=>{const n=document.createElement(tag);if(cls)n.className=cls;if(text!=null)n.textContent=text;p.appendChild(n);return n};
const clock=t=>new Date(t*1000).toLocaleTimeString([],{hour:"numeric",minute:"2-digit"}),day=t=>new Date(t*1000).toLocaleDateString([],{weekday:"long",month:"long",day:"numeric"});
function grow(){const t=$("text");t.style.height="38px";t.style.height=Math.min(150,t.scrollHeight+2)+"px"}
function error(t){$("err").textContent=t||"";$("err").hidden=!t;$("setErr").textContent=t||""}
function draw(){
  const bot=s.tab==="bot";$("tMine").classList.toggle("on",!bot);$("tBot").classList.toggle("on",bot);$("n").hidden=!s.unread;$("n").textContent=s.unread;
  $("mineView").hidden=bot;$("setup").hidden=!bot||s.set;$("bot").hidden=!bot||!s.set;
  $("state").textContent=!bot?"":s.status;$("state").title=s.status;$("state").className=s.ok?"":"bad";if(!bot||!s.set)return;
  $("who").textContent=`${s.name}${s.user?" · @"+s.user:""}`;
  $("noneBot").textContent=s.user?"@"+s.user:"the bot";$("warn").hidden=s.readsAll;$("warn").textContent=s.readsAll?"":"This bot sees only commands and replies to itself. Send BotFather /setprivacy, choose Disable, then remove the bot from the group and add it again.";
  const list=$("chats"),at=list.scrollTop;list.replaceChildren();
  for(const c of s.chats){const b=el(list,"button","chat"+(c.id===s.open?" on":""));const t=el(b,"b");el(t,"span","",c.title);if(c.unread)el(t,"span","n",c.unread>99?"99+":c.unread);el(b,"small","",c.last||" ");b.onclick=()=>say("open",{chat:c.id})}
  list.scrollTop=at;const open=s.chats.find(c=>c.id===s.open);
  $("none").hidden=!!open;for(const k of ["title","msgs","reply"])$(k).hidden=!open;
  if(shown!==s.open){if(shown)typed[shown]=$("text").value;$("text").value=typed[s.open]||"";grow();error()}
  const box=$("msgs"),moved=shown!==s.open,low=moved||box.scrollHeight-box.scrollTop-box.clientHeight<60,was=box.scrollTop;shown=s.open;
  $("draft").hidden=!open||!s.draft;$("draftText").textContent=s.draft;if(!open)return;
  $("title").textContent=open.title;$("text").placeholder=`Write as ${s.name}`;$("text").title="Enter sends, Shift+Enter starts a new line";
  late=!!getSelection().toString()&&!moved;if(late)return; // text being copied stays selected; drawn when it is let go
  box.replaceChildren();let d="",by="";
  for(const m of s.messages||[]){const now=day(m.time);if(now!==d){el(box,"div","day",now);d=now;by=""}const n=el(box,"div","m"+(m.mine?" me":""));if(!m.mine&&m.from!==by)el(n,"b","",m.from);by=m.mine?"":m.from;n.append(m.text);el(n,"small","",(m.edited?"edited · ":"")+clock(m.time))}
  box.scrollTop=low?box.scrollHeight:was;
}
document.addEventListener("selectionchange",()=>{if(late&&!getSelection().toString())draw()});
function busy(on){sending=on;$("send").disabled=on}
function send(){const text=$("text").value.trim();if(!text||sending||!shown)return;busy(true);error();sentText=text;say("send",{chat:shown,text})}
app.addEventListener("message",e=>{
  const m=e.data;
  if(m.moved){if(shown===m.moved)shown=m.to;if(typed[m.moved]){typed[m.to]=typed[m.moved];delete typed[m.moved]}}
  if(m.state){s=m.state;draw()}
  if(m.webError){$("mineText").hidden=true;$("mineErr").hidden=false}
  if(m.sent){busy(false);/* what was written meanwhile stays */if((typed[m.sent]||"").trim()===sentText)delete typed[m.sent];if(m.sent===shown){if($("text").value.trim()===sentText)$("text").value="";grow();$("msgs").scrollTop=$("msgs").scrollHeight;$("text").focus()}}
  if(m.notSent)busy(false);
  if(m.done==="key"){$("key").value="";error()}
  if(m.error)error(m.error);if(m.error||m.done)$("connect").disabled=false;
});
$("tMine").onclick=()=>say("tab",{to:"mine"});$("tBot").onclick=()=>say("tab",{to:"bot"});
$("hide").onclick=()=>say("hide");
$("again").onclick=()=>{$("mineText").hidden=false;$("mineErr").hidden=true;say("again")};$("father").onclick=()=>say("botfather");
$("keyForm").onsubmit=e=>{e.preventDefault();const key=$("key").value.trim();if(!key)return;error();$("connect").disabled=true;say("key",{key})};
$("reply").onsubmit=e=>{e.preventDefault();send()};$("text").oninput=grow;
$("text").onkeydown=e=>{if(e.key==="Enter"&&!e.shiftKey&&!e.isComposing){e.preventDefault();if(!e.repeat)send()}};
$("use").onclick=()=>{const t=$("text");t.value=t.value.trim()?t.value.trimEnd()+"\n"+s.draft:s.draft;grow();t.focus();say("dropDraft",{chat:shown})};
$("drop").onclick=()=>say("dropDraft",{chat:shown});
$("forget").onclick=()=>{const b=$("forget");if(Date.now()-sure<5000){sure=0;b.textContent="Remove bot";say("forget");return}sure=Date.now();b.textContent="Press again to remove";setTimeout(()=>{if(Date.now()-sure>=5000)b.textContent="Remove bot"},5100)};
say("ready");
