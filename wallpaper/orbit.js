/* Orbit: optional local dashboard; no credentials or remote requests in the page. */
window.makeOrbit = function (api) {
  "use strict";
  const $ = id => document.getElementById(id);
  const now = () => Math.floor(Date.now()/1000);
  const date = t => new Date(typeof t === "number" ? t*1000 : t);
  const clock = t => date(t).toLocaleTimeString([], {hour:"numeric",minute:"2-digit"});
  const stamp = t => t ? date(t).toLocaleDateString([], {month:"short",day:"numeric"})+" · "+clock(t) : "Time unavailable";
  const num = n => n == null ? "—" : n.toLocaleString();
  const sky="#9ebdf7", lilac="#c4aff6", mint="#7dd9b7", amber="#efbb7a", pink="#ed9eba";
  const tones = [lilac,sky,mint,amber,pink];
  const sep=" ▸ ";
  const data=()=>window.ORBIT_DATA || {};
  const list=()=>api.list().map((v,i)=>i?v:(window.GRAPH||v));
  const nameAt=i=>api.list()[i]?.name;
  const groupOf=id=>id?.includes(sep)?id.split(sep)[0]:nameAt(0);
  const fullId=(i,id)=>i?nameAt(i)+sep+id:id;
  const mapName=name=>{const n=String(name||"").trim();return /^annex(?:$|\s|[·(])/i.test(n)?"Annex":/^duet(?:$|\s|[·(])/i.test(n)?"Duet":/^claude(?:$|\s|[·(])/i.test(n)?"Claude":/^(codex|chatgpt|dots)(?:$|\s|[·(])/i.test(n)?"Codex":/^foreman(?:$|\s|[·(])/i.test(n)?"Foreman":n};
 const agentTone=name=>({Claude:"#b9a6f5",Codex:"#6fd3b0",Duet:"#ff4d4d",Annex:"#e7bd61",Foreman:"#53b9d1"}[mapName(name)]||"#b2b2b2");
  function get(k,fb){try{return JSON.parse(localStorage.getItem("orbit."+k))??fb}catch{return fb}}
  function set(k,v){try{localStorage.setItem("orbit."+k,JSON.stringify(v))}catch{}}
  function el(parent,tag,cls,text){
    const node=document.createElement(tag);
    if(cls)node.className=cls;
    if(text!=null)node.textContent=text;
    parent.appendChild(node);return node;
  }
  const icons={
    git:"M6 3v12m3-4c6 0 9-1 9-5 M9 18a3 3 0 1 1-6 0 3 3 0 1 1 6 0 M21 5a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
    vault:"M12 2 2 8l10 6 10-6-10-6ZM2 12l10 6 10-6M2 16l10 6 10-6",
    ai:"M12 2c.6 6.2 3.8 9.4 10 10-6.2.6-9.4 3.8-10 10-.6-6.2-3.8-9.4-10-10 6.2-.6 9.4-3.8 10-10ZM4 2v4M2 4h4",
    outputs:"M3 4h18v16H3zM3 17l5-5 4 4 4-6 5 6M10 9a1.4 1.4 0 1 1-2.8 0A1.4 1.4 0 1 1 10 9Z",
    day:"M21 12a9 9 0 1 1-9-9M12 7v5l4 2M16 4h.1M20 8h.1",
    needs:"M18 9a6 6 0 0 0-12 0c0 6-3 6-3 8h18c0-2-3-2-3-8ZM10 20a2.5 2.5 0 0 0 4 0",
    pc:"M2 12h5l3-8 4 16 3-8h5",
    game:"M6 2 22 6 18 22 2 18ZM10.5 9.5 14.5 10.5 13.5 14.5 9.5 13.5Z",
    add:"M3 7V5h6l2 2h10v5M3 7v12h9M18 14v8M14 18h8",say:"M4 4h16v12H10l-5 4v-4H4Z",folder:"M3 5h6l2 2h10v12H3Z",
    telegram:"M21 4 3 11l6 2.5M21 4l-3.5 15L9 13.500M21 4 9 13.500V20l3.500-4",
    suggestions:"M4 4h16v12H9l-5 5V4m4 6 3 3 5-5",
    fold:"m6 8 6 6 6-6",more:"m8 5 7 7-7 7",close:"M6 6l12 12M18 6 6 18",back:"M20 12H4m7 7-7-7 7-7"
  };
  function icon(p,k){
    const ns="http://www.w3.org/2000/svg",s=document.createElementNS(ns,"svg"),x=document.createElementNS(ns,"path");
    for(const [a,v] of Object.entries({viewBox:"0 0 24 24",fill:"none",stroke:"currentColor","stroke-width":1.6,"stroke-linecap":"round","stroke-linejoin":"round","aria-hidden":"true"}))s.setAttribute(a,v);
    x.setAttribute("d",icons[k]);s.appendChild(x);p.appendChild(s);return s;
  }
  const root=el(document.body,"div","hud");root.id="orbit";
  const panel=el(root,"section");panel.id="orbitPanel";panel.hidden=true;
  const header=el(panel,"header"),scroll=el(panel,"div");scroll.id="orbitScroll";
  // The place to type at the foot of the panel, right above the controls: an answer, a question to Foreman, a channel (sayWant)
  const sayBox=el(panel,"div");sayBox.id="orbitSay";sayBox.hidden=true;
  const bar=el(root,"nav");bar.id="orbitBar";bar.setAttribute("aria-label","Live dashboard");
  const services={git:["GitHub",lilac],vault:["Vaults",sky],ai:["Assistants",mint],outputs:["Outputs",pink],
    day:["Today",lilac],suggestions:["Suggestions",lilac],needs:["Needs you",amber],pc:["System",mint],game:["Roblox",sky],add:["Add project",lilac],telegram:["Telegram",sky],fold:["Fold controls","#adb3bf"]};
  const btn={},badges={},tips={};
  const inApp=!!window.chrome?.webview; // the app lays Telegram over the page, so a browser has no such button
  let telegramOn=false;
  let suggestionCatalog=null,suggestionLoaded=false,suggestionLast=0,suggestionNote="",suggestionPending=new Set(),suggestionSent=new Set();
  let path=[],lastAction=Date.now(),folded=false,screenKey="";
  const started=now();
  const seen=get("seen",{}),last={},active=new Map(),pinned=new Set(),folds=new Set();
  function action(b,fn,label){
    b.type="button";if(label)b.setAttribute("aria-label",label);
    b.addEventListener("click",e=>{e.stopPropagation();lastAction=Date.now();fn()});
    return b;
  }
  function toggleBar(v){
    folded=v;
    for(const k in services)if(k!=="fold")btn[k].hidden=(v&&!btn[k].classList.contains("alert"))||(k==="telegram"&&!inApp);
    btn.fold.querySelector("svg").style.transform=v?"rotate(180deg)":"";
    btn.fold.setAttribute("aria-label",tips.fold.textContent=v?"Show controls":"Fold controls");
  }
  for(const [k,[label,c]] of Object.entries(services)){
    const b=btn[k]=action(el(bar,"button","service "+k),()=>{
      if(k==="fold"){go();toggleBar(!folded);return}
      if(k==="telegram"){go();window.chrome.webview.postMessage("telegram");return}
      if(path[0]===k)return go();
      go(k);
      if(k==="suggestions")requestSuggestions(true);
      if(k==="needs"&&sayTo)sayOpen(); // the bell opens with the field for the answer
    },label);
    b.style.setProperty("--tone",c);icon(b,k);
    badges[k]=el(b,"span","badge");badges[k].hidden=true;
    tips[k]=el(b,"span","tip",label);
  }
  btn.telegram.hidden=!inApp;
  // The bubble above the middle of the bar: a click opens a small bar to write to Foreman, who passes it on.
  // The words are typed in the same field as the message box of the Handoff panel (owner-message.ps1, laid inside the bar).
  const quick=action(el(root,"button"),()=>quickOpen(),"Message Foreman");quick.id="quickSay";icon(quick,"say");
  const quickBar=el(root,"div");quickBar.id="quickBar";quickBar.hidden=true;el(quickBar,"span","","Message Foreman");
  // Follow the projected AI as the graph moves. If it is off screen, show its name above the controls.
  function taskFlight(name){
    const color={Claude:"#b9a6f5",Codex:"#6fd39a",Dots:"#63bfe0",Duet:"#e57786",Annex:"#f2b955"}[name];
    if(!color)return;
    const box=quick.getBoundingClientRect(),x=box.left+box.width/2,y=box.top+box.height/2;
    const svg=document.createElementNS("http://www.w3.org/2000/svg","svg");
    svg.style.cssText="position:fixed;inset:0;width:100%;height:100%;pointer-events:none;z-index:9999;overflow:hidden";
    svg.setAttribute("aria-hidden","true");
    const shape=(tag,attrs)=>{
      const node=document.createElementNS(svg.namespaceURI,tag);
      for(const key in attrs)node.setAttribute(key,attrs[key]);
      svg.append(node);return node;
    };
    const path=shape("path",{fill:"none",stroke:color,"stroke-opacity":.29,"stroke-width":1.2});
    const dots=[3.8,2.8,2].map(r=>shape("circle",{r,fill:color,style:"filter:drop-shadow(0 0 4px "+color+")"}));
    const ring=shape("circle",{fill:"none",stroke:color});
    const label=shape("text",{fill:color,"text-anchor":"middle",style:"font:600 12px Segoe UI;paint-order:stroke;stroke:#14171e;stroke-width:3px"});
    label.textContent=name;
    document.body.append(svg);
    const start=performance.now(),still=matchMedia("(prefers-reduced-motion: reduce)").matches;
    const slot=["Claude","Codex","Dots","Duet","Annex"].indexOf(name)-2;
    function frame(now){
      const t=now-start;
      if(t>=1600){svg.remove();return}
      // Dots shares the Codex core when it has no separate session.
      const dest=api.taskPoint(name.toLowerCase()) || (name==="Dots" && api.taskPoint("codex"));
      const X=dest?dest.sx:Math.min(innerWidth-36,Math.max(36,x+slot*68)),Y=dest?dest.sy:Math.max(40,y-145);
      const cx=x+(X-x)*.36,cy=y+(Y-y)*.64;
      path.setAttribute("d","M"+x+" "+y+" Q"+cx+" "+cy+" "+X+" "+Y);
      dots.forEach((dot,i)=>{
        const u=still?1:Math.min(1,Math.max(0,(t-i*96)/920)),v=1-u;
        dot.setAttribute("cx",v*v*x+2*u*v*cx+u*u*X);
        dot.setAttribute("cy",v*v*y+2*u*v*cy+u*u*Y);
      });
      const pulse=still ? .4 : Math.max(0,(t-920)/680);
      ring.setAttribute("cx",X);ring.setAttribute("cy",Y);
      ring.setAttribute("r",pulse?7+20*pulse:0);ring.setAttribute("opacity",1-pulse);
      label.setAttribute("x",Math.max(33,Math.min(innerWidth-33,X)));label.setAttribute("y",Y<36?Y+28:Y-22);
      svg.style.opacity=Math.min(1,(1600-t)/410);
      requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  }
  let quickTimer=0;
  // null: the file could not be read just now. An old sign (SAYAT) is left from a field that was ended from outside.
  function quickFlag(fn){
    const s=document.createElement("script");s.src="message-data.js?t="+Date.now();
    s.onload=()=>{s.remove();fn(window.SAYAT&&Date.now()/1000-window.SAYAT>15?0:window.SAYING||0)};s.onerror=()=>{s.remove();fn(null)};document.head.appendChild(s);
  }
  let openBar=null,wanted=0;
  function quickClose(){
    clearInterval(quickTimer);quickTimer=0;if(!openBar)return;
    openBar.hidden=openBar!==sayBar&&openBar!==askBar;openBar.classList.remove("on");openBar.style.height="";openBar=null;quick.hidden=false;if(needHeld){needHeld=null;if(path[0]==="needs")render()} /* the list may have changed under the open field */
  }
  // Lays the typing field of owner-message.ps1 over one of the two small bars. tab: who it is for; about: what was clicked.
  // One field at a time: another one that is open closes on this same click and keeps its words, and is waited for. The last click counts.
  function fieldOpen(bar,tab,about,place,mine=++wanted,tries=0){
    const again=()=>{if(tries<20)setTimeout(()=>{if(mine===wanted)fieldOpen(bar,tab,about,place,mine,tries+1)},120)};
    if(quickTimer||openBar)return again();
    quickFlag(n=>{
      if(mine!==wanted)return;
      if(n||quickTimer||openBar)return again(); // no file at all yet (a new install) is no field
      if(place)place();
      const previous=window.QUICK_SENT;
      openBar=bar;bar.hidden=false;if(bar===quickBar)quick.hidden=true;
      const r=bar.getBoundingClientRect(),part=(v,of)=>Math.max(0,Math.min(10000,Math.round(v/of*10000))),at=Date.now();let seen=false;
      new Image().src="http://127.0.0.1:47613/say?x="+part(r.left+14,innerWidth)+"&y="+part(r.top+2,innerHeight)+"&w="+part(r.width-28,innerWidth)+"&h="+part(r.height-4,innerHeight)+"&l="+(document.body.classList.contains("light")?1:0)+(about?"&q="+about:"")+"&to="+tab+"&t="+at;
      const timer=quickTimer=setInterval(()=>quickFlag(n=>{
        if(quickTimer!==timer)return;lastAction=Date.now();
        if(n){seen=true;bar.classList.add("on");bar.style.height=34+(Math.min(8,n)-1)*(window.SAYROW||18)+"px"}
        else {
          const receipt=window.QUICK_SENT;
          const fresh=n===0 && receipt && receipt!==previous && /^[a-f0-9]{32}:[A-Za-z,]+$/.test(receipt);
          if(fresh || (n===0 && seen) || (!seen && Date.now()-at>12000)){
            quickClose();
            if(fresh)receipt.split(":")[1].split(",").forEach(taskFlight);
          }
        }
      }),100);
    });
  }
  function quickOpen(){go();fieldOpen(quickBar,"quick")}
  const sayCap=el(sayBox,"b"),sayBar=action(el(sayBox,"button"),()=>sayOpen(),"Type here"),sayHint=el(sayBar,"span");
  let sayWant=null,sayTo=null; // {tab, mark, cap, hint}: what a page wants typed
  function sayFor(to){
    sayTo=to;sayBox.hidden=!to;if(!to)return;
    sayCap.textContent=to.cap;sayHint.textContent=to.hint;sayBar.setAttribute("aria-label",to.cap);
  }
  function sayOpen(){if(sayTo?.key){needPick=sayTo.key;needHeld=sayTo} /* a question that comes in later does not take its place */ if(sayTo)fieldOpen(sayBar,sayTo.tab,sayTo.mark)}
  // Foreman's short answer. foreman_reply.py writes it; a click puts it away.
  // It floats with Foreman's own icon in the graph, away from the bar, so that the next message can be typed meanwhile.
  const reply=action(el(el(document.body,"div","hud"),"button"),()=>{reply.hidden=true},"Foreman's reply. Click to close");reply.id="foremanReply";reply.hidden=true;reply.parentNode.id="foremanBox";
  const replyName=el(reply,"b","","Foreman"),replyText=el(reply,"span");let replySeen="",replyUntil=0,replyLast=0;
  // Foreman alone: a click on its icon, or on "Ask Foreman" beside any other dot or in a note's window. Nothing typed here
  // goes to another assistant or into a note.
  const box=reply.parentNode,askBar=el(box,"div");askBar.id="foremanBar";askBar.hidden=true;
  const askCap=el(askBar,"b"),askHint=el(askBar,"span","","Ask Foreman");
  // Read-only opening of the existing private Foreman bubble. Voice is separate, deliberate and feature gated.
  const askVoice=el(box,'div');askVoice.id='foremanVoice';askVoice.hidden=true;
  const mic=action(el(askVoice,'button'),async()=>{if(!adapter||mic.disabled)return;sendNote='';await adapter.toggleMic();await voiceRefresh()},'Toggle Foreman microphone');mic.textContent='●';mic.setAttribute('aria-pressed','false');
  const micState=el(askVoice,'span','','Muted'),micCancel=action(el(askVoice,'button'),async()=>{if(adapter){sendNote='';await adapter.cancel();await voiceRefresh()}},'Cancel Foreman voice');micCancel.textContent='Cancel';micCancel.hidden=true; const closeVoice=action(el(askVoice,'button'),()=>{if(openBar===askBar)return;askBar.hidden=true;voiceClose()},'Close private Foreman bubble');closeVoice.textContent='×';
  const micSend=action(el(askVoice,'button'),async()=>{if(adapter&&reviewId){const result=await adapter.send(reviewId);sendNote=result?'Sent privately':'Not sent; review kept';await voiceRefresh()}},'Send reviewed voice privately');micSend.textContent='Send privately';micSend.hidden=true;
  const micText=el(askVoice,'div');micText.className='foremanVoiceReview';micText.hidden=true;
  let adapter=null,reviewId='',voicePoll=0,voicePending=false,voiceMark='',sendNote='';
  async function voiceRefresh(){if(voicePending||askVoice.hidden)return;if(document.documentElement.classList.contains('gaming')){if(openBar!==askBar){askBar.hidden=true;await voiceClose()}return;}voicePending=true;try{const bridge=window.FOREMAN_VOICE_BRIDGE;if(!bridge||typeof makeForemanVoice!=='function'){mic.disabled=true;micState.textContent='Voice unavailable';return}if(!adapter){adapter=makeForemanVoice({readState:bridge.readState,control:bridge.control,sendForemanPrivate:bridge.sendForemanPrivate})}const s=await bridge.readState(),ok=!!s?.online&&typeof s.target==='string'&&typeof s.foremanCanSend==='boolean'&&s.foremanSendAvailable===true&&bridge.available===true,v=adapter.view(s);mic.disabled=!ok||!!s.busy||(s.mic&&!v.listening)||openBar===askBar;mic.style.opacity=String(v.brightness);mic.setAttribute('aria-pressed',String(v.listening));micState.textContent=!ok?'Voice unavailable':v.listening?'Listening':s.target==='Foreman'&&s.phase==='Review'?(sendNote||'Review voice'):openBar===askBar?'Finish typed draft':'Muted';reviewId=ok&&s.target==='Foreman'&&s.foremanCanSend?s.foremanReviewId:'';micSend.hidden=!reviewId;micSend.disabled=!!s.busy||openBar===askBar;closeVoice.disabled=openBar===askBar;micCancel.hidden=!(ok&&s.target==='Foreman'&&(s.mic||s.foremanReviewHeld));micText.hidden=!(ok&&s.target==='Foreman'&&s.foremanReviewHeld);micText.textContent=micText.hidden?'':String(s.transcript||'');}catch{mic.disabled=true;micState.textContent='Voice unavailable'}finally{voicePending=false}}
  function voiceOpen(){askVoice.hidden=false;const r=askBar.getBoundingClientRect();askVoice.style.left=Math.max(8,Math.min(innerWidth-240,r.left))+'px';askVoice.style.top=(r.bottom+5)+'px';clearInterval(voicePoll);voicePoll=setInterval(voiceRefresh,350);voiceRefresh()}
  async function voiceClose(){clearInterval(voicePoll);voicePoll=0;askVoice.hidden=true;if(adapter){try{const s=await window.FOREMAN_VOICE_BRIDGE.readState();if(s?.target==='Foreman'&&s.mic)await adapter.cancel()}catch{}}}
  askBar.addEventListener('click',async e=>{e.stopPropagation();if(openBar)return;try{const v=await window.FOREMAN_VOICE_BRIDGE?.readState();if(v?.target==='Foreman'&&(v.mic||v.foremanReviewHeld)){micState.textContent='Finish voice review';return}}catch{}if(!openBar)fieldOpen(askBar,'foreman',voiceMark)});

  const askChip=action(el(box,"button"),()=>{const a=askFor;chipHide();if(a)askForeman(a.spot,a.kind,a.name)},"Ask Foreman about this");askChip.id="foremanChip";askChip.textContent="Ask Foreman";askChip.hidden=true;
  let askFor=null,chipTimer=0;
  function chipHide(){clearTimeout(chipTimer);askChip.hidden=true;askFor=null}
  // kind: 1 note, 2 assistant, 3 vault, 4 output, 5 idea (its version); the name goes as a number (mark in foreman_reply.py)
  function askHash(s){let h=0;for(const ch of String(s).replace(/[^A-Za-z0-9]/g,""))h=(h*31+ch.charCodeAt(0))%1000000007;return "h"+h}
  function askMark(kind,name){return "00000000000"+kind+askHash(name)}
  function askForeman(spot,kind,name){
    chipHide();
    if(openBar)return;
    const w=Math.min(380,innerWidth-32),low=root.getBoundingClientRect().top-64;
    let y=spot.y+(spot.r||10)+34;if(y+34>low)y=spot.top!=null?low-34:spot.y-(spot.r||10)-50;
    const about=kind?String(name).split(sep).pop():"";
    voiceMark=kind?askMark(kind,name):""; askBar.hidden=false; {
    askBar.style.width=w+"px";askBar.style.left=Math.max(12,Math.min(innerWidth-w-12,spot.x-w/2))+"px";
    askBar.style.bottom=-Math.max(70,Math.min(low,y+34))+"px"; // its box has no height and lies at the top
    askCap.textContent=about?"Only Foreman · about "+(about.length>34?about.slice(0,33)+"…":about):"Only Foreman";
    } voiceOpen();
  }
  function askOffer(spot,kind,name){
    chipHide();askFor={spot,kind,name};askChip.hidden=false;
    askChip.style.left=Math.max(12,Math.min(innerWidth-askChip.offsetWidth-12,spot.x-askChip.offsetWidth/2))+"px";
    askChip.style.top=Math.max(12,spot.y-(spot.r||10)-44)+"px";
    chipTimer=setTimeout(chipHide,7000);
  }
  // It stays one second for every two words, at least three, longer while the mouse is on it, and fades.
  const replyTime=text=>Math.max(3000,text.trim().split(/\s+/).length*500);
  function replyShow(r){
    if(!r||typeof r.id!=="string")return;
    const now=Date.now(),key=r.id+r.state;
    if(key===replySeen)return;
    replySeen=key;
    if(typeof r.idea==="string"&&r.idea){ // about an idea: it stands in the panel, under that idea
      if(now-r.t*1000>300000)return;
      const talk=ideaTalk.get(r.idea)||[];ideaTalk.set(r.idea,talk);
      let one=talk.find(x=>x.id===r.id);if(!one)talk.push(one={id:r.id,asked:String(r.asked||"")});
      one.said=r.state==="said"?String(r.text):r.state==="quiet"?"I could not think of an answer.":"";
      const open=path[0]==="suggestions"&&suggestionRows().find(s=>s.id===path[1]);
      if(open&&open.content_hash===r.idea){lastAction=now;render();setTimeout(()=>scroll.scrollTop=scroll.scrollHeight,40)}
      return;
    }
    const said=r.state==="said"&&r.text,age=now-r.t*1000,life=said?replyTime(String(r.text)):90000;
    reply.classList.toggle("reading",!said);reply.classList.remove("gone");
    replyName.textContent=r.to?"Foreman → "+r.to:"Foreman";
    replyText.textContent=said?String(r.text):r.private?"is thinking…":"is reading your message…";
    replyUntil=now+life;replyLast=now;
    reply.hidden=!(age<(said?life+5000:90000)&&(said||r.state==="reading"));
    if(!reply.hidden&&!replyRun)replyPlace();
  }
  function replyAge(){
    const now=Date.now();
    if(reply.matches(":hover,.hov"))replyUntil+=now-replyLast;
    replyLast=now;
    reply.classList.toggle("gone",now>replyUntil);
    if(now>replyUntil+900)reply.hidden=true;
  }
  let replySide=0,replyRun=false,replyX=0,replyY=0,replyAsk=0;
  // Above the icon, else below, left or right of it: the first place on the screen that covers no panel and not the bar.
  function replyPlace(){
    replyAge();if(reply.hidden){replyRun=false;return}
    const w=reply.offsetWidth,h=reply.offsetHeight,k=api.taskPoint("foreman"),low=root.getBoundingClientRect().top-90;
    let x=innerWidth/2-w/2,y=low-h-40;
    if(openBar===askBar){ // above the field, or below it where there is no room
      const a=askBar.getBoundingClientRect();x=a.left+a.width/2-w/2;y=a.top-30-h;if(y<12)y=a.bottom+10;
    }else if(k){
      const gap=(k.r||10)+16,spots=[[k.sx-w/2,k.sy-gap-h],[k.sx-w/2,k.sy+gap+14],[k.sx-gap-w,k.sy-h/2],[k.sx+gap,k.sy-h/2]];
      const now=Date.now();
      if(!replyRun||now-replyAsk>1000){ // panels are measured once a second, the icon is followed in every frame
        replyAsk=now;
        const walls=[...document.querySelectorAll("#hand,#feed,#outs,#chat,#win,#taskPulse,#browsers,#voicePilot,#clock,#orbitPanel")].map(e=>e.getBoundingClientRect()).filter(r=>r.width&&r.height);
        const free=([a,b])=>a>=12&&b>=12&&a+w<=innerWidth-12&&b+h<=low&&!walls.some(r=>a<r.right+8&&a+w>r.left-8&&b<r.bottom+8&&b+h>r.top-8);
        if(!replyRun||!free(spots[replySide]))replySide=Math.max(0,spots.findIndex(free));
      }
      [x,y]=spots[replySide];
    }
    x=Math.max(12,Math.min(innerWidth-w-12,x));y=Math.max(12,Math.min(low-h,y));
    if(!replyRun){replyX=x;replyY=y}else{replyX+=(x-replyX)*.2;replyY+=(y-replyY)*.2}
    replyRun=true;reply.style.transform="translate("+replyX.toFixed(1)+"px,"+replyY.toFixed(1)+"px)";
    requestAnimationFrame(replyPlace);
  }
  setInterval(()=>{
    if(!reply.hidden&&!replyRun)replyPlace();
    if(document.documentElement.classList.contains("gaming"))return;
    const s=document.createElement("script");s.src="foreman-reply-data.js?t="+Date.now();
    s.onload=()=>{s.remove();replyShow(window.FOREMAN_REPLY)};s.onerror=()=>s.remove();document.head.appendChild(s);
  },1500);
  function badge(k,n,tip,urgent=false){
    badges[k].hidden=!n;badges[k].textContent=n>99?"99+":n||"";
    tips[k].textContent=tip||services[k][0];btn[k].setAttribute("aria-label",tips[k].textContent);
    btn[k].classList.toggle("alert",urgent);
    if(folded)btn[k].hidden=!urgent;
  }
  window.telegramBadge=(n,on,u)=>{if(!inApp)return;telegramOn=!!on;btn.telegram.classList.toggle("on",telegramOn);
    const f=n=>Number(n).toLocaleString();
    let usage="Claude tokens today (Telegram only): usage unavailable";
    if(u){
      if(u.measured>0)usage=`Claude tokens today (Telegram only): ${f(u.input+u.output+u.created+u.read)} known (input ${f(u.input)}, output ${f(u.output)}, cache written ${f(u.created)}, cache read ${f(u.read)})`;
      else usage="Claude tokens today (Telegram only): no reported usage";
      if(u.unknown>0)usage+=`; ${f(u.unknown)} attempt(s) without reported usage`;
      usage+="; since tracking began";
    }
    badge("telegram",n,`Telegram${n?`: ${n} new for your bot`:""} · ${usage}`);
    Object.assign(tips.telegram.style,{whiteSpace:"normal",width:"max-content",maxWidth:"300px",lineHeight:"1.4",textAlign:"left"})};

  function flash(k){
    const b=btn[k];b.hidden=false;b.classList.remove("flash");void b.offsetWidth;b.classList.add("flash");
    if(folded)setTimeout(()=>{if(folded&&!b.classList.contains("alert"))b.hidden=true},2500);
  }
  function go(...route){
    const was=path[0];path=route;lastAction=Date.now();panel.hidden=!route.length;if(route[0]!=="outputs")outGrid=null;
    // back from a picture the place is kept; after some minutes, or when the dot says something is new, it starts at the newest
    if(was==="outputs"&&route[0]!=="outputs")outLeft=Date.now();
    if(was!=="outputs"&&route[0]==="outputs"&&(Date.now()-outLeft>300000||btn.outputs.classList.contains("alert"))){outVault=outKind="";outAt=0}
    for(const k in btn){btn[k].classList.toggle("on",route[0]===k);btn[k].setAttribute("aria-expanded",String(route[0]===k))}
    btn.telegram.classList.toggle("on",telegramOn);
    if(route.length){if(telegramOn)window.chrome.webview.postMessage("telegram away");scroll.scrollTop=0;render()} // it would lie over the panel
  }
  root.addEventListener("pointermove",()=>lastAction=Date.now());
  root.addEventListener("wheel",()=>lastAction=Date.now());
  window.addEventListener("mousedown",e=>{if(path.length&&!root.contains(e.target))go()},true);
  window.addEventListener("keydown",e=>{if(e.key==="Escape")go()});
  // Responsive graph. Only excess density can fold a vault. Activity overrides capacity.
  const tasks=()=>{
    const items=[],questions=new Set();
    for(const [v,h] of Object.entries(window.HANDOFF||{})){
      for(const [name,what,since,why] of h.active||[])items.push({v,name:mapName(name),type:"now",when:since||"",text:why||what});
      for(const s of h.plain||[]){
        const m=/^(\d{4}-\d\d-\d\d \d\d:\d\d) ([^:,]+), (needs you|now|done): (.+)$/i.exec(s);
        if(!m)continue;
        const [,when,name,type,text]=m, key=name+text;
        if(type==="needs you"){
          if(questions.has(key))continue;questions.add(key);
          // answered on the wallpaper: nothing left for the owner to do
          if(Object.values(window.HANDOFF||{}).some(o=>(o.messages||[]).some(a=>a.includes(' Owner to ')&&a.includes('Answer to "'+text+'": ')&&a.replace(/^\W+/,"").slice(0,16)>=when)))continue;
        }
        items.push({v,name:mapName(name),by:name,type,when,text,plain:true});
      }
    }
    return items.sort((a,b)=>b.when.localeCompare(a.when));
  };
  const opened=new Set();
  let lastObservation=now(),popPending=false,layout="";
  function observe(work){
    const before=lastObservation;lastObservation=now();
    function visit(v,t,quiet){
      if(!v||!t||t<=0||t>now()+10)return;
      if(t>(active.get(v)||0)){
        active.set(v,t);
        if(!quiet&&t>=before-4&&api.vault()!=="all"&&v!==nameAt(+api.vault()))popPending=true;
      }
    }
    const annex=window.ANNEX_NATIVE_CHAT?.(nameAt(0));
    for(const s of [...(api.live().sessions||[]),...(annex?[annex]:[])]){
      for(const n of s.notes||[])visit(groupOf(n.id),n.t);
      for(const n of s.events||[])if(n.n)visit(groupOf(n.n),n.t);
    }
    const bg=api.live().background;if(bg?.authoritative===true)for(const e of bg.discussionEvents||[])if(e&&["Claude","Codex"].includes(e.role)&&["read","contribution","handoff"].includes(e.kind)&&["Messages","Research ideas"].includes(e.note)&&Number.isFinite(e.t)&&now()-e.t>=-2&&now()-e.t<=20)visit("Conversation",e.t,true); for(const a of Object.values(window.ASSISTANT_ACTIVITY||{}))for(const n of a||[])visit(n.v,n.t);
    for(const [id,row] of Object.entries(window.READS?.notes||{})){
      for(const k of ["r","c"])if(row[k]?.[1])visit(groupOf(id),row[k][0]);
    }
    for(const r of work)if(r.type==="now")visit(r.v,Date.parse(r.when.replace(" ","T"))/1000);
    const next=new Set();
    for(const w of Object.values(window.CMDWIN||{}))if(w.open&&nameAt(+w.vault)){
      const name=nameAt(+w.vault);next.add(name);if(!opened.has(name))visit(name,now());
    }
    opened.clear();next.forEach(v=>opened.add(v));
  }
  function arrange(work){
    const all=list(),hot=new Set(work.filter(x=>x.type==="now"&&!x.plain).map(x=>x.v));
    for(const [k,t] of active)if(now()-t<480)hot.add(k);
    for(const name of opened)hot.add(name);
    const costs=all.map(v=>(v.nodes||[]).length+(v.links||[]).length*.06);
    // Calibrate against the smaller of the graph diameter and the visible desktop.
    const diameter=Math.min(innerHeight*.88,innerWidth*.84);
    const budget=Math.max(64,Math.round(diameter*diameter/1650));
    let size=costs.reduce((s,n)=>s+n,0);
    const order=all.map((_,i)=>i).filter(i=>!hot.has(nameAt(i))&&!pinned.has(nameAt(i)));
    order.sort((a,b)=>(a===0)-(b===0)||(active.get(nameAt(a))||0)-(active.get(nameAt(b))||0));
    const old=new Set(folds);folds.clear();
    for(const i of order){
      if(size<=budget||folds.size>=all.length-1)break;
      if(costs[i]<2)continue;
      folds.add(nameAt(i));size-=costs[i]-1;
    }
    const key=JSON.stringify([...folds].sort());
    if(key!==layout||popPending){
      const wake=[...old].some(n=>!folds.has(n)&&hot.has(n));
      if(api.refresh(popPending)){layout=key;popPending=false;if(wake)flash("vault")}
    }
  }
  let hubs=[];
  function graph(L,home){
    const nodes=[],links=[],parts=[];hubs=[];
    // Prefer a real Workspace coordination vault. Physical home still has its original IDs and paths.
    const central=L.findIndex(v=>String(v.name).trim().toLowerCase()==="workspace");
    const peers=L.map((_,i)=>i).filter(i=>i!==central);
    L.forEach((v,i)=>{
      const src=i?v:home,name=v.name,fold=folds.has(name);
      const angle=-Math.PI*.75+2*Math.PI*peers.indexOf(i)/Math.max(1,peers.length);
      const group=i===central?[0,0,0]:[525*Math.cos(angle),470*Math.sin(angle),135*Math.sin(angle*2+.35)];
      const at=nodes.length;
      if(!fold){
        for(const n of src.nodes||[])nodes.push({...n,id:fullId(i,n.id),orbitGroup:group,orbitVault:name});
        for(const [a,b] of src.links||[])links.push([a+at,b+at]);
      }
      const hub=nodes.length,id="\u25cc "+name,info={name,count:(src.nodes||[]).length,fold};
      hubs.push(id);parts[i]=hub;
      nodes.push({id,g:"top",w:fold?.95:.45,orbitHub:info,orbitGroup:group,orbitVault:name});
      if(!fold){
        let attached=false;
        (src.nodes||[]).forEach((n,j)=>{if(n.g==="top"){links.push([hub,at+j]);attached=true}});
        if(!attached&&at<hub)links.push([hub,at]);
      }
    });
    let center=central>=0?parts[central]:nodes.length;
    if(central<0){
      // Visual navigation anchor, never a file or a real vault. Disappears when real Workspace is registered.
      const id="__workspace_overview__";hubs.push(id);
      nodes.push({id,g:"top",w:.45,orbitHub:{name:"Workspace overview",count:0,fold:false,neutral:true},orbitGroup:[0,0,0]});
    }
    peers.forEach(i=>{if(parts[i]!==center)links.push([center,parts[i]]);});
    return {...home,nodes,links};
  }
  function labels(ctx,byId,w,h,hv){
    ctx.save();ctx.textAlign="center";ctx.textBaseline="middle";ctx.font='11px "Segoe UI",sans-serif';
    const areas=[];
    for(const id of hubs){
      const n=byId[id];if(!n?.orbitHub||n.birthVisibility===0||hv===n)continue;
      const {name,count,fold}=n.orbitHub,x=n.sx,y=n.sy;
      const text=name+(fold?"  +"+count:"");
      const width=ctx.measureText(text).width+16;
      if(x<0||x>w||y<0||y>h)continue;
      ctx.strokeStyle=fold?"#c6b9ef":"#9098ab96";ctx.beginPath();ctx.arc(x,y,n.r+3,0,Math.PI*2);ctx.stroke();
      const dx=Math.min(w-width/2-2,Math.max(width/2+2,x));
      let dy=y+n.r+15;
      if(areas.some(a=>Math.abs(dx-a[0])<(width+a[2])/2&&Math.abs(dy-a[1])<21))dy=y-n.r-15;
      areas.push([dx,dy,width]);
      ctx.fillStyle="#0e1119db";ctx.beginPath();ctx.roundRect(dx-width/2,dy-9,width,18,8);ctx.fill();
      ctx.fillStyle=fold?"#ddccff":"#c2c7d2";ctx.fillText(text,dx,dy);
    }
    ctx.restore();
  }
  function openVault(name){
    api.overview();
    if(folds.has(name)){active.set(name,now());arrange(tasks())}
    go("vault",name);
  }
  function hint(text){el(scroll,"div","hint",text)}
  function title(text){el(scroll,"div","title",text)}
  function row(label,sub,meta,fn){
    const line=el(scroll,fn?"button":"div","line"),body=el(line,"span");
    el(body,"b","",label);if(sub)el(body,"small","",sub);
    if(meta)el(line,"em","",meta);
    if(fn){action(line,fn);icon(line,"more")}
    return body;
  }
  function sat(group,label,value,sub,color,fn){
    const b=el(group,fn?"button":"div","sat");
    if(fn)action(b,fn,label);
    const d=el(b,"span","dot",value);d.style.setProperty("--c",color);
    el(b,"b","",label);if(sub)el(b,"small","",sub);return d;
  }
  function cluster(){return el(scroll,"div","cluster")}
  function status(obj){
    if(!obj?.ok)return "Waiting for data";
    return (obj.failed||now()-obj.ok>160?"Offline · last read ":"Updated ")+clock(obj.ok);
  }
  function openNote(i,id){
    const name=nameAt(i);
    api.overview();
    if(folds.has(name)){active.set(name,now());arrange(tasks())}
    go();api.note(api.vault()==="all"?fullId(i,id):id);
  }
  function vaultPage(){
    const [,name,folder]=path;
    if(!name){
      const g=cluster();
      list().forEach((v,i)=>{
        const n=nameAt(i);
        sat(g,n,(v.nodes||[]).length,folds.has(n)?"Folded":pinned.has(n)?"Pinned":"Open",tones[i%5],()=>openVault(n));
      });
      row("Show all vaults","Return to the combined graph",null,()=>{api.overview();go()});
      hint("Only crowded views fold inactive vaults. An assistant working in one opens it again.");
      return;
    }
    const i=api.list().findIndex(v=>v.name===name);
    if(i<0)return hint("This vault is no longer available.");
    const vault=list()[i],groups=new Map();
    for(const note of vault.nodes||[]){
      const key=note.g==="top"?"Main":note.g;
      if(!groups.has(key))groups.set(key,[]);
      groups.get(key).push(note);
    }
    if(!folder){
      row(pinned.has(name)?"Allow automatic folding":"Keep open even when crowded",null,pinned.has(name)?"Pinned":"Auto",()=>{
        if(pinned.has(name))pinned.delete(name);else pinned.add(name);
        set("pins",[...pinned]);arrange(tasks());render()
      });
      const g=cluster();
      [...groups].sort((a,b)=>b[1].length-a[1].length).forEach(([k,notes],j)=>sat(g,k,notes.length,vault.kind==="project"?"files":"notes",tones[j%5],()=>go("vault",name,k)));
    }else{
      const notes=groups.get(folder)||[];
      for(const n of [...notes].sort((a,b)=>(b.m||0)-(a.m||0))){
        const lastRead=window.READS?.notes?.[fullId(i,n.id)]?.r;
        row(n.id,lastRead?"Read "+stamp(lastRead[0])+" · "+lastRead[1]:n.m?"Changed "+stamp(n.m):name,null,()=>openNote(i,n.id));
      }
    }
  }
  function unread(r,key){return (r.events||[]).filter(e=>e.t>(seen[key]||0)).length}
  function gitEvent(e){
    const clean=x=>String(x??"").trim(), subject=clean(e.subject), detail=clean(e.detail);
    if(e.kind){
      const kind=e.kind, labels={push:"Push",branch:"New branch",check:"Checks",removed:"Removed branch",pr:"PR",issue:"Issue",comment:"Comment",release:"Release",updated:"Updated"};
      const thread=e.thread==="pr"?"PR":"Issue", topic=e.number?(kind==="comment"?thread:labels[kind])+" #"+e.number:"";
      let meta=[kind==="comment"?"Comment":topic||labels[kind]||kind,e.branch,kind==="push"&&Number.isInteger(e.count)&&e.count>0?e.count+(e.count===1?" commit":" commits"):"",e.state].filter(Boolean);
      if(kind==="comment"&&topic)meta.unshift(topic);
      return {subject:subject||"Subject unavailable",meta:meta.join(" · "),detail};
    }
    // Preserve historic evidence: split only the original recorded event, never infer an old subject from today's tip.
    const bits=clean(e.text).split(/\s*[·•�]\s*/);
    if(/^(Push|New branch)$/i.test(bits[0])&&bits.length>=2)return {subject:bits.slice(2).join(" · ")||"Commit subject unavailable",meta:[bits[0],bits[1]].join(" · "),detail:""};
    if(/^(PR|Issue) #\d+/i.test(bits[0])&&bits.length>=2)return {subject:bits.slice(1).join(" · "),meta:bits[0],detail:""};
    return {subject:clean(e.text)||"Update",meta:"",detail:""};
  }
  function gitEventRow(e,repo,isNew,fn){
    const v=gitEvent(e),sub=[repo,v.meta,isNew?"New":""].filter(Boolean).join(" \u00b7 ");
    const body=row(v.subject,sub,stamp(e.eventAt||e.t),fn),line=body.parentElement;line.classList.add("gitEvent");
    const symbols={push:"\u2197",branch:"+",check:"\u2713",removed:"−",pr:"#",issue:"!",comment:"\u25cf",release:"\u25c7",updated:"\u2022"};
    const mark=el(line,"span","gitIcon",symbols[e.kind]||(/^(Push|New branch)/i.test(e.text||"")?"\u2197":"\u2022"));line.insertBefore(mark,body);
    if(v.detail)el(body,"small","gitDetail",v.detail);
    line.title=[v.subject,sub,v.detail,stamp(e.eventAt||e.t)].filter(Boolean).join("\n");
  }
  function gitPage(){
    const d=data(),[,k,tab]=path;
    if(!k){
      if(!d.repos?.length)return hint("The local GitHub feed is unavailable.");
      const g=cluster();
      for(const key of d.repos){
        const r=d[key]||{},n=unread(r,key);
        sat(g,r.name||key,n||"✓",!r.ok||r.failed?"Offline":n?"unread":"Caught up",n?lilac:sky,()=>go("git",key));
      }
      title("Recent updates");
      const events=d.repos.flatMap(key=>(d[key].events||[]).map(e=>({...e,key}))).sort((a,b)=>b.t-a.t);
      if(!events.length)hint("Watching for new pushes, checks, pull requests, issues and releases.");
      for(const e of events.slice(0,8))gitEventRow(e,d[e.key].name,e.t>(seen[e.key]||0),()=>go("git",e.key));
      hint(status(d[d.repos[0]])+" · Checks about once a minute");
      return;
    }
    const r=d[k];if(!r?.ok)return hint("No data yet. Check the local GitHub connection.");
    const tabs={branches:"Branches",pulls:"Pull requests",checks:"Checks",issues:"Issues",releases:"Releases"};
    if(!tab){
      const g=cluster();
      for(const key of Object.keys(tabs)){
        const rows=key==="checks"?r.branches.filter(b=>b.check):r[key];
        const open=key==="pulls"||key==="issues";
        sat(g,tabs[key],open?rows.filter(p=>p.state==="OPEN").length:rows.length,open?"open":"",tones[Object.keys(tabs).indexOf(key)],()=>go("git",k,key));
      }
      if(unread(r,k))row("Mark updates as read",null,unread(r,k)+" new",()=>{seen[k]=r.events[0].t;set("seen",seen);tick();render()});
      for(const e of r.events)gitEventRow(e,r.name,e.t>(seen[k]||0));
      if(!r.events.length&&r.branches.length){
        title("Latest branch activity");
        for(const b of r.branches.slice(0,3))row(b.message,b.name+" · "+stamp(b.date),b.sha.slice(0,7));
      }
    }else{
      const rows=tab==="checks"?r.branches.filter(x=>x.check):r[tab]||[];
      if(!rows.length)hint(tab==="checks"?"GitHub has not reported checks for these branch tips.":"Nothing here yet.");
      for(const b of rows){
        if(b.sha)row(b.name,b.message+" · "+stamp(b.date),tab==="checks"?b.check:b.sha.slice(0,7));
        else if(b.tagName)row(b.tagName,stamp(b.publishedAt));
        else row("#"+b.number+" · "+b.title,stamp(b.updatedAt)+(b.reviewDecision?" · "+b.reviewDecision:""),b.state);
      }
    }
    hint(status(r));
  }
  function aiPage(work){
    const who=path[1],agents=[...new Set(["Claude","Codex",...(window.ASSISTANTS||[]).map(a=>mapName(a.signs||a.name)),...work.map(q=>q.name)])];
    const sessions=(api.live().sessions||[]).filter(q=>now()-q.last<480);
    if(!who){
      const g=cluster();
      agents.forEach((n,i)=>{
        const claims=work.filter(t=>!t.plain&&t.name===n);
        const count=sessions.filter(s=>mapName(s.tool)===n).length;
        const out=(window.USAGE||[]).find(u=>mapName(u.name)===n);
        sat(g,n,out?"–":claims.length||count||"·",out?"Out of usage":claims.length?"working":count?"recent":"idle",agentTone(n),()=>go("ai",n));
      });
      title("In progress");
      const active=work.filter(t=>!t.plain);
      if(!active.length)hint("No active claims.");
      for(const t of active)row(t.text,t.name+" · "+t.v,null,()=>go("ai",t.name));
      return;
    }
    const limits=api.live().tokens?.limits?.[who.toLowerCase()];
    const out=(window.USAGE||[]).find(u=>mapName(u.name)===who);
    if(out)hint("Out of usage"+(out.back?" · back "+out.back:""));
    if(limits)for(const [k,label] of [["h5","5 hours"],["wk","Weekly"]]){
      const [text,val,time]=api.limit(limits[k]);
      meter(label,val,text,time?"Resets "+time:"");
    }
    if(!limits&&!out)hint("No usage limits reported.");
    const mine=work.filter(t=>t.name===who);
    title("Current work");
    for(const s of sessions.filter(s=>mapName(s.tool)===who))row(s.short||s.title,s.act||s.phase,clock(s.last));
    for(const a of mine.filter(t=>!t.plain)){
      const simple=mine.find(t=>t.type==="now"&&t.plain&&t.v===a.v);
      row(simple?.text||a.text,a.v+" · "+a.when);
    }
    if(!mine.some(t=>!t.plain)&&!sessions.some(s=>mapName(s.tool)===who))hint("No current work reported.");
    title("Completed");
    const done=mine.filter(t=>t.type==="done").slice(0,8);
    for(const t of done)row(t.text,t.v+" · "+t.when);
    if(!done.length)hint("No completions in the current handoff.");
  }
  let needPick="",needHeld=null;
  function needsPage(work){
    const needs=work.filter(x=>x.type==="needs you"),key=t=>t.when+t.by+t.text;
    // the open field keeps its own question, also when that one is taken off the list meanwhile: the words go there
    const held=openBar===sayBar&&needHeld&&!needs.some(t=>key(t)===needHeld.key)?needHeld:null;if(held)sayWant=held;
    if(!needs.length)return hint("Nothing needs you right now.");
    const at=held?null:needs.find(t=>key(t)===needPick)||needs[0];
    for(const t of needs){
      const body=row(t.text,t.by+" · "+t.when,needs.length<2?"":t===at?"Answering":"Answer",()=>{needPick=key(t);render();sayOpen()});
      body.parentElement.classList.toggle("picked",t===at);
    }
    if(held)return;
    if(api.answer)row("Open the chat instead",at.by,null,()=>{go();api.answer(at.by)});
    // the same mark as in the Handoff panel: owner-message.ps1 finds the question by it and sends the answer to who asked
    sayWant={key:key(at),tab:"answer",mark:at.when.replace(/\D/g,"")+askHash(at.by+at.text),cap:"Answer "+at.by+(needs.length>1?" · "+at.text:""),hint:"Type your answer here, Enter sends it"};
  }
  // Every picture and clip of every vault. The list stands in
  // outputs-data.js and is read only while this panel is open; the files open from where they are. Where that cannot be (the
  // phone, or before the list is there) the newest ones of live-data.js are shown, as before.
  let outAll=null,outStamp="",outAsked=0,outGrid=null,outVault="",outKind="",outAt=0,outLeft=0;
  const OUT_PAGE=24,isClip=s=>/\.(mp4|webm)$/i.test(s);
  const fileUrl=p=>"file:///"+p.replace(/\\/g,"/").split("/").map((s,i)=>i?encodeURIComponent(s):s).join("/");
  function loadOutputs(){
    const want=api.live().outputStamp;
    if(location.protocol!=="file:"||!want||want===outStamp||Date.now()-outAsked<3000)return;
    outAsked=Date.now();
    const s=document.createElement("script");s.src="outputs-data.js?t="+Date.now();
    s.onerror=()=>s.remove();
    s.onload=()=>{
      s.remove();const d=window.OUTPUTS;window.OUTPUTS=null;if(!d||!Array.isArray(d.sets))return;
      outStamp=d.stamp;outAll=[];
      for(const q of d.sets)for(const [p,t,size] of q.files||[])outAll.push({v:q.v,name:p.slice(p.lastIndexOf("\\")+1),path:p,url:fileUrl(p),kind:isClip(p)?"video":"image",size,t});
      outAll.sort((a,b)=>b.t-a.t);
      if(path[0]==="outputs"&&!path[1])render();
    };
    document.head.appendChild(s);
  }
  function outputPage(){
    loadOutputs();
    const media=outAll||api.live().outputs||[],docs=(data().docs?.files||[]).map(o=>({...o,kind:"document"}));
    const all=[...media,...docs].sort((a,b)=>b.t-a.t);
    if(!all.length)return hint("No outputs yet.");
    const pick=(box,label,n,on,fn)=>{const b=action(el(box,"button",on?"on":"",label),()=>{fn();outAt=0;scroll.scrollTop=0;render()});el(b,"i","",num(n))};
    const names=[...new Set(all.map(o=>o.v||nameAt(0)))].map(v=>[v,all.filter(o=>(o.v||nameAt(0))===v).length]).sort((a,b)=>b[1]-a[1]);
    if(outVault&&!names.some(x=>x[0]===outVault))outVault="";
    const vaults=el(scroll,"div","channels");pick(vaults,"All vaults",all.length,!outVault,()=>outVault="");
    for(const [v,n] of names)pick(vaults,v,n,outVault===v,()=>outVault=v);
    const here=outVault?all.filter(o=>(o.v||nameAt(0))===outVault):all,kinds=el(scroll,"div","channels");
    pick(kinds,"Everything",here.length,!outKind,()=>outKind="");
    for(const [k,label] of [["image","Pictures"],["video","Videos"],["document","Documents"]])pick(kinds,label,here.filter(o=>o.kind===k).length,outKind===k,()=>outKind=k);
    const shown=outKind?here.filter(o=>o.kind===outKind):here;
    if(!shown.length)return hint("Nothing of this kind here.");
    const pages=Math.ceil(shown.length/OUT_PAGE);outAt=Math.max(0,Math.min(outAt,pages-1));
    const part=shown.slice(outAt*OUT_PAGE,(outAt+1)*OUT_PAGE),key=part.map(o=>(o.url||o.folder+"/"+o.name)+o.t).join("|");
    // the same page drawn again keeps its pictures, so that they are not read anew every few seconds
    if(outGrid?.key===key)scroll.appendChild(outGrid.node);
    else{
      const g=cluster();outGrid={key,node:g};
      for(const o of part){
        const ext=o.name.split(".").pop().toUpperCase().slice(0,4),doc=o.kind==="document";
        const d=sat(g,o.name,doc?ext:"",o.v||nameAt(0),doc?sky:pink,()=>{
          if(doc)go("outputs",o.name,o.folder,o.v);
          else{const among=outKind==="video"||outKind==="image"?shown:shown.filter(x=>x.kind!=="document");api.overview();go();api.media(o,among)}
        });
        d.parentElement.classList.add("media");d.parentElement.title=o.name+" · "+stamp(o.t);
        if(!doc&&/^(outputs-cache\/[^/\\]+|file:\/\/\/[A-Za-z]:\/.+)$/.test(o.url||"")){
          const vid=o.kind==="video",m=el(d,vid?"video":"img");
          m.onerror=()=>{m.remove();d.textContent=ext};
          if(vid){m.muted=true;m.preload="metadata"}else{m.loading="lazy";m.decoding="async"}
          m.src=o.url+(vid?"#t=0.5":"");
        }
      }
    }
    if(pages>1){
      const nav=el(scroll,"div","channels pages"),to=(label,n,off,what)=>{const b=el(nav,"button","",label);b.disabled=off;if(!off)action(b,()=>{outAt=n;scroll.scrollTop=0;render()},what)};
      to("«",0,!outAt,"Newest");to("Newer",outAt-1,!outAt,"Newer");
      el(nav,"span","",`${num(outAt*OUT_PAGE+1)} to ${num(outAt*OUT_PAGE+part.length)} of ${num(shown.length)}`);
      to("Older",outAt+1,outAt>=pages-1,"Older");to("»",pages-1,outAt>=pages-1,"Oldest");
    }
  }
  function documentPage(){
    const [,name,folder,v]=path;
    const file=data().docs?.files?.find(o=>o.name===name&&o.folder===folder&&o.v===v);
    row(name,folder+" · "+v,file?Math.ceil(file.size/1024)+" KB":"");
    const i=api.list().findIndex(a=>a.name===v);
    if(i>=0&&list()[i].nodes.some(n=>n.id===folder))row("Open session note",stamp(file?.t),null,()=>openNote(i,folder));
    else hint("Saved in the vault’s _outputs folder.");
  }
  function meter(label,v,value,sub){
    const b=row(label,sub,value||(v==null?"—":v+"%"));
    if(v!=null)el(el(b,"div","meter"),"i").style.width=Math.max(0,Math.min(100,v))+"%";
  }
  function pcPage(){
    const p=data().pc||{};
    for(const [k,label] of [["cpu","CPU"],["gpu","GPU"],["ram","Memory"]]){
      const live=$("u_"+k)?.querySelector(".num")?.textContent;
      meter(label,live?Number(live):p[k],null,live?"Live · Lively":status(p));
    }
    row("GPU temperature",status(p),p.temperature==null?"Unavailable":p.temperature+" °C");
  }
  function gamePage(){
    const r=data().game;
    if(!r?.ok)return hint("Waiting for the local Roblox feed.");
    title(r.name);
    const g=cluster();
    for(const [label,k,c] of [["Playing","playing",mint],["Favorites","favoritedCount",amber],["Visits","visits",sky]]){
      const n=r[k],d=sat(g,label,n>=1000?Intl.NumberFormat([], {notation:"compact"}).format(n):num(n),"",c);
      d.title=num(n);
    }
    row("Experience updated",stamp(r.updated));
    hint(status(r));
    if(!seen.game||seen.game!==r.updated){seen.game=r.updated;set("seen",seen)}
  }
  // Any project folder can be shown beside the vaults: ask an assistant to connect it, or choose the folder in a small box.
  function addPage(){
    row("Message","Ask an AI to connect it",null,()=>{go();api.addProject("message")});
    row("Manual","Choose its folder yourself",null,()=>{go();api.addProject("manual")});
    for(const v of list().filter(v=>v.kind==="project"))row(v.name,"Shown now",(v.nodes||[]).length,()=>openVault(v.name));
    hint("Its files show as dots, and light up while an AI works on them. Nothing in the project is changed.");
  }
  function dayPage(){
    const d=new Date(),day=[d.getFullYear(),String(d.getMonth()+1).padStart(2,"0"),String(d.getDate()).padStart(2,"0")].join("-");
    const book=data().book,hours=book?.day===day?book.hours:{};
    if(!book?.ok&&window.READS?.day===day){
      for(const [id,notes] of Object.entries(window.READS.notes))for(const k of ["r","c"]){
        if(!notes[k]?.[1])continue;
        const [t,name]=notes[k],slot=hours[date(t).getHours()]??={};
        (slot[name]??={r:[],c:[]})[k].push(id);
      }
    }
    // one assistant can sign with two names: they are one ring, and a note both names touched counts once
    for(const h in hours){
      const one={};
      for(const [name,q] of Object.entries(hours[h])){const o=one[mapName(name)]??={r:[],c:[]};for(const k of ["r","c"])o[k]=[...new Set(o[k].concat(q[k]||[]))]}
      hours[h]=one;
    }
    const names=[...new Set(Object.values(hours).flatMap(h=>Object.keys(h)))].sort();
    const dial=el(scroll,"div","dial"),svg=document.createElementNS("http://www.w3.org/2000/svg","svg");
    svg.setAttribute("viewBox","0 0 180 180");dial.appendChild(svg);
    const counts={},all=new Set();
    const byHour=h=>Object.entries(hours[h]||{}).filter(([,v])=>v.r.length||v.c.length);
    for(let i=0;i<Math.max(1,names.length);i++){
      const radius=81-i*Math.min(9,34/Math.max(1,names.length-1)),arc=2*Math.PI*radius/24;
      for(let h=0;h<24;h++){
        const n=names[i],q=hours[h]?.[n],c=document.createElementNS(svg.namespaceURI,"circle");
        if(q){
          for(const id of [...q.r,...q.c])all.add(id);
          counts[n]=(counts[n]||0)+1;
        }
        const props={cx:90,cy:90,r:radius,fill:"none",stroke:q?agentTone(n):"#282e39","stroke-width":Math.min(6,29/Math.max(1,names.length)),"stroke-dasharray":(arc-2)+" 600",transform:"rotate("+(h*15-90)+" 90 90)"};
        for(const [k,v] of Object.entries(props))c.setAttribute(k,v);
        if(q)c.onclick=()=>go("day",h);
        c.style.pointerEvents=q?"visibleStroke":"none";svg.appendChild(c);
      }
    }
    const center=el(dial,"strong","",all.size);center.style.pointerEvents="none";el(center,"small","","notes today");
    function hour(h){return (h%12||12)+(h<12?" AM":" PM")}
    if(path.length>1){
      title(hour(path[1])+" – "+hour((path[1]+1)%24));
      for(const [name,q] of byHour(path[1]))row(name,q.r.length+" read · "+q.c.length+" changed",[...new Set(q.r.concat(q.c))].length+" notes");
    }else{
      names.forEach((n,i)=>{const l=row(mapName(n),"",counts[n]+" active hours");l.style.color=agentTone(n)});
      for(let h=23;h>=0;h--)if(byHour(h).length)row(hour(h),byHour(h).map(x=>mapName(x[0])).join(" · "),null,()=>go("day",h));
    }
    hint("Midnight is at the top. Each mark shows an hour with recorded note activity. Earlier hours may be incomplete.");
  }
  // Channels: one for every project and vault with work in it. foreman_channels.py writes channels-data.js.
  const ideaTalk=new Map();let channel=get("channel","");
  const channels=()=>window.CHANNELS?.list||[];
  const channelOf=s=>window.CHANNELS?.of?.[s.id]||nameAt(0);
  function suggestionRows(){return Array.isArray(suggestionCatalog?.suggestions)?suggestionCatalog.suggestions:[]}
  function suggestionKey(s){return s.id+":"+s.content_hash}
  function suggestionEligible(s){return !!s&&/^(?:r[0-9]{1,12}|d-[0-9a-f]{32})$/.test(s.id)&&/^[0-9a-f]{64}$/.test(s.content_hash)&&s.status==="proposed"&&s.approval_status==="not_approved"&&s.dispatch_status==="not_sent"&&s.scope!=="manual_review"}
  function suggestionStatus(s){
    if(suggestionSent.has(suggestionKey(s))&&s.approval_status==="not_approved")return "Approval recorded · awaiting Foreman";
    const states={proposed:"Ready for review",review_required:"Manual review",approved_pending:"Approved · awaiting assignment",assigned:"Assigned",blocked:"Blocked",stale_approval:"Changed · review again"};
    return states[s.status]||"Status unavailable";
  }
  function requestSuggestions(force=false){
    if(!inApp)return;const n=Date.now(),wait=path[0]==="suggestions"?12000:60000;
    if(!force&&n-suggestionLast<wait)return;suggestionLast=n;window.chrome.webview.postMessage("suggestions:get");
  }
  if(inApp)window.chrome.webview.addEventListener("message",e=>{
    const m=e.data;if(!m||typeof m!=="object")return;
    if(m.kind==="suggestionsCatalog"){suggestionCatalog=m.catalog||null;suggestionLoaded=true;if(path[0]==="suggestions")render();}
    if(m.kind==="suggestionsApproval"&&m.result){const r=m.result;for(const key of [...suggestionPending])if(key.startsWith(String(r.id)+":")){suggestionPending.delete(key);if(r.ok)suggestionSent.add(key);}suggestionNote=String(r.message||"");if(path[0]==="suggestions")render();requestSuggestions(true);}
  });
  function suggestionsPage(){
    if(!inApp){hint("Open the installed wallpaper to review and approve local suggestions.");return;}
    if(!suggestionLoaded){hint("Reading the local suggestion catalog…");requestSuggestions();return;}
    if(!suggestionCatalog){hint("Foreman’s local suggestion catalog is not available yet.");return;}
    const [,id]=path,rows=suggestionRows();
    if(id){
      const s=rows.find(x=>x.id===id);if(!s){hint("This suggestion is no longer available. Return to the list.");return;}
      const key=suggestionKey(s),card=el(scroll,"div","suggestionDetail");
      el(card,"b","suggestionTitle",s.title||"Untitled suggestion");el(card,"small","suggestionMeta",[s.author,suggestionStatus(s)].filter(Boolean).join(" · "));
      el(card,"p","suggestionFull",s.summary||"No summary supplied.");
      const scope=el(card,"div","suggestionScope");el(scope,"small","","Assign to: "+String(s.role||"Unavailable"));el(scope,"small","","Scope: "+String(s.scope||"Unavailable"));
      if(Array.isArray(s.source_urls)&&s.source_urls.length){el(card,"small","suggestionLabel","Sources");for(const u of s.source_urls)el(card,"small","suggestionSource",u);}
      if(s.original_reference)el(card,"small","suggestionHash","Original reference: "+String(s.original_reference));
      if(Array.isArray(s.responses)&&s.responses.length){
        el(card,"small","suggestionLabel","Supporting discussion (not separately approved)");
        for(const n of s.responses){const q=el(card,"div","suggestionResponse");el(q,"b","",String(n.author||"Contributor"));el(q,"p","suggestionFull",String(n.summary||""));for(const u of n.source_urls||[])el(q,"small","suggestionSource",u);}
      }
      if(s.blocked_reason)el(card,"p","suggestionBlock",s.blocked_reason);
      el(card,"small","suggestionHash","Exact version: "+String(s.content_hash||"").slice(0,12));
      if(suggestionNote)el(card,"small","suggestionNotice",suggestionNote);
      const approve=el(card,"button","suggestionApprove",suggestionPending.has(key)?"Awaiting native confirmation…":suggestionSent.has(key)?"Approval recorded":"✓ Approve exact proposal");
      approve.type="button";approve.disabled=!suggestionEligible(s)||suggestionPending.has(key)||suggestionSent.has(key);
      approve.title="Approve only this exact proposal; Foreman revalidates before assignment. A local confirmation dialog will open.";
      approve.addEventListener("click",e=>{
        e.stopPropagation();if(!e.isTrusted||approve.disabled||!suggestionEligible(s)||suggestionPending.has(key)||suggestionSent.has(key))return;
        suggestionPending.add(key);suggestionNote="Confirm the exact scope in the local owner dialog.";lastAction=Date.now();render();
        window.chrome.webview.postMessage("suggestions:approve:"+s.id+":"+s.content_hash);
      });
      if(!suggestionEligible(s)&&!suggestionSent.has(key))hint("This suggestion is not eligible for automatic assignment. Review only.");
      for(const x of ideaTalk.get(s.content_hash)||[]){
        if(x.asked){const q=el(scroll,"div","ideaSaid you");el(q,"b","","You");el(q,"p","",x.asked)}
        const a=el(scroll,"div","ideaSaid");el(a,"b","","Foreman");el(a,"p",x.said?"":"wait",x.said||"is thinking…");
      }
      sayWant={tab:"foreman",mark:askMark(5,s.content_hash),cap:"Only Foreman · talking approves nothing",hint:"Ask Foreman about this idea"};
      return;
    }
    const now1=channels().find(c=>c.name===channel),mine=now1?rows.filter(s=>channelOf(s)===now1.name):rows;
    if(channels().length){
      const tabs=el(scroll,"div","channels"),ready=list=>list.filter(s=>suggestionEligible(s)&&!suggestionSent.has(suggestionKey(s))).length;
      for(const c of [null,...channels()]){
        const n=ready(c?rows.filter(s=>channelOf(s)===c.name):rows),b=action(el(tabs,"button",(c?.name||"")===(now1?.name||"")?"on":"",c?c.label:"All"),()=>{channel=c?c.name:"";set("channel",channel);scroll.scrollTop=0;render()});
        if(n)el(b,"i","",n);
      }
    }
    if(now1)sayWant={tab:"channel",mark:askMark(3,now1.name),cap:now1.label+" channel",hint:"Write about "+now1.label};
    title(now1?"Ideas for "+now1.label:"All ideas");
    const ordered=mine.slice().sort((a,b)=>Number(suggestionEligible(b))-Number(suggestionEligible(a)));
    if(!ordered.length)hint(now1?"No ideas here yet. The assistants take turns through the channels.":"No suggestions have been recorded yet.");
    for(const s of ordered){
      const body=row(s.title||"Untitled suggestion",[s.author,s.role,suggestionStatus(s)].filter(Boolean).join(" · "),suggestionEligible(s)&&!suggestionSent.has(suggestionKey(s))?"Review":"",()=>{suggestionNote="";go("suggestions",s.id)});
      body.parentElement.classList.add("suggestionRow");el(body,"small","suggestionExcerpt",s.summary||"No summary supplied");
    }
    // what was said besides the ideas above
    const said=(now1?.talk||[]).filter(x=>!/^(NEW\b|R\d+\s*[-–—])/i.test(x.text)).slice(-5).reverse();
    if(said.length){title("Said here");for(const x of said)row(x.text,x.who+" · "+x.t)}
    if(ordered.length)hint("Open an idea to read it, ask Foreman about it or approve it.");
  }
  function render(){
    if(!path.length)return;
    const keep=scroll.scrollTop,[k,sub,tab]=path,work=tasks();
    header.replaceChildren();scroll.replaceChildren();sayWant=null;
    panel.style.setProperty("--ink",services[k][1]);
    if(path.length>1)icon(action(el(header,"button"),()=>go(...(k==="outputs"?["outputs"]:path.slice(0,-1))),"Back"),"back");else icon(header,k);
    const label=k==="git"&&sub?(tab?({pulls:"Pull requests",branches:"Branches",checks:"Checks",issues:"Issues",releases:"Releases"})[tab]:data()[sub]?.name):k==="day"?"Today":k==="suggestions"&&sub?"Suggestion":k==="outputs"&&sub?"Document":tab||sub||services[k][0];
    el(header,"strong","",label);
    icon(action(el(header,"button"),()=>go(),"Close"),"close");
    ({git:gitPage,vault:vaultPage,ai:aiPage,needs:needsPage,suggestions:suggestionsPage,day:dayPage,outputs:sub?documentPage:outputPage,pc:pcPage,game:gamePage,add:addPage})[k](work);
    sayFor(sayWant);
    scroll.scrollTop=keep;if(keep)setTimeout(()=>scroll.scrollTop=keep); // foreman-help.js adds to the page right after this
  }
  let loading=false;
  function load(){
    if(loading)return;loading=true;
    const s=document.createElement("script");s.src="orbit-data.js?t="+Date.now();
    s.onload=s.onerror=()=>{s.remove();loading=false;tick()};document.head.appendChild(s);
    const c=document.createElement("script");c.src="channels-data.js?t="+Date.now();c.onload=c.onerror=()=>c.remove();document.head.appendChild(c);
  }
  function tick(){
    const work=tasks(),d=data(),live=api.live();observe(work);arrange(work);
    const gh=(d.repos||[]).reduce((s,k)=>s+unread(d[k],k),0);
    badge("git",gh,"GitHub · "+(gh?gh+" unread":d.repos?.length?d.repos.length+" repositories":"waiting"),!!gh);
    for(const key of d.repos||[]){
      const r=d[key],t=r.events?.[0]?.t||0;
      if(last[key]!=null&&t>last[key]&&now()-t<100){
        flash("git");
        if(r.files?.length)requestAnimationFrame(()=>{
          const a=btn.git.getBoundingClientRect();api.pulse(r.files,{sx:a.left+a.width/2,sy:a.top+a.height/2},key);
        });
      }
      last[key]=t;
    }
    badge("vault",folds.size,"Vaults · "+(list().length-folds.size)+" expanded");
    const claims=work.filter(t=>!t.plain),needs=work.filter(t=>t.type==="needs you");
    const working=new Set(claims.map(t=>t.name));
    for(const s of live.sessions||[])if(now()-s.last<150)working.add(mapName(s.tool));
    badge("ai",working.size,"Assistants · "+working.size+" recently active");
    const signature=claims.map(t=>t.name+t.v+t.when).join("|");
    if(last.claims&&signature!==last.claims)flash("ai");last.claims=signature;
    requestSuggestions();const sc=suggestionRows().filter(x=>suggestionEligible(x)&&!suggestionSent.has(suggestionKey(x))).length;badge("suggestions",sc,"Suggestions"+(sc?" · "+sc+" ready for review":""));
    badge("needs",needs.length,"Needs you · "+needs.length,needs.length>0);
    if(last.needs!=null&&last.needs<needs.length)flash("needs");last.needs=needs.length;
    const latest=Math.max(0,...(live.outputs||[]).map(q=>q.t),...(d.docs?.files||[]).map(q=>q.t));
    if(latest&&last.output&&latest>last.output&&latest>=started)flash("outputs");
    if(latest){last.output=latest;if(!seen.output||latest<started)seen.output=Math.max(seen.output||0,latest);if(path[0]==="outputs"&&seen.output!==latest){seen.output=latest;set("seen",seen)}}
    badge("outputs",latest>seen.output?"•":0,"Outputs"+(latest?" · "+stamp(latest):""),latest>seen.output);
    const game=d.game;
    if(game?.ok){
      if(!seen.game){seen.game=game.updated;set("seen",seen)}
      const changed=seen.game!==game.updated;
      if(last.game&&(last.game!==game.updated||last.favorites!==game.favoritedCount||last.playing!==game.playing))flash("game");
      last.favorites=game.favoritedCount;last.playing=game.playing;
      last.game=game.updated;
      badge("game",changed?"•":game.playing,"Roblox · "+game.playing+" playing · "+game.favoritedCount+" favorites",changed);
    }
    const pc=d.pc||{};
    badge("pc",0,"System"+(pc.temperature!=null?" · GPU "+pc.temperature+" °C":""));
    const idle=Date.now()-lastAction;
    if(idle>45000&&path.length&&!root.matches(":hover"))go();
    root.classList.toggle("quiet",!path.length&&idle>20000);
    const key=[path.join("/"),d.generated,path[0]==="pc"?Math.floor(now()/2):Math.floor(now()/10),layout,needs.length,claims.length,Math.floor(now()/15)].join("|");
    if(key!==screenKey&&path.length&&!root.matches(":active")){
      if(!root.matches(":hover")||path[0]==="pc"||screenKey.split("|")[1]!==String(d.generated)||screenKey.split("|").slice(3,6).join("|")!==[layout,needs.length,claims.length].join("|")){
        screenKey=key;render();
      }
    }
  }
  for(const n of get("pins",[]))pinned.add(n);
  // The existing side panels stay open during work. A quiet one can rest as an icon. The Handoff panel never does: it is
  // the main thing on the right.
  for(const [id,key,label] of [["chat","ai","Chat"],["feed","day","Activity"]]){
    const p=$(id); if(!p)continue;
    const rest=action(el(p,"button","orbitRest"),()=>{p.removeAttribute("data-rest");p.orbitTime=now()},label);
    icon(rest,key);rest.title=label;
    p.orbitTime=now();
    p.addEventListener("pointermove",()=>p.orbitTime=now());
    p.addEventListener("mousedown",()=>p.orbitTime=now());
    setInterval(()=>{
      const inUse=p.matches(":hover,:focus-within,.docked,.min")||p.style.display==="none";
      const busy=(api.live().sessions||[]).some(s=>now()-s.last<150);
      if(inUse||busy)p.orbitTime=now();
      if(inUse||busy||now()-p.orbitTime<120)p.removeAttribute("data-rest");else p.setAttribute("data-rest","");
    },3000);
  }
  setTimeout(()=>{tick();load()},150);
  setInterval(tick,2000);setInterval(load,10000);
  window.orbitIdea={open:id=>{if(path[1]!==id)go("suggestions",id)},chat:()=>sayOpen()}; // for foreman-help.js
  return {graph,labels,openVault,askForeman,askOffer};
};
