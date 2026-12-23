from fastapi.responses import HTMLResponse


def render_nexus_ui(app_id: str) -> HTMLResponse:
    if app_id not in {"3105", "3106"}:
        raise ValueError("Unsupported app")
    html = r'''<!doctype html>
<html lang="es">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="theme-color" content="#050a13"><title>ITUNES STORE</title>
<style>
:root{color-scheme:dark;--line:#1d6db0;--green:#00f58a}
*{box-sizing:border-box}html,body{margin:0;width:100%;height:100%;background:#030811;color:#f4f8ff;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
body{background:radial-gradient(ellipse at 50% 12%,#102d4e 0,#071323 38%,#02060d 78%)}
#app{height:100dvh;display:flex;flex-direction:column;padding:calc(env(safe-area-inset-top) + 8px) 12px calc(env(safe-area-inset-bottom) + 8px);gap:8px}
header{height:42px;display:flex;align-items:center;justify-content:space-between;flex:none}
.brand{font-weight:1000;letter-spacing:.7px;font-size:17px}.brand span{color:#2b9dff;text-shadow:0 0 12px #148dff}
.dots{width:38px;height:38px;border:1px solid #1c5685;border-radius:12px;background:#07111f;color:white;font-size:23px}
main{flex:1;min-height:0;overflow-y:auto;scrollbar-width:none;padding-bottom:8px}main::-webkit-scrollbar{display:none}#holograms{visibility:hidden}
.page{display:none;min-height:100%}.page.active{display:block}#home,#holograms{padding-top:12px}
.hero{position:relative;min-height:min(66vh,640px);height:100%;border:1px solid var(--line);border-radius:17px;overflow:hidden;background:radial-gradient(ellipse at 50% 48%,#184d7d 0,#09213d 35%,#030b17 76%);box-shadow:0 0 18px #0879d855,inset 0 0 30px #0a67aa33}
.hero:before{content:"";position:absolute;inset:0;background:radial-gradient(ellipse at 18% 18%,#168dff55,transparent 35%),radial-gradient(ellipse at 85% 80%,#0c5dbb66,transparent 40%),repeating-linear-gradient(135deg,transparent 0 23px,#2e9cff0c 24px 26px)}
.hero-art{position:absolute;inset:4% 2% 3%;display:flex;align-items:center;justify-content:center}
.hero-art:before{content:"ITUNES STORE";position:absolute;top:4%;font-size:clamp(24px,8vw,42px);font-weight:1000;letter-spacing:5px;color:#d7eaff;text-shadow:0 0 8px #168cff,0 0 24px #8b35ff;opacity:.82}
.hero-placeholder{color:#a9d9ff;font-weight:900;letter-spacing:3px;text-align:center}
.target{position:absolute;min-width:90px;padding:9px 11px;border-radius:22px;background:#06101def;border:1.5px solid #51c9ff;box-shadow:0 0 10px #138dff88;color:#fff;font-size:10px;font-weight:900;letter-spacing:.8px}
.target.selected,.holo.selected{border-color:var(--green);box-shadow:0 0 15px #00f58a99;color:#b9ffdf;background:#05251b}
#head{left:4%;top:16%}#drag{right:4%;top:12%}#chest{left:4%;bottom:19%}#neck{right:4%;bottom:42%}
.section-title{font-size:16px;font-weight:1000;letter-spacing:1.2px;margin:4px 2px 12px;text-shadow:0 0 10px #168cff77}
.holo-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:9px}
.holo{border:1px solid #1a5a91;border-radius:13px;padding:9px 7px;background:linear-gradient(160deg,#0b1b2d,#030912);text-align:center;min-height:112px;color:#fff;font-size:11px;font-weight:900}
.holo-art{height:65px;border-radius:8px;background:radial-gradient(circle,#1c6ab0,#081323 70%);background-size:cover;background-position:center;display:grid;place-items:center;color:#c9eaff;font-size:10px;margin-bottom:8px}
#menu{position:fixed;z-index:5;right:14px;top:calc(env(safe-area-inset-top) + 55px);width:168px;padding:6px;border:1px solid #1d5d91;border-radius:12px;background:#07111ff5;box-shadow:0 12px 30px #000b;display:none}
#menu.open{display:block}#menu button{display:block;width:100%;padding:12px 10px;text-align:left;background:transparent;border:0;color:white;font-size:12px;font-weight:850}
nav{display:flex;gap:7px;flex:none;height:54px}
nav button{flex:1;border:1px solid #233c53;border-radius:12px;background:#0a111b;color:#9fb0c2;font-size:11px;font-weight:850}
nav button.active{border-color:#54caff;color:#bcecff;background:linear-gradient(120deg,#10263b,#07111e);box-shadow:0 0 12px #158cff44}
@media(min-width:700px){#app{max-width:480px;margin:auto}.hero{min-height:640px}}
</style></head>
<body><div id="app">
<header><div class="brand">X <span>TERMINIO</span></div><button class="dots" id="dots" aria-label="Menú">···</button></header>
<div id="menu"><button data-page="stats">ESTADÍSTICAS</button></div>
<main>
<section class="page active" id="home"><div class="hero"><div class="hero-art"><div class="hero-placeholder">SELECCIONA UNA OPCIÓN</div></div>
<button class="target" id="head" data-action="toggle" data-name="HEAD">CABEZA</button>
<button class="target" id="neck" data-action="toggle" data-name="NECK">CUELLO</button>
<button class="target" id="chest" data-action="toggle" data-name="CHEST">PECHO</button>
<button class="target" id="drag" data-action="toggle" data-name="DRAG">DRAG</button></div></section>
<section class="page" id="holograms"><div class="section-title">HOLOGRAMAS</div><div class="holo-grid">
<button class="holo" data-action="hologram" data-name="holo_calavera"><div class="holo-art" data-image-key="holo_calavera">CALAVERA</div>HOLO CALAVERA</button>
<button class="holo" data-action="hologram" data-name="holo_fuego"><div class="holo-art" data-image-key="holo_fuego">FUEGO</div>HOLO FUEGO</button>
<button class="holo" data-action="hologram" data-name="holo_hallowen"><div class="holo-art" data-image-key="holo_hallowen">HALLOWEN</div>HOLO HALLOWEN</button>
<button class="holo" data-action="hologram" data-name="holo_morty"><div class="holo-art" data-image-key="holo_morty">MORTY</div>HOLO MORTY</button>
<button class="holo" data-action="hologram" data-name="holo_bicho_raro"><div class="holo-art" data-image-key="holo_bicho_raro">BICHO RARO</div>HOLO BICHO RARO</button>
<button class="holo" data-action="hologram" data-name="holo_verde"><div class="holo-art" data-image-key="holo_verde">VERDE</div>HOLO VERDE</button>
<button class="holo" data-action="hologram" data-name="holo_relieve"><div class="holo-art" data-image-key="holo_relieve">RELIEVE</div>HOLO RELIEVE</button>
<button class="holo" data-action="hologram" data-name="holo_plasmatic"><div class="holo-art" data-image-key="holo_plasmatic">PLASMATIC</div>HOLO PLASMATIC</button>
</div></section>
<section class="page" id="stats"><div class="section-title">ESTADÍSTICAS</div><div>Estado de la aplicación</div></section>
</main>
<nav><button class="active" data-page="home">◎<br>INICIO</button><button data-page="holograms">⬡<br>HOLOGRAMAS</button></nav>
</div>
<script>
(()=>{const appId="3105";const pages=["home","holograms","stats"];
function show(id){pages.forEach(p=>document.getElementById(p)?.classList.toggle("active",p===id));document.querySelectorAll("nav button").forEach(b=>b.classList.toggle("active",b.dataset.page===id));document.getElementById("menu").classList.remove("open");document.querySelector("main").scrollTop=0;send("section",id)}
function send(action,name){try{window.webkit?.messageHandlers?.nexus?.postMessage({app_id:appId,action,name})}catch(e){}}
document.querySelectorAll("nav [data-page]").forEach(b=>b.addEventListener("click",()=>show(b.dataset.page)));
document.getElementById("dots").addEventListener("click",()=>document.getElementById("menu").classList.toggle("open"));
document.querySelectorAll("#menu button").forEach(b=>b.addEventListener("click",()=>show(b.dataset.page)));
function selectOnly(selector,element){const was=element.classList.contains("selected");document.querySelectorAll(selector).forEach(item=>item.classList.remove("selected"));if(!was)element.classList.add("selected");return !was}
document.querySelectorAll("[data-action]").forEach(el=>el.addEventListener("click",()=>{const action=el.dataset.action;const selector=action==="toggle"?".target":".holo";const selected=selectOnly(selector,el);send(action,selected?el.dataset.name:"")}));
function hideLucioRestrictedHolograms(){const blocked=/(^|[^a-z])(sangre|marihuana|fantasma)([^a-z]|$)/i;const root=document.getElementById("holograms");if(!root)return;root.querySelectorAll('[data-action="hologram"],.holo,[data-image-key]').forEach(card=>{const identity=[card.dataset.name||"",card.dataset.imageKey||"",card.textContent||""].join(" ").normalize("NFD").replace(/[\\u0300-\\u036f]/g," ").replace(/[_-]+/g," ");if(blocked.test(identity)){const tile=card.closest('[data-action="hologram"],.holo')||card;tile.remove();}});}
hideLucioRestrictedHolograms();document.getElementById("holograms")?.style.setProperty("visibility","visible");
const holoRoot=document.getElementById("holograms");if(holoRoot&&"MutationObserver"in window){new MutationObserver(()=>hideLucioRestrictedHolograms()).observe(holoRoot,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:["data-name","data-image-key"]});}
function applyHologramImages(){const images=window.NEXUS_PATCH_IMAGES||{};document.querySelectorAll(".holo-art[data-image-key]").forEach(el=>{const src=images[el.dataset.imageKey];if(!src)return;el.textContent="";el.style.backgroundImage='linear-gradient(180deg,#02081422,#02081466),url("'+src+'")';el.style.backgroundSize="cover";el.style.backgroundPosition="center";});}
window.addEventListener("nexus-patch-images-ready",applyHologramImages);
applyHologramImages();
})();
</script></body></html>'''
    html = html.replace('const appId="3105";', f'const appId="{app_id}";')
    return HTMLResponse(content=html, headers={"Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"})
