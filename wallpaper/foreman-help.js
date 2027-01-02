// Local suggestion help. The original proposal, approval handler and scope stay in Orbit.
(() => {
  "use strict";
  if (document.getElementById("fmHelpStyle")) return;
  const bridge = window.chrome?.webview;
  if (!bridge || location.protocol !== "file:") return;
  // A change to the proposal invalidates the short version. New versions use the local model.
  const brief = {};
  const colors = new Map(Object.entries({
    annex:"#e7bd61", duet:"#8cb7f0", claude:"#b9a6f5", codex:"#6fd3b0",
    foreman:"#53b9d1", dots:"#f3a2bf", owner:"#e9edf6"
  }));
  const requests = new Set();
  let items = [], expanded = "";
  bridge.addEventListener("message", event => {
    const m = event.data;
    if (m?.kind === "suggestionsCatalog")
      items = Array.isArray(m.catalog?.suggestions) ? m.catalog.suggestions : [];
  });

  function node(tag, cls, label) {
    const n = document.createElement(tag);
    n.className = cls;
    if (label) n.textContent = label;
    return n;
  }
  function button(label, fn) {
    const b = node("button", "fmButton", label);
    b.type = "button";
    b.addEventListener("click", e => { e.stopPropagation(); fn(b); });
    return b;
  }
  function credit(box, meta, author) {
    const name = author || "Unknown author";
    const hue = [...name].reduce((h,c) => (h*31+c.codePointAt(0))%360,0);
    const tone = colors.get(name.toLowerCase().split(/\W/)[0]) || "hsl("+hue+" 62% 76%)";
    box.style.setProperty("--author", tone);
    const rest = author ? meta.textContent.slice(author.length) : " · " + meta.textContent;
    meta.replaceChildren(node("strong", "fmAuthor", name), rest);
  }
  // Foreman answers in the panel itself, under the idea, through orbit.js. "Explain" needs no typing:
  // the local helper gets only a version key (letters a-p encode hex), never text.
  function ask(s, explain, b) {
    if (!explain) return window.orbitIdea?.chat();
    const key = s.content_hash.slice(0,10).replace(/./g, x => String.fromCharCode(97+parseInt(x,16)));
    const r = document.getElementById("orbitPanel").getBoundingClientRect();
    const pos = (n, size) => Math.min(10000, Math.max(0, Math.round(n*10000/size)));
    const img = new Image();
    requests.add(img);
    img.onload = img.onerror = () => requests.delete(img);
    img.src = "http://127.0.0.1:47613/say?x="+pos(r.left,innerWidth)+"&y="+pos(r.top,innerHeight)
      +"&w="+pos(r.width,innerWidth)+"&h="+pos(r.height,innerHeight)+"&l=0&to=fx"+key+"&t="+Date.now();
    window.orbitIdea?.open(s.id);
    const original = b.textContent;
    b.disabled = true;
    b.textContent = "Asking…";
    setTimeout(() => { b.disabled = false; b.textContent = original; }, 1300);
  }
  function detail(card) {
    const exact = [...card.querySelectorAll(".suggestionHash")].find(n => n.textContent.startsWith("Exact version: "));
    if (!exact) return;
    const matches = items.filter(s => s.content_hash.startsWith(exact.textContent.slice("Exact version: ".length)));
    if (matches.length !== 1) return;
    const s = matches[0], hash = s.content_hash;
    const meta = card.querySelector(".suggestionMeta");
    credit(card, meta, s.author);
    for (const n of card.querySelectorAll(".suggestionResponse b")) credit(n.parentElement,n,n.textContent);
    const tools = node("div","fmTools"), summary = node("section","fmBrief");
    const pair = brief[hash];
    const toggle = button("Explain", b => {
      if (!pair) return ask(s,true,b);
      expanded = expanded === hash ? "" : hash;
      show();
    });
    const chat = button("Chat with Foreman", b => ask(s,false,b));
    chat.title = "Ask about this idea here. Only Foreman reads it, and it approves nothing.";
    function show() {
      const open = !!pair && expanded === hash;
      summary.hidden = !open;
      toggle.textContent = open ? "Hide explanation" : "Explain";
      if (pair) toggle.setAttribute("aria-expanded",String(open));
    }
    if (pair) {
      summary.append(node("b","","In plain words"), node("p","",pair[0]),
                     node("b","","How it helps"), node("p","",pair[1]));
    }
    tools.append(toggle,chat);
    meta.after(tools, summary, node("small","fmOriginal","Original suggestion"));
    show();
  }
  function decorate(scroll) {
    const card = scroll.querySelector(".suggestionDetail");
    if (card && !card.querySelector(".fmTools")) detail(card);
    for (const row of scroll.querySelectorAll(".suggestionRow:not(.fmReady)")) {
      const meta = row.querySelector("small"), title = row.querySelector("b").textContent;
      const excerpt = row.querySelector(".suggestionExcerpt").textContent;
      const s = items.find(x => (x.title || "Untitled suggestion") === title &&
        (x.summary || "No summary supplied") === excerpt && (!x.author || meta.textContent.startsWith(x.author+" · ")));
      if (!s) continue;
      row.classList.add("fmReady");
      // Keep the proposed assignee distinct from the person who came up with it.
      const status = meta.textContent.split(" · ").pop();
      const other = s.role && s.role !== s.author ? "For "+s.role : "";
      meta.textContent = [s.author,other,status].filter(Boolean).join(" · ");
      credit(row,meta,s.author);
      const wrap = node("div","fmIdea");
      const explain = button("Explain", b => {
        if (!brief[s.content_hash]) return ask(s,true,b);
        expanded = s.content_hash;
        row.click();
      });
      explain.setAttribute("aria-label","Explain "+title);
      row.before(wrap);
      wrap.append(row,explain);
    }
  }
  const css = node("style","",`#orbit .fmIdea{display:flex;gap:6px;align-items:center;border-bottom:1px solid var(--edge);padding:4px 0}
#orbit .fmIdea .line{min-width:0;flex:1;gap:4px;border:0;border-left:3px solid var(--author);padding:7px 8px}
#orbit .fmIdea .line em{display:none}
#orbit .fmAuthor{color:var(--author);font-weight:650}
#orbit .fmTools{display:flex;flex-wrap:wrap;gap:7px;margin:12px 0}
#orbit .fmButton{font-size:12px;font-weight:550;border-radius:9px;padding:6px 10px;color:#d7cbff;background:#c4aff614;border:1px solid #c4aff640;line-height:1.45}
#orbit .fmTools .fmButton:last-child{color:#9de4f2;background:#53b9d112;border-color:#53b9d147}
#orbit .fmButton:is(:hover,.hov,:focus-visible){border-color:currentColor;background:#ffffff19}
#orbit .fmBrief{background:#53b9d10c;border-left:3px solid #53b9d1;border-radius:4px 10px 10px 4px;padding:10px 12px;margin-bottom:14px}
#orbit .fmBrief b{color:#92dfe9;font-size:12px;font-weight:600}
#orbit .fmBrief p{font-size:13px;line-height:1.45;color:#edf1fa;margin:3px 0 10px}
#orbit .fmBrief p:last-child{margin-bottom:0}
#orbit .fmOriginal{color:#afb7c9;font-weight:600}
#orbit .fmOriginal+.suggestionFull{margin-top:3px}`);
  css.id = "fmHelpStyle";
  document.head.append(css);
  // Orbit replaces the current view on refresh. Observe just its direct children.
  function attach() {
    const scroll = document.getElementById("orbitScroll");
    if (!scroll) return false;
    new MutationObserver(() => decorate(scroll)).observe(scroll,{childList:true});
    decorate(scroll);
    return true;
  }
  if (!attach()) {
    const mounting = new MutationObserver(() => { if (attach()) mounting.disconnect(); });
    mounting.observe(document.documentElement,{childList:true,subtree:true});
    window.addEventListener("load", () => setTimeout(() => mounting.disconnect(),10000), {once:true});
  }
})();
