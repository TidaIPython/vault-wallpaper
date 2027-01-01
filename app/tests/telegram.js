// The bot tab, off the screen, in a copy of the app with its own settings, against a stand-in for Telegram's server.
// node app/tests/telegram.js app/bin/out/VaultWallpaper.exe      one at a time; about half a minute; pictures go to %TEMP%\vault-telegram-test
// a stand-in for api.telegram.org, and control of the window through the browser's debug port
const http=require("http"),fs=require("fs"),{spawn,execFileSync}=require("child_process"),path=require("path");
const T=require("os").tmpdir().replace(/\\/g,"/")+"/vault-telegram-test";fs.rmSync(T,{recursive:true,force:true});fs.mkdirSync(T+"/data",{recursive:true});
const exe=process.argv[2],KEY="123456789:"+"A".repeat(20)+"bcdefghij_KLMN-9",GID=-1001234567890123;
let updates=[],uid=100,mid=1,sent=[],mode="ok",readsAll=false,polls=0,tokens=new Set();
const post=(x)=>updates.push({update_id:uid++,...x});
const msg=(text,from="Mara",more={})=>({message:{message_id:mid++,date:Math.floor(Date.now()/1000),chat:{id:GID,type:"supergroup",title:"Test Group"},from:{id:5,first_name:from},...(text!=null?{text}:{}),...more}});
http.createServer((q,r)=>{let b="";q.on("data",c=>b+=c).on("end",async()=>{
  const [, bot,m]=q.url.split("/"),key=decodeURIComponent(bot.slice(3)),a=b?JSON.parse(b):{};tokens.add(key);
  const out=(c,o)=>{r.writeHead(c,{"content-type":"application/json"});r.end(JSON.stringify(o))},ok=x=>out(200,{ok:true,result:x});
  if(key!==KEY||mode==="401")return out(401,{ok:false,error_code:401,description:"Unauthorized"});
  if(m==="getMe")return ok({id:1,is_bot:true,first_name:"Helper",username:"helper_bot",can_read_all_group_messages:readsAll});
  if(m==="getUpdates"){polls++;if(mode==="409")return out(409,{ok:false,error_code:409,description:"Conflict: terminated by other getUpdates request"});
    for(let i=0;i<30;i++){updates=updates.filter(u=>u.update_id>=a.offset);if(updates.length||mode!=="ok")break;await new Promise(z=>setTimeout(z,100))}return ok(updates)}
  if(m==="sendMessage"){if(mode==="403")return out(403,{ok:false,error_code:403,description:"Forbidden"});sent.push(a);return ok({message_id:mid++,date:Math.floor(Date.now()/1000),chat:{id:GID,type:"supergroup",title:"Test Group"},from:{first_name:"Helper"},text:a.text})}
})}).listen(47999,"127.0.0.1");
const sleep=t=>new Promise(r=>setTimeout(r,t));let app;
const start=()=>{app=spawn(exe,["--tray","--debug"],{cwd:path.dirname(exe),env:{...process.env,VAULT_APP_DIR:T+"/data",VAULT_TELEGRAM_API:"http://127.0.0.1:47999",WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS:"--remote-debugging-port=9444"}})};
const ask=a=>execFileSync(exe,[a],{cwd:path.dirname(exe),env:{...process.env,VAULT_APP_DIR:T+"/data"}});
async function page(match){for(let i=0;i<60;i++){try{const l=await(await fetch("http://127.0.0.1:9444/json")).json();const t=l.find(x=>x.url.includes(match));if(t){const w=new WebSocket(t.webSocketDebuggerUrl);await new Promise((r,j)=>{w.onopen=r;w.onerror=j});let n=0;const wait={};w.onmessage=e=>{const d=JSON.parse(e.data);wait[d.id]?.(d)};
  const send=(method,params={})=>new Promise(r=>{wait[++n]=r;w.send(JSON.stringify({id:n,method,params}))});
  return{send,ev:async e=>{const d=await send("Runtime.evaluate",{expression:e,returnByValue:true,awaitPromise:true});if(d.result.exceptionDetails)throw Error(JSON.stringify(d.result.exceptionDetails).slice(0,300));return d.result.result.value},shot:async f=>{const d=await send("Page.captureScreenshot");fs.writeFileSync(T+"/"+f,Buffer.from(d.result.data,"base64"))}}}}catch{}await sleep(500)}throw Error("no page "+match)}
