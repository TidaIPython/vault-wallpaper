// ACTIVE | Claude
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
  const mapName=name=>/claude/i.test(name)?"Claude":/codex|chatgpt/i.test(name)?"Codex":name;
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
    add:"M3 7V5h6l2 2h10v5M3 7v12h9M18 14v8M14 18h8",say:"M4 4h16v12H10l-5 4v-4H4Z",folder:"M3 5h6l2 2h10v12H3Z",
    telegram:"M21 4 3 11l6 2.5M21 4l-3.5 15L9 13.500M21 4 9 13.500V20l3.500-4",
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
  const bar=el(root,"nav");bar.id="orbitBar";bar.setAttribute("aria-label","Live dashboard");
  const services={git:["GitHub",lilac],vault:["Vaults",sky],ai:["Assistants",mint],outputs:["Outputs",pink],
    day:["Today",lilac],needs:["Needs you",amber],pc:["System",mint],add:["Add project",lilac],telegram:["Telegram",sky],fold:["Fold controls","#adb3bf"]};
  const btn={},badges={},tips={};
  const inApp=!!window.chrome?.webview; // the app lays Telegram over the page, so a browser has no such button
  let telegramOn=false;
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
    for(const k in services)if(k!=="fold")btn[k].hidden=(v&&!btn[k].classList.contains("alert"))||(k==='git'&&!data().repos)||(k==="telegram"&&!inApp);
    btn.fold.querySelector("svg").style.transform=v?"rotate(180deg)":"";
    btn.fold.setAttribute("aria-label",tips.fold.textContent=v?"Show controls":"Fold controls");
  }
  for(const [k,[label,c]] of Object.entries(services)){
    const b=btn[k]=action(el(bar,"button","service "+k),()=>{
      if(k==="fold"){go();toggleBar(!folded);return}
      if(k==="telegram"){go();window.chrome.webview.postMessage("telegram");return}
      if(path[0]===k)return go();
      go(k);
      // The bell goes straight to the chat that asks. With several asking, the list is there to choose from.
      if(k==="needs"&&api.answer){
        const who=[...new Set(tasks().filter(t=>t.type==="needs you").map(t=>t.by))];
        if(who.length===1)api.answer(who[0]);
      }
    },label);
    b.style.setProperty("--tone",c);icon(b,k);
    badges[k]=el(b,"span","badge");badges[k].hidden=true;
    tips[k]=el(b,"span","tip",label);
  }
  btn.telegram.hidden=!inApp;
  // The bubble above the middle of the bar (owner, 2027-01-01): a click opens a small bar to write to every assistant.
  // The words are typed in the same field as the message box of the Handoff panel (owner-message.ps1, laid inside the bar).
  const quick=action(el(root,"button"),()=>quickOpen(),"Message every AI");quick.id="quickSay";icon(quick,"say");
  const quickBar=el(root,"div");quickBar.id="quickBar";quickBar.hidden=true;el(quickBar,"span","","Message everyone");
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
  function quickFlag(fn){
    const s=document.createElement("script");s.src="message-data.js?t="+Date.now();
    s.onload=()=>{s.remove();fn(window.SAYING||0)};s.onerror=()=>{s.remove();fn(null)};document.head.appendChild(s);
  }
  function quickClose(){clearInterval(quickTimer);quickTimer=0;quickBar.hidden=true;quickBar.classList.remove("on");quickBar.style.height="";quick.hidden=false}
  function quickOpen(){
    if(quickTimer)return;go();
    quickFlag(n=>{
      if(n===null||n||quickTimer)return;
      const previous=window.QUICK_SENT; // the field is open somewhere else already
      quick.hidden=true;quickBar.hidden=false;
      const r=quickBar.getBoundingClientRect(),part=(v,of)=>Math.max(0,Math.min(10000,Math.round(v/of*10000))),at=Date.now();let seen=false;
      new Image().src="http://127.0.0.1:47613/say?x="+part(r.left+14,innerWidth)+"&y="+part(r.top+2,innerHeight)+"&w="+part(r.width-28,innerWidth)+"&h="+part(r.height-4,innerHeight)+"&l="+(document.body.classList.contains("light")?1:0)+"&to=quick&t="+at;
      const timer=quickTimer=setInterval(()=>quickFlag(n=>{
        if(quickTimer!==timer)return;lastAction=Date.now();
        if(n){seen=true;quickBar.classList.add("on");quickBar.style.height=34+(Math.min(8,n)-1)*(window.SAYROW||18)+"px"}
        else {
          const receipt=window.QUICK_SENT;
          const fresh=n===0 && receipt && receipt!==previous && /^[a-f0-9]{32}:[A-Za-z,]+$/.test(receipt);
          if(fresh || (n===0 && seen) || (!seen && Date.now()-at>6000)){
            quickClose();
            if(fresh)receipt.split(":")[1].split(",").forEach(taskFlight);
          }
        }
      }),100);
    });
  }
  function badge(k,n,tip,urgent=false){
    badges[k].hidden=!n;badges[k].textContent=n>99?"99+":n||"";
    tips[k].textContent=tip||services[k][0];btn[k].setAttribute("aria-label",tips[k].textContent);
    btn[k].classList.toggle("alert",urgent);
    if(folded)btn[k].hidden=!urgent;
  }
  window.telegramBadge=(n,on)=>{if(!inApp)return;telegramOn=!!on;btn.telegram.classList.toggle("on",telegramOn);badge("telegram",n,n?`Telegram: ${n} new for your bot`:"")};
  function flash(k){
    const b=btn[k];b.hidden=false;b.classList.remove("flash");void b.offsetWidth;b.classList.add("flash");
    if(folded)setTimeout(()=>{if(folded&&!b.classList.contains("alert"))b.hidden=true},2500);
  }
  function go(...route){
    path=route;lastAction=Date.now();panel.hidden=!route.length;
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
    function visit(v,t){
      if(!v||!t||t<=0||t>now()+10)return;
      if(t>(active.get(v)||0)){
        active.set(v,t);
        if(t>=before-4&&api.vault()!=="all"&&v!==nameAt(+api.vault()))popPending=true;
      }
    }

    for(const s of api.live().sessions||[]){
      for(const n of s.notes||[])visit(groupOf(n.id),n.t);
      for(const n of s.events||[])if(n.n)visit(groupOf(n.n),n.t);
    }
    for(const a of Object.values(window.ASSISTANT_ACTIVITY||{}))for(const n of a||[])visit(n.v,n.t);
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
    L.forEach((v,i)=>{
      const src=i?v:home,name=v.name,fold=folds.has(name);
      const angle=-Math.PI*.75+2*Math.PI*(i-1)/Math.max(1,L.length-1);
      const group=i?[525*Math.cos(angle),470*Math.sin(angle),135*Math.sin(angle*2+.35)]:[0,0,0];
      const at=nodes.length;
      if(!fold){
        for(const n of src.nodes||[])nodes.push({...n,id:fullId(i,n.id),orbitGroup:group});
        for(const [a,b] of src.links||[])links.push([a+at,b+at]);
      }
      const hub=nodes.length,id="◌ "+name,info={name,count:(src.nodes||[]).length,fold};
      hubs.push(id);parts.push(hub);
      nodes.push({id,g:"top",w:fold?.95:.45,orbitHub:info,orbitGroup:group});
      if(!fold){
        let attached=false;
        (src.nodes||[]).forEach((n,j)=>{if(n.g==="top"){links.push([hub,at+j]);attached=true}});
        if(!attached&&at<hub)links.push([hub,at]);
      }
      if(i)links.push([parts[0],hub]);
    });
    return {...home,nodes,links};
  }
  function labels(ctx,byId,w,h,hv){
    ctx.save();ctx.textAlign="center";ctx.textBaseline="middle";ctx.font='11px "Segoe UI",sans-serif';
    const areas=[];
    for(const id of hubs){
      const n=byId[id];if(!n?.orbitHub||hv===n)continue;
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
      for(const e of events.slice(0,8))row(e.text,d[e.key].name+" · "+stamp(e.t),e.t>(seen[e.key]||0)?"New":"",()=>go("git",e.key));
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
      for(const e of r.events)row(e.text,stamp(e.t),e.t>(seen[k]||0)?"New":"");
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
        sat(g,n,out?"–":claims.length||count||"·",out?"Out of usage":claims.length?"working":count?"recent":"idle",tones[[0,2,4,3][i]??1],()=>go("ai",n));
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
  function needsPage(work){
    const needs=work.filter(x=>x.type==="needs you");
    if(!needs.length)hint("No requests are marked “needs you” in any vault.");
    for(const t of needs)row(t.text,t.by+" · "+t.when,"Answer",()=>{
      if(api.answer)return api.answer(t.by);
      const i=api.list().findIndex(v=>v.name===t.v);if(i>=0)openNote(i,"In plain words");
    });
    if(needs.length)hint("A click opens the chat that asks. A request stays here until the assistant clears it.");
  }
  function outputPage(){
    const all=api.live().outputs||[],files=data().docs?.files||[];
    const newest=[...all,...files].sort((a,b)=>b.t-a.t);
    if(!newest.length)return hint("No outputs yet.");
    const g=cluster();
    for(const o of newest.slice(0,24)){
      const d=sat(g,o.name,o.url?"":o.name.split(".").pop().toUpperCase().slice(0,4),o.v||nameAt(0),o.url?pink:sky,()=>{
        if(o.url){api.overview();go();api.media(o)}
        else go("outputs",o.name,o.folder,o.v);
      });
      d.parentElement.classList.add("media");d.parentElement.title=o.name+" · "+stamp(o.t);
      if(o.url&&/^outputs-cache\/[^/\\]+$/.test(o.url)){
        const vid=o.kind==="video",m=el(d,vid?"video":"img");
        if(vid){m.muted=true;m.preload="metadata"}else m.loading="lazy";
        m.src=o.url+(vid?"#t=0.5":"");
      }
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
        const props={cx:90,cy:90,r:radius,fill:"none",stroke:q?tones[i%5]:"#282e39","stroke-width":Math.min(6,29/Math.max(1,names.length)),"stroke-dasharray":(arc-2)+" 600",transform:"rotate("+(h*15-90)+" 90 90)"};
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
      names.forEach((n,i)=>{const l=row(mapName(n),"",counts[n]+" active hours");l.style.color=tones[i%5]});
      for(let h=23;h>=0;h--)if(byHour(h).length)row(hour(h),byHour(h).map(x=>mapName(x[0])).join(" · "),null,()=>go("day",h));
    }
    hint("Midnight is at the top. Each mark shows an hour with recorded note activity. Earlier hours may be incomplete.");
  }
  function render(){
    if(!path.length)return;
    const keep=scroll.scrollTop,[k,sub,tab]=path,work=tasks();
    header.replaceChildren();scroll.replaceChildren();
    panel.style.setProperty("--ink",services[k][1]);
    if(path.length>1)icon(action(el(header,"button"),()=>go(...(k==="outputs"?["outputs"]:path.slice(0,-1))),"Back"),"back");else icon(header,k);
    const label=k==="git"&&sub?(tab?({pulls:"Pull requests",branches:"Branches",checks:"Checks",issues:"Issues",releases:"Releases"})[tab]:data()[sub]?.name):k==="day"?"Today":k==="outputs"&&sub?"Document":tab||sub||services[k][0];
    el(header,"strong","",label);
    icon(action(el(header,"button"),()=>go(),"Close"),"close");
    ({git:gitPage,vault:vaultPage,ai:aiPage,needs:needsPage,day:dayPage,outputs:sub?documentPage:outputPage,pc:pcPage,add:addPage})[k](work);
    scroll.scrollTop=keep;
  }
  let loading=false;
  function load(){
    if(loading)return;loading=true;
    const s=document.createElement("script");s.src="orbit-data.js?t="+Date.now();
    s.onload=s.onerror=()=>{s.remove();loading=false;tick()};document.head.appendChild(s);
  }
  function tick(){
    const work=tasks(),d=data(),live=api.live();
    if(!folded){btn.git.hidden=!d.repos?.length}observe(work);arrange(work);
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
    badge("needs",needs.length,"Needs you · "+needs.length,needs.length>0);
    if(last.needs!=null&&last.needs<needs.length)flash("needs");last.needs=needs.length;
    const latest=Math.max(0,...(live.outputs||[]).map(q=>q.t),...(d.docs?.files||[]).map(q=>q.t));
    if(latest&&last.output&&latest>last.output&&latest>=started)flash("outputs");
    if(latest){last.output=latest;if(!seen.output||latest<started)seen.output=Math.max(seen.output||0,latest);if(path[0]==="outputs"&&seen.output!==latest){seen.output=latest;set("seen",seen)}}
    badge("outputs",latest>seen.output?"•":0,"Outputs"+(latest?" · "+stamp(latest):""),latest>seen.output);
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
  return {graph,labels,openVault};
};
