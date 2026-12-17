"use strict";
const BASE = "https://klyjjjebzsahehqrlenz.supabase.co";
const PUBLIC = "sb_publishable_6LvHbp6JfrfU0TeOnJw0JQ_t6aNcqwf";
const BUCKET = "itunes-editorial-images";
const slots = { home:"Inicio", holograms:"Hologramas", login:"Inicio de sesión" };
const extensions = {"image/jpeg":"jpg","image/png":"png","image/webp":"webp"};
const $ = id => document.getElementById(id);
let token = null, busy = false;
function message(text, error=false) { $("status").textContent=text; $("status").className=error?"error":""; }
async function api(path, options={}, authorized=true) {
  const headers = {"apikey":PUBLIC,...options.headers};
  if (authorized) { if (!token) throw Error("Inicia sesión."); headers.Authorization="Bearer "+token; }
  const response=await fetch(BASE+path,{...options,headers,cache:"no-store",redirect:"error"});
  if (!response.ok) throw Error(response.status===401?"Sesión vencida. Vuelve a iniciar sesión.": "Solicitud rechazada (HTTP "+response.status+").");
  const content=await response.text(); return content?JSON.parse(content):null;
}
function element(tag,text) { const node=document.createElement(tag); if(text!==undefined)node.textContent=text;return node; }
function validPath(slot,path) { return typeof path==="string" && new RegExp("^"+slot+"/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\.(jpg|png|webp)$").test(path); }
function showImage(container,slot,path) {
  container.replaceChildren();
  if (!validPath(slot,path)) {container.textContent="Fondo original de la aplicación";return;}
  const img=element("img"); img.alt="Fondo publicado";img.src=BASE+"/storage/v1/object/public/"+BUCKET+"/"+path;
  img.onerror=()=>{container.textContent="No se pudo cargar la imagen publicada.";};container.append(img);
}
async function exclusive(work) {
  if(busy)return;busy=true;
  for(const button of document.querySelectorAll("button"))button.disabled=true;
  try{await work();}catch(e){message(e.message,true);}
  finally{busy=false;for(const button of document.querySelectorAll("button"))button.disabled=false;}
}
async function publish(slot,path) {
  if(path!==null&&!validPath(slot,path))throw Error("Ruta de imagen inválida.");
  await api("/rest/v1/itunes_visual_revisions",{method:"POST",headers:{"Content-Type":"application/json","Prefer":"return=minimal"},body:JSON.stringify({slot,image_path:path})});
  await load();message("Fondo publicado. La aplicación lo consultará en su próximo ciclo.");
}
async function upload(slot,file) {
  if(!file||!extensions[file.type]||file.size<1||file.size>12000000)throw Error("Elige PNG, JPG o WebP de hasta 12 MB.");
  const bitmap=await createImageBitmap(file);const {width,height}=bitmap;bitmap.close();
  if(width<1||height<1||width>4096||height>4096)throw Error("Dimensiones permitidas: hasta 4096 × 4096.");
  const path=slot+"/"+crypto.randomUUID()+"."+extensions[file.type];
  await api("/storage/v1/object/"+BUCKET+"/"+path,{method:"POST",headers:{"Content-Type":file.type,"x-upsert":"false"},body:file});
  await publish(slot,path);
}
async function load(){
  const rows=await Promise.all(Object.keys(slots).map(slot=>api("/rest/v1/itunes_visual_revisions?select=id,image_path,created_at&slot=eq."+slot+"&order=created_at.desc,id.desc&limit=30")));
  const cards=$("cards");cards.replaceChildren();
  Object.entries(slots).forEach(([slot,name],index)=>{
    const history=rows[index];const art=element("article");art.append(element("h2",name));
    const preview=element("div");preview.className="preview";showImage(preview,slot,history[0]?.image_path);art.append(preview);
    const file=element("input");file.type="file";file.accept="image/png,image/jpeg,image/webp";file.setAttribute("aria-label","Imagen para "+name);art.append(file);
    art.append(element("small","Hasta 4096 × 4096 · 12 MB. La imagen no se reduce al subirla."));
    const actions=element("div");actions.className="actions";
    const save=element("button","Publicar imagen");save.onclick=()=>exclusive(()=>upload(slot,file.files[0]));
    const reset=element("button","Restaurar original");reset.onclick=()=>exclusive(()=>publish(slot,null));
    actions.append(save,reset);art.append(actions);
    const select=element("select");select.setAttribute("aria-label","Historial de "+name);
    const opt=element("option","Selecciona una versión");opt.value="";select.append(opt);
    history.forEach((row,i)=>{const option=element("option",new Date(row.created_at).toLocaleString()+" · "+(row.image_path?"Imagen":"Original")+(i===0?" (actual)":""));option.value=row.id;select.append(option);});
    art.append(select);
    const rollback=element("button","Restaurar versión");rollback.onclick=()=>exclusive(async()=>{const row=history.find(r=>r.id===select.value);if(!row)throw Error("Selecciona una versión.");await publish(slot,row.image_path);});art.append(rollback);cards.append(art);
  });
}
function signedOut(){token=null;$("editor").hidden=true;$("login").hidden=false;$("logout").hidden=true;$("cards").replaceChildren();}
$("auth").addEventListener("submit",event=>{event.preventDefault();exclusive(async()=>{
  const email=$("email").value.trim(),password=$("password").value;$("password").value="";
  const result=await api("/auth/v1/token?grant_type=password",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({email,password})},false);
  token=result.access_token;
  try{const membership=await api("/rest/v1/itunes_visual_admins?select=user_id&limit=1");if(membership.length!==1)throw Error("Esta cuenta no tiene permiso de editor visual.");await load();}
  catch(e){signedOut();throw e;}
  $("login").hidden=true;$("editor").hidden=false;$("logout").hidden=false;message("Sesión administrativa iniciada.");
});});
$("logout").onclick=()=>exclusive(async()=>{try{await api("/auth/v1/logout",{method:"POST"});}finally{signedOut();message("Sesión cerrada.");}});
$("reload").onclick=()=>exclusive(load);