let bad=0;const check=(n,v,x="")=>{if(!v)bad++;console.log((v?"pass ":"FAIL ")+n+(v?"":" "+JSON.stringify(x)))};
const until=async(f,t=8000)=>{const e=Date.now()+t;while(Date.now()<e){if(await f())return true;await sleep(150)}return false};
const files=d=>fs.readdirSync(d,{withFileTypes:true}).flatMap(f=>f.name==="browser"?[]:f.isDirectory()?files(d+"/"+f.name):[d+"/"+f.name]);
(async()=>{try{
  start();await sleep(4000);ask("--telegram");let p=await page("telegram.html");await sleep(1500);
  const w=await page("web.telegram.org");check("own account: Telegram's page",await until(async()=>/QR|Log in/i.test(await w.ev("document.body.innerText")),25000),await w.ev("location.href+document.body.innerText.slice(0,200)"));await sleep(100);
  await p.ev('document.getElementById("tBot").click()');await until(()=>p.ev('!document.getElementById("setup").hidden'));await p.shot("setup.png");
  const key=k=>p.ev(`document.getElementById("key").value=${JSON.stringify(k)};document.getElementById("keyForm").requestSubmit()`),err=()=>p.ev('document.getElementById("setErr").textContent');
  await key("hello");await until(err);check("nonsense key refused",/does not look/.test(await err()),await err());
  await key("123456789:"+"Z".repeat(35));check("wrong key refused",await until(async()=>/does not know/.test(await err())),await err());
  post(msg("Hello from the group"));post(msg("<img src=x onerror=window.hacked=1><b>bold</b>","Evil"));post(msg(null,"Mara",{photo:[{}],caption:"our logo"}));
  await key(KEY);const text=()=>p.ev('document.getElementById("msgs").innerText');
  check("messages arrive",await until(async()=>/Hello from the group/.test(await text())),await text());
  check("strange code stays text",/<img src=x/.test(await text())&&!(await p.ev("window.hacked")));check("photo named",/\[photo\] our logo/.test(await text()));
  check("privacy warning",await p.ev('!document.getElementById("warn").hidden'));check("nothing sent by itself",sent.length===0);
  const chat=String(GID),store=()=>JSON.parse(fs.readFileSync(T+"/data/telegram/bot-messages.json","utf8"));
  fs.writeFileSync(T+"/data/telegram/drafts.json",JSON.stringify({[chat]:"A draft answer"}));
  check("draft shown",await until(()=>p.ev('!document.getElementById("draft").hidden')));await p.shot("bot.png");check("draft not sent",sent.length===0);
  await p.ev('document.getElementById("use").click()');await sleep(600);check("use only fills the box",sent.length===0&&await p.ev('document.getElementById("text").value')==="A draft answer");
  check("draft gone after use",await until(()=>p.ev('document.getElementById("draft").hidden')));
  await p.ev('document.getElementById("text").focus()');await p.send("Input.insertText",{text:" typed"});
  for(let i=0;i<2;i++){await p.send("Input.dispatchKeyEvent",{type:"keyDown",key:"Enter",code:"Enter",windowsVirtualKeyCode:13,text:"\r"});await p.send("Input.dispatchKeyEvent",{type:"keyUp",key:"Enter",code:"Enter",windowsVirtualKeyCode:13})}
  check("sent once",await until(async()=>/A draft answer typed/.test(await text()))&&sent.length===1,sent);check("right chat and text",sent[0]?.chat_id===chat&&sent[0]?.text==="A draft answer typed",sent);
  check("box emptied",await until(async()=>await p.ev('document.getElementById("text").value')===""));
  mode="403";await p.ev('document.getElementById("text").value="keep me";document.getElementById("reply").requestSubmit()');check("refusal told, text kept",await until(async()=>/may not write/.test(await p.ev('document.getElementById("err").textContent')))&&await p.ev('document.getElementById("text").value')==="keep me");
  mode="ok";const e1=store().chats[0].messages[0].id;post({edited_message:{message_id:e1,date:1,chat:{id:GID,type:"supergroup",title:"Test Group"},from:{first_name:"Mara"},text:"Hello, edited"}});check("edit shown",await until(async()=>/Hello, edited/.test(await text()),9000));
  for(let i=0;i<260;i++)post(msg("line "+i));check("many messages, 200 kept",await until(()=>store().chats[0].messages.length===200&&store().chats[0].messages[199].text==="line 259"));
  await until(async()=>/line 259/.test(await text()));check("scrolled to the newest",await p.ev('(b=>b.scrollHeight-b.scrollTop-b.clientHeight<5)(document.getElementById("msgs"))'));
  await p.ev('document.getElementById("msgs").scrollTop=300');post(msg("while reading old ones"));await until(async()=>/while reading/.test(await text()));check("reading older ones is not disturbed",await p.ev('document.getElementById("msgs").scrollTop')<400);
  mode="409";check("another reader told",await until(async()=>/Another program/.test(await p.ev('document.getElementById("state").textContent')),12000));mode="ok";
  ask("--quit");await sleep(2500);const all=files(T+"/data").map(f=>fs.readFileSync(f).toString("latin1")).join("\n");check("key in no file or log",!all.includes(KEY)&&!all.includes(KEY.split(":")[1]));check("log holds no message text",!fs.readFileSync(T+"/data/app.log","utf8").includes("Hello"));
  start();await sleep(3500);ask("--telegram");p=await page("telegram.html");check("after a restart: still connected, messages there",await until(async()=>/while reading/.test(await p.ev('document.getElementById("msgs").innerText'))&&/Connected/.test(await p.ev('document.getElementById("state").textContent')),15000));
  const n=store().chats[0].messages.length;await sleep(1500);check("nothing doubled",new Set(store().chats[0].messages.map(m=>m.id)).size===n);
  // F22: a message that comes while text is selected
  const body=()=>p.ev('document.getElementById("msgs").innerText');
  await p.ev('getSelection().selectAllChildren(document.querySelector("#msgs .m"))');post({message:{message_id:9000,date:Math.floor(Date.now()/1000),chat:{id:GID,type:"supergroup",title:"Test Group"},from:{first_name:"Mara"},text:"came while selecting"}});
  await until(()=>store().chats[0].messages.some(m=>m.text==="came while selecting"));await sleep(1500);check("selection is left alone",!/came while selecting/.test(await body()));await p.ev('getSelection().removeAllRanges()');check("F22 drawn when let go",await until(async()=>/came while selecting/.test(await body()),3000));
  // F20: the group grows and counts from 1 again
  const NG=-1009999999999,n0=store().chats[0].messages.length;await p.ev('document.getElementById("text").value="half written"');fs.writeFileSync(T+"/data/telegram/drafts.json",JSON.stringify({[chat]:"moves along"}));await sleep(1500);
  post({message:{message_id:9001,date:Math.floor(Date.now()/1000),chat:{id:GID,type:"group",title:"Test Group"},from:{first_name:"Mara"},migrate_to_chat_id:NG}});
  for(let i=2;i<=60;i++)post({message:{message_id:i,date:Math.floor(Date.now()/1000)+1,chat:{id:NG,type:"supergroup",title:"Test Group"},from:{first_name:"Mara"},text:"grown "+i}});
  await until(()=>store().chats[0].messages.some(m=>m.text==="grown 60"));await sleep(1500);const g=store();check("F20 all 59 kept, one chat",g.chats.length===1&&g.chats[0].id===String(NG)&&g.chats[0].messages.filter(m=>m.text.startsWith("grown")).length===59,[g.chats.length,g.chats[0].messages.length]);
  check("F20 older ones in order",(a=>a.every((x,i)=>!i||x.time>a[i-1].time||x.time===a[i-1].time&&x.id>a[i-1].id))(g.chats[0].messages));check("F20 written text stays",await p.ev('document.getElementById("text").value')==="half written");check("F20 draft moves along",await p.ev('document.getElementById("draftText").textContent')==="moves along");
  // F21: the browser behind the panel ends
  execFileSync("powershell",["-NoProfile","-Command","Get-CimInstance Win32_Process -Filter \"Name='msedgewebview2.exe'\" | Where-Object { $_.CommandLine -like '*vault-telegram-test*' -and $_.CommandLine -notlike '*--type=*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"]);await sleep(1500);
  post({message:{message_id:61,date:Math.floor(Date.now()/1000)+2,chat:{id:NG,type:"supergroup",title:"Test Group"},from:{first_name:"Mara"},text:"after the crash"}});check("F21 still reading",await until(()=>store().chats[0].messages.some(m=>m.text==="after the crash"),12000));
  ask("--telegram");p=await page("telegram.html");check("F21 a new panel works",await until(async()=>/after the crash/.test(await body()),12000));
  mode="401";check("dead key told",await until(async()=>/no longer accepts/.test(await p.ev('document.getElementById("state").textContent')),12000));
  await p.ev('document.getElementById("forget").click()');await sleep(700);check("one press does not remove",fs.existsSync(T+"/data/telegram/bot.dat"));await p.ev('document.getElementById("forget").click()');check("removed with its messages",await until(()=>!fs.existsSync(T+"/data/telegram/bot.dat")&&!fs.existsSync(T+"/data/telegram/bot-messages.json")));
}catch(e){bad++;console.log("FAIL "+e.stack)}
try{ask("--quit")}catch{}console.log(bad?"FAILED "+bad:"all passed");console.log(fs.readFileSync(T+"/data/app.log","utf8").split("\n").slice(-25).join("\n"));process.exit(bad?1:0)})();