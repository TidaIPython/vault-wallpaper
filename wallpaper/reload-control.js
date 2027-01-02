(function(){
  "use strict";
  if(document.getElementById("wallpaperReload"))return;
  var row=document.getElementById("zoomBtns");if(!row)return;
  var style=document.createElement("style");style.textContent="#wallpaperReload{width:26px;height:26px;display:grid;place-items:center;border:0;padding:0;background:none;color:#626a74;cursor:pointer;pointer-events:auto;margin:0}#wallpaperReload:hover,#wallpaperReload:focus-visible{color:#d5d8dd}#wallpaperReload:disabled{opacity:.4;cursor:wait}#wallpaperReload svg{width:13px;height:13px;fill:none;stroke:currentColor;stroke-width:1.35;stroke-linecap:round;stroke-linejoin:round}#wallpaperReloadNotice{position:absolute;right:0;bottom:30px;max-width:260px;padding:7px 9px;background:#101216;border:1px solid #2a2d34;border-radius:7px;color:#b4bac5;font:11px 'Segoe UI',sans-serif;white-space:normal;pointer-events:none}";document.head.appendChild(style);
  var button=document.createElement("button");button.id="wallpaperReload";button.type="button";button.title="Reload wallpaper view and local helpers (not an app update)";button.setAttribute("aria-label","Reload wallpaper");
  var ns="http://www.w3.org/2000/svg",svg=document.createElementNS(ns,"svg"),path=document.createElementNS(ns,"path");svg.setAttribute("viewBox","0 0 16 16");svg.setAttribute("aria-hidden","true");path.setAttribute("d","M12.7 5.6A5.3 5.3 0 1 0 13 9.6M12.7 2.4v3.5H9.2");svg.appendChild(path);button.appendChild(svg);row.appendChild(button);
  var notice=document.createElement("span");notice.id="wallpaperReloadNotice";notice.setAttribute("role","status");notice.setAttribute("aria-live","polite");notice.hidden=true;row.appendChild(notice);
  var pending=false,lastClick=0,warningTimer=0,replyTimer=0;
  function message(text){notice.textContent=String(text||"");notice.hidden=!text;clearTimeout(warningTimer);if(text)warningTimer=setTimeout(function(){notice.hidden=true;},5500);}
  function finish(text){pending=false;button.disabled=false;clearTimeout(replyTimer);if(text)message(text);}
  window.ANNEX_RELOAD_RESULT=function(text){finish(text);};
  function visibleDirtyDraft(){
    return Array.from(document.querySelectorAll('textarea,input[type="text"],input[type="search"],[contenteditable="true"]')).some(function(el){
      if(el.disabled||el.readOnly||!el.getClientRects().length)return false;
      var value=el.isContentEditable?el.textContent:el.value;
      if(!String(value||"").trim())return false;
      return el.isContentEditable||String(value)!==String(el.defaultValue||"");
    });
  }
  async function prepareDrafts(){
    // The shared draft manager may explicitly save and close/minimize its fields first.
    var manager=window.WALLPAPER_DRAFT_MANAGER;
    if(manager&&typeof manager.prepareForReload==="function"){
      var answer=await Promise.race([Promise.resolve().then(function(){return manager.prepareForReload();}),new Promise(function(resolve){setTimeout(function(){resolve(false);},1800);})]);
      if(answer!==true)return false;
    }
    // If no shared manager exists, never discard dirty text. Legacy native message forms are checked again by the app.
    return !visibleDirtyDraft();
  }
  ["pointerdown","mousedown","mouseup"].forEach(function(n){button.addEventListener(n,function(e){e.stopPropagation();});});
  button.addEventListener("click",async function(e){
    e.preventDefault();e.stopPropagation();
    var now=Date.now();if(!e.isTrusted||pending||now-lastClick<1800)return;lastClick=now;
    if(document.documentElement.classList.contains("gaming")){message("Wait until the game is closed.");return;}
    if(!window.chrome||!window.chrome.webview||typeof window.chrome.webview.postMessage!=="function"){message("Reload requires the desktop app.");return;}
    pending=true;button.disabled=true;
    try{
      if(!await prepareDrafts()){finish("Save or close your message draft first.");return;}
      message("Checking whether reload is safe...");
      replyTimer=setTimeout(function(){finish("Reload not available in this app version; no changes made.");},4500);
      window.chrome.webview.postMessage("reload");
    }catch(err){finish("Could not verify the draft; reload cancelled.");}
  });
})();