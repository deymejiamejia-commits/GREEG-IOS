from fastapi.responses import HTMLResponse


def render_nexus_ui(app_id: str) -> HTMLResponse:
    if app_id not in {"3105", "3106"}:
        raise ValueError("Unsupported app")
    html = r'''<!doctype html>
<html lang="es">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="theme-color" content="#050a13"><title>X TERMINIO GREGG EXTERNAL</title>
<style>
:root{color-scheme:dark;--blue:#168cff;--cyan:#48c9ff;--panel:#081321;--line:#174b79;--green:#00f58a}
*{box-sizing:border-box}html,body{margin:0;width:100%;height:100%;background:#030811;color:#f4f8ff;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
body{overflow:hidden;background:radial-gradient(ellipse at 50% 12%,#102d4e 0,#071323 38%,#02060d 78%)}
#app{height:100dvh;display:flex;flex-direction:column;padding:calc(env(safe-area-inset-top) + 8px) 12px calc(env(safe-area-inset-bottom) + 8px);gap:8px}
header{height:42px;display:flex;align-items:center;justify-content:space-between;flex:none}
.brand{font-weight:1000;letter-spacing:.7px;font-size:17px}.brand span{color:#2b9dff;text-shadow:0 0 12px #148dff}
.dots{width:38px;height:38px;border:1px solid #1c5685;border-radius:12px;background:#07111f;color:white;font-size:23px;line-height:1}
main{flex:1;min-height:0;overflow-y:auto;scrollbar-width:none;padding-bottom:8px}main::-webkit-scrollbar{display:none}
.page{display:none;min-height:100%;animation:fade .18s ease}.page.active{display:block}#home,#holograms{padding-top:12px}@keyframes fade{from{opacity:.5;transform:translateY(4px)}to{opacity:1;transform:none}}
.hero{position:relative;min-height:min(66vh,640px);height:100%;max-height:720px;border:1px solid #1d6db0;border-radius:17px;overflow:hidden;background:radial-gradient(ellipse at 50% 48%,#184d7d 0,#09213d 35%,#030b17 76%);box-shadow:0 0 18px #0879d855,inset 0 0 30px #0a67aa33}
.hero:before{content:"";position:absolute;inset:0;background:radial-gradient(ellipse at 18% 18%,#168dff55,transparent 35%),radial-gradient(ellipse at 85% 80%,#0c5dbb66,transparent 40%),repeating-linear-gradient(135deg,transparent 0 23px,#2e9cff0c 24px 26px)}
.hero-art{position:absolute;inset:4% 2% 3%;display:flex;align-items:center;justify-content:center;background:radial-gradient(ellipse,#2469a644,transparent 65%)}.hero-art:before{content:"NEXUS HACK";position:absolute;top:4%;left:0;right:0;text-align:center;font-size:clamp(24px,8vw,42px);font-weight:1000;letter-spacing:5px;color:#d7eaff;text-shadow:0 0 8px #168cff,0 0 24px #8b35ff;opacity:.82;pointer-events:none}
.hero-art img{width:100%;height:100%;object-fit:contain;filter:drop-shadow(0 0 15px #138bff99)}
.hero-placeholder{width:100%;height:100%;display:flex;align-items:center;justify-content:center;text-align:center;color:#a9d9ff;font-weight:900;letter-spacing:3px;text-shadow:0 0 16px #168cff}
.target{position:absolute;min-width:86px;padding:8px 10px;border-radius:22px;background:#06101def;border:1.5px solid #51c9ff;box-shadow:0 0 10px #138dff88;color:#fff;font-size:10px;font-weight:900;letter-spacing:.8px}
.target.on,.item.selected,.holo.selected{border-color:var(--green);box-shadow:0 0 15px #00f58a99;color:#b9ffdf;background:#05251b}
#head{left:4%;top:16%}#drag{right:4%;top:12%}#chest{left:4%;bottom:19%}#neck{right:4%;bottom:42%}
.holo-heading{display:flex;align-items:center;justify-content:space-between;gap:10px;margin:4px 2px 12px}.holo-heading .section-title{margin:0}#saveConfig{flex:none;padding:12px 15px;border:1px solid #168cff;border-radius:12px;background:#071321;color:#fff;font-size:11px;font-weight:1000;letter-spacing:.8px}#saveConfig:active{border-color:var(--green);color:#b9ffdf}.section-title{font-size:16px;font-weight:1000;letter-spacing:1.2px;margin:4px 2px 12px;text-shadow:0 0 10px #168cff77}
.card{display:flex;align-items:center;gap:12px;min-height:112px;padding:10px;margin:0 0 10px;border-radius:13px;border:1px solid #1c5e94;background:linear-gradient(110deg,#071321,#111d2b 70%,#07101b);box-shadow:0 0 10px #0879ff22}
.card-art{width:42%;height:90px;flex:none;border-radius:8px;overflow:hidden;background:radial-gradient(circle,#1b6bb5,#061426 70%);display:grid;place-items:center;color:#c5e8ff;font-size:11px;font-weight:900;text-align:center}
.card-art img{width:100%;height:100%;object-fit:cover}.card-label{font-size:11px;font-weight:1000;letter-spacing:.45px;line-height:1.45;text-transform:uppercase}
.texture-list{display:flex;flex-direction:column;gap:8px}.item{display:flex;align-items:center;gap:12px;min-height:58px;padding:8px 12px;border:1px solid #164d7d;border-radius:12px;background:#050a11d9;font-size:12px;font-weight:850}
.thumb{width:38px;height:38px;border-radius:7px;flex:none;background:linear-gradient(135deg,#234e79,#080d17);display:grid;place-items:center;overflow:hidden}.thumb img{width:100%;height:100%;object-fit:cover}
.holo-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:10px}.holo{border:1px solid #1a5a91;border-radius:13px;padding:8px 4px;background:linear-gradient(160deg,#0b1b2d,#030912);text-align:center;min-height:145px;color:#fff;font-size:10px;font-weight:900}
.holo-art{height:78px;border-radius:8px;background:radial-gradient(circle,#1c6ab0,#081323 70%);display:grid;place-items:center;color:#c9eaff;font-size:10px;margin-bottom:8px}
nav{display:flex;gap:7px;flex:none;height:54px}
nav button{flex:1;border:1px solid #233c53;border-radius:12px;background:#0a111b;color:#9fb0c2;font-size:11px;font-weight:850}
nav button.active{border-color:#54caff;color:#bcecff;background:linear-gradient(120deg,#10263b,#07111e);box-shadow:0 0 12px #158cff44}
#menu{position:fixed;z-index:5;right:14px;top:calc(env(safe-area-inset-top) + 55px);width:168px;padding:6px;border:1px solid #1d5d91;border-radius:12px;background:#07111ff5;box-shadow:0 12px 30px #000b;display:none}
#menu.open{display:block}#menu button{display:block;width:100%;padding:12px 10px;text-align:left;background:transparent;border:0;color:white;font-size:12px;font-weight:850}
@media(min-width:700px){#app{max-width:480px;margin:auto}.hero{min-height:640px}.card-art{width:38%}}
</style></head>
<body><div id="app">
<header><div class="brand">X TERMINIO <span>GREGG</span></div><button class="dots" id="dots" aria-label="Menú">···</button></header>
<div id="menu"><button data-page="stats">ESTADO</button><button data-page="skies">CIELO MOD</button><button data-page="textures">TEXTURAS</button></div>
<main>
<section class="page active" id="home">
<div class="hero"><div class="hero-art" aria-hidden="true"></div>
<button class="target" id="head" data-action="toggle" data-name="HEAD">HEAD</button><button class="target" id="drag" data-action="toggle" data-name="DRAG">DRAG</button><button class="target" id="chest" data-action="toggle" data-name="CHEST">CHEST</button><button class="target" id="neck" data-action="toggle" data-name="NECK">NECK</button></div>
</section>
<section class="page" id="holograms"><div class="holo-heading"><div class="section-title">HOLOGRAMAS</div><button id="saveConfig" type="button" aria-label="Guardar para Atajos">GUARDAR</button></div><div class="holo-grid">
<button class="holo" data-action="hologram" data-name="BUBBLES"><div class="holo-art">HOLO CALAVERA</div>HOLO CALAVERA</button>
<button class="holo" data-action="hologram" data-name="NEXUS_LOGO"><div class="holo-art">HOLO FUEGO</div>HOLO FUEGO</button>
<button class="holo" data-action="hologram" data-name="HOLO_PERSONAJE"><div class="holo-art">HOLO HALLOWEN</div>HOLO HALLOWEN</button>
<button class="holo" data-action="hologram" data-name="PABLO"><div class="holo-art">HOLO SANGRE</div>HOLO SANGRE</button>
<button class="holo" data-action="hologram" data-name="MENCHO"><div class="holo-art">HOLO VERDE</div>HOLO VERDE</button>
</div></section>
<section class="page" id="skies"><div class="section-title">CIELOS MOD</div>
<div class="card" data-action="sky" data-name="SKY_NEXUS"><div class="card-art">IMAGEN 1</div><div class="card-label">CIELO CON LOGO NEXUS</div></div>
<div class="card" data-action="sky" data-name="SKY_MIA"><div class="card-art">IMAGEN 2</div><div class="card-label">CIELO MIA KHALIFA</div></div>
<div class="card" data-action="sky" data-name="SKY_SCARFACE"><div class="card-art">IMAGEN 3</div><div class="card-label">CIELO SCARFACE</div></div>
</section>
<section class="page" id="textures"><div class="section-title">TEXTURAS</div><div class="texture-list">
<div class="item" data-action="texture" data-name="GOKU" data-slot="TEXTURE_GOKU"><div class="thumb">IMG</div>Goku</div>
<div class="item" data-action="texture" data-name="GORDO" data-slot="TEXTURE_GORDO"><div class="thumb">IMG</div>Gordo</div>
<div class="item" data-action="texture" data-name="ZELIKA GORDO" data-slot="TEXTURE_ZELIKA_GORDO"><div class="thumb">IMG</div>Zelika Gordo</div>
<div class="item" data-action="texture" data-name="JAVIER MILLER" data-slot="TEXTURE_JAVIER_MILLER"><div class="thumb">IMG</div>Javier Miller</div>
<div class="item" data-action="texture" data-name="MADURO NIKE" data-slot="TEXTURE_MADURO_NIKE"><div class="thumb">IMG</div>Maduro Nike</div>
<div class="item" data-action="texture" data-name="MADURO NORMAL" data-slot="TEXTURE_MADURO_NORMAL"><div class="thumb">IMG</div>Maduro Normal</div>
<div class="item" data-action="texture" data-name="MADURO PRESO-2" data-slot="TEXTURE_MADURO_PRESO_2"><div class="thumb">IMG</div>Maduro Preso</div>
<div class="item" data-action="texture" data-name="ZELIKA NORMAL" data-slot="TEXTURE_ZELIKA_NORMAL"><div class="thumb">IMG</div>Zelika Normal</div>
<div class="item" data-action="texture" data-name="PRESIDENTE DEL SALVADOR" data-slot="TEXTURE_PRESIDENTE_EL_SALVADOR"><div class="thumb">IMG</div>Presidente del Salvador</div>
</div></section>
<section class="page" id="stats"><div class="section-title">ESTADO / ESTADÍSTICAS</div><div class="card"><div class="card-label">ESTADO DE LA APLICACIÓN</div></div></section>
</main>
<nav><button class="active" data-page="home">◎<br>INICIO</button><button data-page="holograms">⬡<br>HOLOGRAMAS</button></nav>
</div>
<script>
(()=>{const appId="3105";const pages=["home","holograms","skies","textures","stats"];function show(id){pages.forEach(p=>document.getElementById(p)?.classList.toggle("active",p===id));document.querySelectorAll("nav button").forEach(b=>b.classList.toggle("active",b.dataset.page===id));document.getElementById("menu").classList.remove("open");document.querySelector("main").scrollTop=0;send("section",id)}
function send(action,name){try{window.webkit?.messageHandlers?.nexus?.postMessage({app_id:appId,action,name})}catch(e){}}
document.querySelectorAll("nav [data-page]").forEach(b=>b.addEventListener("click",()=>show(b.dataset.page)));
document.getElementById("dots").addEventListener("click",()=>document.getElementById("menu").classList.toggle("open"));
document.querySelectorAll("#menu button").forEach(b=>b.addEventListener("click",()=>{show(b.dataset.page);if(b.dataset.page==="stats")send("stats","OPEN")}));
function selectOnly(selector,element){document.querySelectorAll(selector).forEach(item=>{const on=item===element;item.classList.toggle("selected",on);if(item.classList.contains("target"))item.classList.toggle("on",on);});}
document.querySelectorAll("[data-action]").forEach(el=>el.addEventListener("click",()=>{const a=el.dataset.action,n=el.dataset.name;if(a==="toggle"){selectOnly(".target",el);send(a,n);return;}if(a==="hologram"){selectOnly(".holo",el);send(a,n);return;}if(a==="sky"){selectOnly("#skies .card",el);send(a,n);return;}if(a==="texture"){selectOnly("#textures .item",el);send(a,n);return;}send(a,n)}));
function hydratePatchImages(){
const images=window.NEXUS_PATCH_IMAGES||{};
const put=(container,key)=>{const url=images[key.toLowerCase()]||images[key];if(!container||!url)return;const img=document.createElement("img");img.src=url;img.alt=key;img.loading="lazy";container.replaceChildren(img);};
document.querySelectorAll("#skies .card").forEach(el=>put(el.querySelector(".card-art"),el.dataset.name));
document.querySelectorAll("#textures .item").forEach(el=>{const key=el.dataset.slot||("TEXTURE_"+el.dataset.name.toUpperCase().replace(/ /g,"_").replace(/-/g,"_"));put(el.querySelector(".thumb"),key);});
document.querySelectorAll("#holograms .holo").forEach(el=>{const key=el.dataset.name==="BUBBLES"?"BUBBLES":el.dataset.name;put(el.querySelector(".holo-art"),key);});const hero=document.querySelector(".hero-art");if(hero&&window.NEXUS_BACKGROUND_IMAGE)hero.style.backgroundImage=`linear-gradient(#06101a55,#06101a55),url("${window.NEXUS_BACKGROUND_IMAGE}")`;
}
window.addEventListener("nexus-patch-images-ready",hydratePatchImages);hydratePatchImages();
function resendSelectionsAndSave(){
const selection={
h:document.querySelector(".holo.selected")?.dataset.name||"",
a:document.querySelector(".target.on")?.dataset.name||"",
s:document.querySelector("#skies .card.selected")?.dataset.name||"",
t:document.querySelector("#textures .item.selected")?.dataset.name||""
};
const chosen=[[".target.on","toggle"],[".holo.selected","hologram"],["#skies .card.selected","sky"],["#textures .item.selected","texture"]];
for(const [selector,action] of chosen){const item=document.querySelector(selector);if(item?.dataset.name)send(action,item.dataset.name);}
send("save",JSON.stringify(selection));
}
document.getElementById("saveConfig")?.addEventListener("click",resendSelectionsAndSave);
})();
</script></body></html>'''
    return HTMLResponse(content=html, headers={"Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"})
