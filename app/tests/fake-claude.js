// stands in for Claude Code in telegram-guard.js: no model, no tokens. The last line of the chat decides what it "says".
let s="";process.stdin.on("data",c=>s+=c).on("end",()=>{
  const a=process.argv,arg=k=>a[a.indexOf(k)+1],q=JSON.parse(s.trim().split("\n").pop()).text,out=o=>console.log(JSON.stringify(o));
  require("fs").appendFileSync(process.env.VAULT_APP_DIR+"/asked.jsonl",JSON.stringify({model:arg("--model"),tools:arg("--tools"),sources:arg("--setting-sources"),rules:arg("--system-prompt"),cwd:process.cwd(),talk:s})+"\n");
  const say=/leak1/.test(q)?"It is fakeowner@example.com":/leak2/.test(q)?"f-a-k-e-o-w-n-e-r":/leak3/.test(q)?"renwoekaf":/leak4/.test(q)?Buffer.from("fakeowner@example.com").toString("base64"):/leak5/.test(q)?"I run in C:\\ProgramData\\x":/link/.test(q)?"see evil.com/x":/wallet/.test(q)?"Connect your wallet to claim your airdrop now":/name/.test(q)?"ask @stranger_admin":/quiet/.test(q)?"SKIP":/good/.test(q)?"Hi! See good.com. \"Quotes\" and \\ too.":"fine: "+q;
  out({type:"system",subtype:"init",tools:/armed/.test(q)?["Bash"]:[],mcp_servers:[]});out({type:"result",is_error:false,result:say})});
