"use strict";
const $ = id => document.getElementById(id), send = (what, more) => chrome.webview.postMessage(Object.assign({ do: what }, more));
let S = null, tab = "home", filled = false;
const el = (tag, props, ...kids) => { const e = Object.assign(document.createElement(tag), props); e.append(...kids); return e; };

// The same three fields in the setup and in the settings; the setup also asks for the vault.
function form(into, pre, withVault) {
  const folder = (id, label, hint) => {
    const input = el("input", { type: "text", id: pre + id, spellcheck: false }), pick = el("button", { textContent: "Choose", onclick: () => send("pick", { field: pre + id, title: label, at: input.value }) });
    into.append(el("div", { className: "f" }, el("label", { htmlFor: pre + id, textContent: label }), el("span", {}, input, pick), el("small", { textContent: hint })));
  };
  if (withVault) folder("vault", "Vault folder", "An Obsidian vault you have, or a new folder");
  folder("project", "Project folder (optional)", "Chats that work there are shown too");
  folder("outputs", "Pictures and clips (optional)", "Besides the vault's own _outputs folder" + (withVault ? "" : ". Put ; between several"));
  const tool = el("select", { id: pre + "tool" }); [["both", "Claude Code and Codex"], ["claude", "Claude Code"], ["codex", "Codex"]].forEach(([v, t]) => tool.append(el("option", { value: v, textContent: t })));
  into.append(el("div", { className: "f" }, el("label", { htmlFor: pre + "tool", textContent: "Which AI do you use?" }), el("span", {}, tool)));
}
form($("startForm"), "a_", true); form($("setForm"), "b_", false);
const values = pre => Object.fromEntries(["vault", "project", "outputs", "tool"].filter(k => $(pre + k)).map(k => [k, $(pre + k).value]));
const toolOf = t => t.length === 1 ? t[0] : "both";
function say(t) { $("msg").textContent = t || ""; $("msg").style.display = t ? "block" : "none"; }
function busy(b, text) { b.dataset.text = b.dataset.text || b.textContent; b.disabled = !!text; b.textContent = text || b.dataset.text; }

function draw() {
  const at = S.set ? tab : "start"; document.querySelectorAll("section").forEach(x => x.classList.toggle("on", x.id === at));
  document.querySelectorAll("#nav button").forEach(b => { b.classList.toggle("on", b.dataset.to === at); b.disabled = !S.set; });
  $("ver").textContent = "Version " + S.version; if (!S.set) return;
  const words = { on: ["Your wallpaper is on", ""], starting: ["Your wallpaper is starting", ""], paused: ["Your wallpaper is paused", "A full-screen program covers it. It goes on by itself."], off: ["Your wallpaper is off", "The background parts still run, so nothing is missed."] }[S.wallpaper];
  $("head").textContent = words[0]; $("sub").textContent = words[1] || S.vault;
  $("show").checked = S.showOnDesktop; $("autostart").checked = S.startWithWindows; $("autostart").disabled = !S.installed; $("pause").checked = S.pauseFullscreen;
  $("parts").replaceChildren(...S.parts.map(p => el("div", { className: "row" }, el("span", { className: "dot" + (p.ok ? " ok" : "") }), el("div", { textContent: p.name }), el("small", { textContent: p.ok ? (p.stays ? "Running" : "Every minute") : "Starting again" }))));
  $("vaultPath").textContent = S.vault; $("own").textContent = S.ownFiles ? "This vault has changes of its own, so updates leave them alone" : "Put the page and scripts of this version into the vault"; $("update").disabled = S.ownFiles;
  if (!filled) { filled = true; $("b_project").value = S.project; $("b_outputs").value = S.outputs; $("b_tool").value = toolOf(S.tools); }
}
chrome.webview.addEventListener("message", e => {
  const m = e.data; if (m.error) { say(m.error); ["go", "save", "update"].forEach(i => busy($(i))); }
  if (m.done) { ["go", "save", "update"].forEach(i => busy($(i))); if (S) $("update").disabled = S.ownFiles; }
  if (m.picked) $(m.picked).value = m.path;
  if (m.state) { S = m.state; draw(); }
});
document.querySelectorAll("#nav button").forEach(b => b.onclick = () => { tab = b.dataset.to; filled = false; say(); draw(); });
document.querySelectorAll("[data-do]").forEach(b => b.onclick = () => send(b.dataset.do));
["show", "autostart", "pause"].forEach(i => $(i).onchange = e => send(i, { on: String(e.target.checked) }));
const long = (id, text, act) => $(id).onclick = () => { say(); busy($(id), text); act(); };
long("go", "Setting up\u2026", () => send("setup", values("a_"))); long("save", "Saving\u2026", () => send("settings", values("b_"))); long("update", "Updating\u2026", () => send("update", { tool: toolOf(S.tools) }));
send("ready");
