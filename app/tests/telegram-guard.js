// The guard of the bot, off the screen, in a copy of the app with its own settings, against a stand-in for Telegram's server.
// node app/tests/telegram-guard.js app/bin/out/VaultWallpaper.exe      one at a time; about half a minute; pictures go to %TEMP%\vault-telegram-test
// a stand-in for api.telegram.org, and control of the window through the browser's debug port
const http=require("http"),fs=require("fs"),{spawn,execFileSync}=require("child_process"),path=require("path");
const T=require("os").tmpdir().replace(/\\/g,"/")+"/vault-telegram-test";fs.rmSync(T,{recursive:true,force:true});fs.mkdirSync(T+"/data",{recursive:true});
const exe=process.argv[2],KEY="123456789:"+"A".repeat(20)+"bcdefghij_KLMN-9",GID=-1001234567890123;
let admin=false,calls=[],updates=[],uid=100,mid=1,sent=[],mode="ok",readsAll=false,polls=0,tokens=new Set();
const post=(x)=>updates.push({update_id:uid++,...x});
const msg=(text,from="Mara",more={})=>({message:{message_id:mid++,date:Math.floor(Date.now()/1000),chat:{id:GID,type:"supergroup",title:"Test Group"},from:{id:5,first_name:from},...(text!=null?{text}:{}),...more}});
http.createServer((q,r)=>{let b="";q.on("data",c=>b+=c).on("end",async()=>{
  const [, bot,m]=q.url.split("/"),key=decodeURIComponent(bot.slice(3)),a=b?JSON.parse(b):{};tokens.add(key);
  const out=(c,o)=>{r.writeHead(c,{"content-type":"application/json"});r.end(JSON.stringify(o))},ok=x=>out(200,{ok:true,result:x});
  if(key!==KEY||mode==="401")return out(401,{ok:false,error_code:401,description:"Unauthorized"});
  if(m==="getMe")return ok({id:1,is_bot:true,first_name:"Helper",username:"helper_bot",can_read_all_group_messages:readsAll});
  calls.push([m,a]);if(m==="getChatAdministrators")return ok([{status:"creator",user:{id:77}},...(admin?[{status:"administrator",user:{id:123456789},can_delete_messages:true,can_restrict_members:true}]:[])]);if(m==="deleteMessage")return admin?ok(true):out(400,{ok:false,error_code:400,description:"no"});if(m==="restrictChatMember")return ok(true);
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

const say=(text,id=5,type="group",more={})=>{const ents=[];for(const x of text.matchAll(/(https?:\/\/)?[\w-]+(\.[\w-]+)*\.(com|me|fun|io)(\/\S*)?/g))ents.push({type:"url",offset:x.index,length:x[0].length});post({message:{message_id:mid,date:Math.floor(Date.now()/1000),chat:{id:GID,type,title:"Test Group"},from:{id,first_name:"P"+id},text,entities:ents,...more}});return mid++};
const count=n=>calls.filter(c=>c[0]===n).length,said=()=>sent.map(x=>x.text).join("\n");
(async()=>{try{readsAll=true;start();await sleep(3500);ask("--telegram");let p=await page("telegram.html");await sleep(800);await p.ev('document.getElementById("tBot").click()');await sleep(400);
 await p.ev('document.getElementById("key").value='+JSON.stringify(KEY)+';document.getElementById("keyForm").requestSubmit()');const store=()=>JSON.parse(fs.readFileSync(T+"/data/telegram/bot-messages.json","utf8")),G=T+"/data/telegram/guard.json",gone=id=>calls.some(c=>c[0]==="deleteMessage"&&c[1].message_id===id);
 admin=true;say("join https://evil.com now");await until(()=>p.ev('!!document.querySelector("#msgs .m")'));await sleep(1500);check("switched off: nothing happens by itself",!sent.length&&!count("deleteMessage"));admin=false;
 const AD="1111111111111111111111111111111111111111pump";fs.writeFileSync(G,JSON.stringify({chats:{},allow:["good.com","pump.fun/coin/abc"],addresses:[AD],hello:"hello there",welcome:"Welcome{name}!",seller:"Offers to an admin please",commands:{ca:"address is X",site:"good.com"}}));
 const press=()=>p.ev('document.getElementById("guard").click()');await press();await sleep(1200);check("one press does not switch on",!sent.length&&!JSON.parse(fs.readFileSync(G)).chats[GID]);await press();check("two presses do, hello once",await until(()=>said()==="hello there"));
 check("says it is no admin",await until(()=>p.ev('/cannot remove/.test(document.getElementById("warn").textContent)&&!document.getElementById("warn").hidden')));
 say("see evil.com");await until(()=>store().chats[0].messages.some(m=>m.suspect));check("no admin: marked, not removed",!count("deleteMessage"));
 admin=true;post({my_chat_member:{chat:{id:GID,type:"group",title:"Test Group"}}});check("notices that it became an admin",await until(()=>p.ev('document.getElementById("warn").hidden')));
 const evil=["https://evil.com/x","good.com.evil.com","http://good.com@evil.com/","pump.fun/coin/abcd","t.me/joinchat","Connect your wallet to claim your airdrop","please send me your seed phrase","dm me for profit","s\u200bend me your seed phrase","buy 1111111111111111111111111111111111111122pump"],ids=evil.map((x,i)=>say(x,100+i));
 const good=["hello all","www.good.com/page","https://good.com","pump.fun/coin/abc","never share your seed phrase","my wallet is fine, when airdrop?",AD,"gm","what is the market doing"],ok=good.map((x,i)=>say(x,200+i)),boss=say("https://evil.com from the boss",77),anon=say("https://evil.com from the group",1,"group",{sender_chat:{id:GID}});
 await until(()=>evil.every((x,i)=>gone(ids[i])),12000);await sleep(1500);check("every bad one removed",evil.every((x,i)=>gone(ids[i])),evil.filter((x,i)=>!gone(ids[i])));check("no good one removed",good.every((x,i)=>!gone(ok[i])),good.filter((x,i)=>gone(ok[i])));check("admins may send links",!gone(boss)&&!gone(anon));
 await p.ev('document.getElementById("msgs").scrollTop=0');await sleep(300);check("the panel shows why",await p.ev('document.querySelectorAll(".m.gone em").length')>=evil.length);await p.shot("guard.png");check("one notice, not ten",(said().match(/went to jail/g)||[]).length===1,said());
 const e=say("nice day",300);await sleep(1200);post({edited_message:{message_id:e,date:Math.floor(Date.now()/1000),chat:{id:GID,type:"group",title:"Test Group"},from:{id:300},text:"now evil.com",entities:[{type:"url",offset:4,length:8}]}});check("a link put in later is removed",await until(()=>gone(e)));
 say("/ca",301);say("/ca@helper_bot",301);say("/site@other_bot",301);check("command answered",await until(()=>/address is X/.test(said())));await sleep(800);check("once, and not for another bot",(said().match(/address is X/g)||[]).length===1&&!/^good\.com$/m.test(said()));
 say("we can promote your token to 10k holders",302);check("seller sent to an admin",await until(()=>/Offers to an admin/.test(said())));
 post({message:{message_id:mid++,date:Math.floor(Date.now()/1000),chat:{id:GID,type:"group",title:"Test Group"},from:{id:400},new_chat_members:[{id:400,first_name:"buy at evil.com"}]}});check("welcome without repeating an advert",await until(()=>/Welcome!/.test(said()))&&!/evil/.test(said()));
 const same=[1,2,3].map(()=>say("moon moon moon",303));check("the third repeat is removed",await until(()=>gone(same[2]))&&!gone(same[1]));
 const n=sent.length,old=mid++;post({message:{message_id:old,date:Math.floor(Date.now()/1000)-4000,chat:{id:GID,type:"group",title:"Test Group"},from:{id:304},text:"/ca"}});await sleep(1200);check("old messages get no answer",sent.length===n);
 for(let i=0;i<3;i++)say("evil.com/"+i,305,"supergroup");check("third within the hour: silenced",await until(()=>calls.some(c=>c[0]==="restrictChatMember"&&c[1].user_id===305)));
 for(let i=0;i<40;i++)say("marketing services here "+i,500+i);await sleep(4000);check("never more than 15 a minute",sent.length<=16,sent.length);
 fs.writeFileSync(G,"{broken");const b=say("evil.com/again",306);check("a slip in the file does not stop it",await until(()=>gone(b)));fs.writeFileSync(G,JSON.stringify({chats:{[GID]:{on:true,greeted:true}},allow:["good.com"]}));
 await sleep(1200);post({message:{message_id:mid++,date:Math.floor(Date.now()/1000),chat:{id:GID,type:"group",title:"Test Group"},from:{id:5},migrate_to_chat_id:-1007}});check("stays on when the group grows",await until(()=>JSON.parse(fs.readFileSync(G)).chats["-1007"]?.on===true));
 await sleep(1200);await press();await sleep(800);const k=count("deleteMessage");post({message:{message_id:5000,date:Math.floor(Date.now()/1000),chat:{id:-1007,type:"supergroup",title:"Test Group"},from:{id:9},text:"evil.com",entities:[{type:"url",offset:0,length:8}]}});await sleep(1500);check("one press switches it off",count("deleteMessage")===k);
 check("key nowhere in the files",!files(T+"/data").some(f=>fs.readFileSync(f).toString("latin1").includes(KEY.split(":")[1])));
}catch(e){bad++;console.log("FAIL "+e.stack)}
try{ask("--quit")}catch{}console.log(bad?"FAILED "+bad:"all passed");console.log(fs.readFileSync(T+"/data/app.log","utf8").split("\n").slice(-12).join("\n"));process.exit(bad?1:0)})();
