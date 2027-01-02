/* Annex trace overlay: source is explicit completed local actions, not model thoughts. */
(function () {
 "use strict";
 var loaded=false, busy=false, panelStatus=null;
 function load() {
  if(busy)return;busy=true;
  var s=document.createElement("script");s.src="annex-activity-data.js?t="+Date.now();
  s.onload=function(){loaded=true;busy=false;s.remove();};s.onerror=function(){busy=false;s.remove();};
  document.head.appendChild(s);
 }
 load();setInterval(load,1000);
 function age(iso){var parsed=Date.parse(iso||"");return isFinite(parsed)?Math.max(0,(Date.now()-parsed)/1000):Infinity;}
 function status(data) {
   var header=document.querySelector("#annexMirror header");
   if(!header)return;
   if(!panelStatus||!header.contains(panelStatus)){
      panelStatus=document.createElement("span");panelStatus.style.cssText="color:#b89968;font-size:10px;text-transform:none;letter-spacing:0";
      header.insertBefore(panelStatus,header.querySelector("button"));
   }
   var s=age(data.statusTime), active=s<90;
   var event=(data.events||[]).slice(-1)[0];
   var label=active&&data.status!=="idle"?data.status:"idle";
   if(event&&age(event.time)<90)label=(data.status==="idle"?"last ":"")+(event.kind==="write"?"wrote ":"read ")+event.note;
   if(panelStatus.textContent!==label)panelStatus.textContent=label;
 }
 function trace(ctx,byId,selection,vaults,W,H,t) {
   var data=window.ANNEX_ACTIVITY_DATA;
   if(!loaded||!data||!Array.isArray(data.events))return;
   // Update the separate panel without rebuilding it, once per change.
   status(data);
   var current=(vaults[+selection]||vaults[0]||{}).name;
   var events=data.events.filter(function(e){return e&&age(e.time)<90&&(e.kind==="read"||e.kind==="write");}).slice(-8);
   var mapped=events.map(function(e){
      var key=selection==="all"?(e.vault===(vaults[0]||{}).name?e.note:e.vault+" ▸ "+e.note):(e.vault===current?e.note:"");
      return {e:e,n:byId[key],a:age(e.time)};
   }).filter(function(x){return x.n&&isFinite(x.n.sx)&&isFinite(x.n.sy);});
   var working=age(data.statusTime)<90&&data.status!=="idle";
   if(!mapped.length&&!working)return;
   // Standalone gold core uses the existing annex branch when shown, otherwise a small labeled anchor.
   var origin=selection==="all"?byId["Dots ▸ Annex connection"]:(current==="Dots"?byId["Annex connection"]:null);
   var o=(origin&&isFinite(origin.sx)&&isFinite(origin.sy))?origin:{sx:W*.22,sy:H*.44};
   var gold="242,185,85";
   ctx.save();ctx.lineCap="round";
   mapped.forEach(function (x, i) {
     var n=x.n,f=1-x.a/90;
     if(n!==o){
       ctx.strokeStyle="rgba("+gold+","+(0.12*f)+")";ctx.lineWidth=5;ctx.beginPath();ctx.moveTo(o.sx,o.sy);ctx.lineTo(n.sx,n.sy);ctx.stroke();
       ctx.strokeStyle="rgba("+gold+","+(0.7*f)+")";ctx.lineWidth=1;ctx.beginPath();ctx.moveTo(o.sx,o.sy);ctx.lineTo(n.sx,n.sy);ctx.stroke();
       // One pulse travels once on a genuine completed event, no looping or imaginary reads.
       if(x.a<2.6){var u=Math.min(1,x.a/2.6);ctx.fillStyle="rgba("+gold+","+f+")";ctx.beginPath();ctx.arc(o.sx+(n.sx-o.sx)*u,o.sy+(n.sy-o.sy)*u,3,0,Math.PI*2);ctx.fill();}
     }
     ctx.strokeStyle="rgba("+gold+","+(0.85*f)+")";ctx.lineWidth=x.e.kind==="write"?2:1;
     ctx.beginPath();ctx.arc(n.sx,n.sy,Math.max(7,n.r||3)+4+(x.a<2.6?x.a*4:0),0,Math.PI*2);ctx.stroke();
     if(i===mapped.length-1){ctx.font='11px "Segoe UI", sans-serif';ctx.textAlign="center";ctx.textBaseline="top";ctx.fillStyle="rgba("+gold+","+Math.max(.35,f)+")";ctx.fillText(x.e.note,n.sx,n.sy+Math.max(7,n.r||3)+10);}
   });
   ctx.fillStyle="rgba("+gold+",0.95)";ctx.beginPath();ctx.arc(o.sx,o.sy,5,0,Math.PI*2);ctx.fill();
   ctx.font='12px "Segoe UI",sans-serif';ctx.textAlign="center";ctx.textBaseline="top";ctx.fillText("annex",o.sx,o.sy+10);
   ctx.restore();
 }
 
  // Use the same persistent online core as Duet; data comes solely from genuine local note/status events
  // and mirrored visible messages. No browser button or transcript impersonation.
  window.ANNEX_NATIVE_CHAT=function(home){
    var d=window.ANNEX_ACTIVITY_DATA||{},m={},now=Date.now()/1000;
    var actual=(Array.isArray(d.events)?d.events:[]).filter(function(e){return e&&(e.kind==="read"||e.kind==="write")&&typeof e.vault==="string"&&typeof e.note==="string"&&isFinite(Date.parse(e.time));});
    function id(e){return e.vault===home?e.note:e.vault+" ▸ "+e.note;}
    var evs=actual.map(function(e){return {i:Date.parse(e.time),t:Date.parse(e.time)/1000,k:e.kind==="write"?"edit":"read",n:id(e),sz:0};});
    var remote=((window.ASSISTANT_ACTIVITY||{}).annex||[]).filter(function(e){return e&&isFinite(e.t)&&typeof e.n==="string";});
    remote.forEach(function(e){var o={i:e.t*1000+((Number(e.i)||0)%999+1)/1000,t:e.t,k:e.k==="doing"?"cmd":e.k==="write"?"edit":"read",sz:0};if(e.k!=="doing"&&e.v)o.n=e.v===home?e.n:e.v+" ▸ "+e.n;evs.push(o);});
    evs.sort(function(a,b){return a.i-b.i;});
    var st=Date.parse(d.statusTime||"")/1000, lastEvent=evs.length?evs[evs.length-1].t:0;
    var chat=(Array.isArray(m.messages)?m.messages:[]).filter(function(x){return x&&typeof x.text==="string"&&isFinite(Date.parse(x.time));}).map(function(x){return {who:x.who==="you"?"you":"annex",text:x.text,t:Date.parse(x.time)/1000};});
    var lastMsg=chat.length?chat[chat.length-1].t:0, last=Math.max(isFinite(st)?st:0,lastEvent,lastMsg);
    var latest=actual.length?actual[actual.length-1]:null, lastRemote=remote.length?remote[remote.length-1]:null;
    var active=isFinite(st)&&now-st>=-5&&now-st<180&&d.status!=="idle";
    var label=typeof d.taskLabel==="string"&&d.taskLabel.length<=80?d.taskLabel:"";
    var act=active?(label|| (latest&&now-Date.parse(latest.time)/1000<90?(latest.kind==="write"?"changed ":"read ")+latest.note:d.status)):"idle";
    if(!active&&lastRemote&&lastRemote.t>Math.max(isFinite(st)?st:0,lastMsg)&&now-lastRemote.t<90){act=lastRemote.k==="doing"?lastRemote.n:(lastRemote.k==="write"?"changed ":"read ")+lastRemote.n;}
    return {id:"online:annex",tool:"annex",own:"#F2B955",short:"annex",title:"annex",taskLabel:active?label:"",last:last,lineAt:last,act:act,phase:"",notes:evs.filter(function(e){return e.n&&now-e.t<480;}).map(function(e){return {id:e.n,k:e.k==="edit"?"changed":"read",t:e.t};}),events:evs,chat:chat,stamp:[d.updated||"",m.updated||"",lastRemote?lastRemote.i:0].join("|")};
  };
  // The native graph now renders the annex core/links. Keep the local panel status refreshed without a duplicate overlay.
  window.ANNEX_TRACE_DRAW=function(){if(window.ANNEX_ACTIVITY_DATA)status(window.ANNEX_ACTIVITY_DATA);};

})();