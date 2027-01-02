import * as T from 'three';
import {OrbitControls} from './lib/OrbitControls.js';
import {GLTFLoader} from './lib/GLTFLoader.js';
import {GLTFExporter} from './lib/GLTFExporter.js';
const $=id=>document.getElementById(id), box=$('stage'), render=new T.WebGLRenderer({antialias:true,alpha:true}), scene=new T.Scene(),cam=new T.PerspectiveCamera(32,1,.01,10);
const graphicsQuality=new URLSearchParams(location.search).get('quality')==='max'?'max':'hd';
if(new URLSearchParams(location.search).get('editor')==='1')$('fit').open=true;
box.append(render.domElement);render.setClearColor(0x000000,0);scene.background=null;
render.outputColorSpace=T.SRGBColorSpace;
render.toneMapping=T.ACESFilmicToneMapping;
render.toneMappingExposure=1.35;
cam.position.set(0,.56,2.12);
const ctrl=new OrbitControls(cam,render.domElement);ctrl.target.set(0,.5,0);ctrl.minDistance=.45;ctrl.maxDistance=4;ctrl.enablePan=false;ctrl.update();
scene.add(new T.HemisphereLight(0xffffff,0x8e9ab0,1.25));
for(const [color,intensity,x,y,z] of [
 [0xffeee0,2.15,2,4,3],   // Key: folds and facial features.
 [0xdcecff,.85,-3,2,2],   // Soft fill keeps the unlit side legible.
 [0xe4dcff,1.3,-2,3,-3]  // Rim separates the silhouette from the background.
]){const light=new T.DirectionalLight(color,intensity);light.position.set(x,y,z);scene.add(light)}
function draw(){render.render(scene,cam)}
ctrl.addEventListener('change',draw);new ResizeObserver(()=>{
 const width=Math.max(1,box.clientWidth),height=Math.max(1,box.clientHeight);
 // Both presets are available on every iPhone. Bound the framebuffer to avoid
 // exhausting WebGL memory on older devices; MAX still supersamples HD.
 const density=window.devicePixelRatio||1;
 const pixelRatio=graphicsQuality==='max'
  ? Math.min(density*1.5,4,Math.sqrt(4200000/(width*height)))
  : Math.min(density,3,Math.sqrt(2400000/(width*height)));
 cam.aspect=width/height;cam.updateProjectionMatrix();render.setPixelRatio(pixelRatio);
 render.setSize(width,height);draw()
}).observe(box);
function configureTexture(map){
 map.colorSpace=T.SRGBColorSpace;
 map.anisotropy=Math.min(graphicsQuality==='max'?16:8,render.capabilities.getMaxAnisotropy());
 map.minFilter=T.LinearMipmapLinearFilter;
 map.magFilter=T.LinearFilter;
 map.generateMipmaps=true;
 map.needsUpdate=true;
 return map
}
const slots={all:'Todas las partes',bag:'Mochila',helmet:'Casco',top:'Torso',bottom:'Piernas',shoe:'Calzado',head:'Cabeza',hair:'Pelo',mask:'Accesorio',paint:'Pintura facial'};
for(const [id,label] of Object.entries(slots))$('slot').add(new Option(label,id));
const loader=new GLTFLoader(),items=[],local=new Map(),cache=new Map();
for(const [k,name] of [['creator','Creator · Rich Girl'],['basic','Básico']]){
 for(const slot of ['head','hair','top','bottom','shoe']){
 const key=k+slot;items.push({id:key,name:name+' · '+slots[slot],s:slot,key,refs:[]})
 }}
for(const [id,slot] of [['203050090','top'],['204050090','bottom'],['205050090','shoe'],['211050090','head']]){
 items.push({id,name:'2NBCT Bro · '+slots[slot],s:slot,key:'bro'+slot,refs:['Male_'+(slot==='head'?'Accessory':slot)+'_Cos_2NBCT_Bro']})
}
const names={monkeygod:'Monkey King',ice:'Silverblade',storm:'Silverblade Destroyer',cityheroboy:'City Hero Boy'};
const ready={'203000353':'monkeygodtop','204000200':'monkeygodbottom','205000167':'monkeygodshoe',...await(await fetch('ready.json')).json()};
for(const [prefix,title] of Object.entries(names))for(const s of ({ice:['head','top','bottom'],storm:['hair','mask','shoe','top','bottom'],monkeygod:['head'],cityheroboy:['top','bottom','shoe']})[prefix]){
 const key=prefix+(s==='mask'?'accessory':s);items.push({id:key,name:title+' · '+slots[s],s,key,refs:[]})
}
for(const [s,id] of Object.entries({top:'203000160',bottom:'204000096',shoe:'205000072',hair:'211000018',head:'maximhead'}))items.push({id,key:'maxim'+s,s,name:'Maxim · '+slots[s]+' (sin UV)',refs:[]});
const codes={"basictop": 203000001, "basicbottom": 204000001, "basicshoe": 205000001, "basichair": 211000000, "cityheroboytop": 203048000, "cityheroboybottom": 204048000, "cityheroboyshoe": 205048000, "creatortop": 203056008, "creatorbottom": 204056007, "creatorshoe": 205056006, "creatorhair": 211056012, "stormtop": 203056009, "stormbottom": 204056008, "stormshoe": 205056007, "stormaccessory": 211056013, "stormhair": 211056014};
for(const [id,s,name] of [['helmet','helmet','Casco 02'],['bag1','bag','Mochila nivel 1'],['bag2','bag','Mochila nivel 2'],['bag3','bag','Mochila nivel 3'],['Eclipse','bag','Eclipse'],['Comic24','bag','Comic 24'],['maxtop','top','MAX · Torso'],['maxbottom','bottom','MAX · Piernas'],['maxshoe','shoe','MAX · Calzado']])items.push({id,s,name,key:id,refs:[]});
for(const x of items)if(codes[x.key])x.id=String(codes[x.key]);
const assigned=new Map(items.map(x=>[x.id,x]));
for(const [id,name,refs] of await (await fetch('ropa.json')).json()){
 if(assigned.has(id)){let x=assigned.get(id);x.refs=refs.concat(name);continue}
 let s={203:'top',204:'bottom',205:'shoe',214:'paint'}[id.slice(0,3)]||(/accessory|mask|face_|headadditive/i.test(refs.join()+name)?'mask':'hair');
 items.push({id,name,s,refs,key:ready[id]})
}
const loose=await (await fetch('texturas.json')).json();
const skinByMesh=await (await fetch('piel.json')).json();
const corrections=await (await fetch('ajustes.json')).json();
const approvedFits=await (await fetch('revisados.json')).json();
const catalog=await (await fetch('mapa.json')).json();
const texturedCatalog=Object.entries(catalog).flatMap(([id,variants])=>
 Object.entries(variants).filter(([,spec])=>Array.isArray(spec)&&spec[2]&&
  !spec[2].startsWith('generated:')).map(([sex,spec])=>({id,sex,spec})));
function approximateTexture(id,sex,meshKey){
 const family=id.slice(0,3);
 const candidates=texturedCatalog.filter(item=>item.sex===sex&&item.spec[0]===meshKey&&
  item.id.slice(0,3)===family);
 candidates.sort((a,b)=>Math.abs(Number(a.id)-Number(id))-Math.abs(Number(b.id)-Number(id)));
 return candidates[0]?.spec[2]||null
}
Object.assign(catalog,await (await fetch('aproximadas.json')).json());
catalog['211000168'].M[2]='9_-7791256287617503177';catalog['211000168'].M[3]='variante';
const paints=await (await fetch('pintura.json')).json();
for(const x of items){
 if(paints[x.id]){x.paint=true;x.key='facepaint'+x.id;x.s='paint'}
 if(x.name==='unread'||!x.name)x.name=x.refs[1]||x.refs[0]||'Artículo '+x.id;
 if(x.id==='204000103')x.name='Angelic Pants';
}
for(const [name,s,spec] of await (await fetch('otras.json')).json()){
 const sex=name.startsWith('female')?'F':'M';
 items.push({id:name,name,s,refs:[],variants:{[sex]:spec},key:'auto'+name})
}
async function painted(g,id){
 const layer=await imageLoader.loadAsync('armario/'+id+'.png');
 g.traverse(mesh=>{
  if(!mesh.isMesh||!mesh.material.map)return;
  const canvas=document.createElement('canvas'),ctx=canvas.getContext('2d');
  canvas.width=canvas.height=512;ctx.drawImage(mesh.material.map.image,0,0,512,512);ctx.drawImage(layer.image,0,0,512,512);
  mesh.material=mesh.material.clone();mesh.material.map=configureTexture(new T.CanvasTexture(canvas))
 });layer.dispose()
}
const side=()=>$('side').value;
const imageLoader=new T.TextureLoader();
async function build(spec,slot){
 const [key,groups,image,mode,name]=spec;
 const response=await fetch('armario/'+key+'.bin');
 if(!response.ok)throw Error('Falta geometría');
 const view=new DataView(await response.arrayBuffer()),n=view.getUint32(0),pos=[],uv=[],idx=[];
 for(let i=0;i<n;i++){
  let a=4+6*i,b=4+6*n+4*i;
  pos.push(1-view.getUint16(a)/32768,view.getUint16(a+4)/16384-2,2-view.getUint16(a+2)/16384);
  uv.push(view.getUint16(b+2)/65535,view.getUint16(b)/65535)
 }
 const align=corrections[key];
 if(align){
  const [q,t]=align;
  for(let i=0;i<pos.length;i+=3){
   const x=pos[i],y=pos[i+1],z=pos[i+2];
   for(let j=0;j<3;j++)pos[i+j]=t[j]+q[3*j]*x+q[3*j+1]*y+q[3*j+2]*z
  }
 }
 // Extend the temporary female shirt template to the waist of the fixed base.
 if(mode==='generada'&&slot==='top'&&name.startsWith('female_'))
  for(let i=1;i<pos.length;i+=3)pos[i]=.82+(pos[i]-.82)*1.10;
 for(let a=4+n*10;a<view.byteLength;a+=6)idx.push(view.getUint16(a),view.getUint16(a+4),view.getUint16(a+2));
 let out=new T.Group(),start=0;
 async function material(id){
  let map=null;
  if(id?.startsWith('generated:')){
   const canvas=document.createElement('canvas');canvas.width=canvas.height=256;
   const ctx=canvas.getContext('2d');ctx.fillStyle='#454c55';ctx.fillRect(0,0,256,256);
   ctx.fillStyle='#515964';
   for(let x=-256;x<512;x+=52){ctx.beginPath();ctx.moveTo(x,0);ctx.lineTo(x+70,0);ctx.lineTo(x+326,256);ctx.lineTo(x+256,256);ctx.fill()}
   map=new T.CanvasTexture(canvas)
  }else if(id)map=await imageLoader.loadAsync('armario/'+id+(id==='beard14'?'.png':'.jpg'));
  if(map){configureTexture(map);map.wrapS=map.wrapT=T.RepeatWrapping}
  return new T.MeshStandardMaterial({map,alphaTest:id==='beard14'?.28:0,side:T.DoubleSide,color:map?0xffffff:0xa2aabb,roughness:.8})
 }
 const textureImage=image?.startsWith('generated:')
  ? approximateTexture(image.split(':')[1],image.split(':')[2],key)||image : image;
 const main=await material(textureImage);
 for(let j=0;j<groups.length;j++){
  const g=new T.BufferGeometry(),indices=idx.slice(start,start+groups[j]);start+=groups[j];
  let hi=-10,lo=10;
  for(const i of indices){hi=Math.max(hi,pos[i*3+1]);lo=Math.min(lo,pos[i*3+1])}
  g.setAttribute('position',new T.Float32BufferAttribute(pos,3));g.setAttribute('uv',new T.Float32BufferAttribute(uv,2));g.setIndex(indices);g.computeVertexNormals();
  let feet=slot==='bottom'&&hi<.13;
  const skin=skinByMesh[key] ? skinByMesh[key].includes(j) : feet||(j===1&&(key==='9999_179'||name==='male_tshirt_v-neck'||name==='male_pants_short'))||(key!=='9999_179'&&slot==='top'&&groups.length===2&&j===0&&groups[0]<groups[1]*.6);
  let mat=skin?await material(name.startsWith('female')?'08931d602aafcbd40a6694bda9c740c6_1_female_Newbody_d':'ed800ec4a4d80034a9fd572581486e60_1_male_body_D'):main;
  const obj=new T.Mesh(g,mat);obj.name=name+'_'+j;obj.userData.feet=feet;out.add(obj)
 }
 return out
}
for(const x of items){
 const variants=catalog[x.id];if(!variants)continue;
 if(!x.key||x.key.startsWith('maxim')){
  x.variants=variants;
  if(x.id==='214038010')x.s='mask';else if(x.id.startsWith('211'))x.s=/accessory|mask|headadditive|face_/i.test((variants.M||variants.F)[4])?'mask':'hair';
 }
}
const face=items.find(x=>x.id==='maximhead');
face.variants={M:['9999_9',[3600],'ad260e574b736694ea84e25f33df0bba_1_male_head_sc_foodieboy_d','directa','male_head_sc_foodieboy']};
function syncSide(){
 for(const x of items)if(x.variants){
  const v=x.variants; x.sex=side()==='auto'?['M','F'].filter(k=>v[k]).sort((a,b)=>['directa','variante','gris','generada'].indexOf(v[a][3])-['directa','variante','gris','generada'].indexOf(v[b][3]))[0]:v[side()]?side():v.M?'M':'F';x.spec=v[x.sex];x.key='auto'+x.id;
  x.name=x.name.replace(' (sin UV)','');
  const internal=x.spec[4];
  if(internal.includes('_shoe_'))x.s='shoe';
  else if(internal.includes('_hair_'))x.s='hair';
  else if(internal.includes('_accessory_'))x.s='mask';
 }
}
syncSide();
$('side').onchange=()=>{syncSide();list();show(worn)};
function desc(x){return local.has(x.id)?'GLB local':x.paint?'Pintura sobre Maxim':x.spec?x.sex+' · '+({directa:'Malla y textura',variante:'Ajuste estimado',gris:'Sin textura',generada:'Malla aproximada generada'}[x.spec[3]]):'Probar en 3D'}
async function profile(){
 const query=new URLSearchParams(location.search), supplied=query.get('clothes');
 const ids=supplied===null?['203001089','204000103','205000070','211000168','211000303','214000053']:supplied.split(',').filter(id=>/^[0-9]{9}$/.test(id)).slice(0,24);
 const equipped=ids.map(id=>items.find(x=>x.id===id)).filter(Boolean);
 const femaleOnly=equipped.some(x=>x.variants?.F&&!x.variants?.M),maleOnly=equipped.some(x=>x.variants?.M&&!x.variants?.F);
 const profileSex=femaleOnly&&!maleOnly?'F':maleOnly&&!femaleOnly?'M':'auto';
 $('side').value=profileSex;syncSide();
 const w=profileSex==='F'?baseOutfitFor('F'):{head:face};
 const missing=[];
 for(const id of ids){
  const x=items.find(x=>x.id===id);if(x&&x.key)w[x.s]=x
  else missing.push(id)
 }
 const mounted=await show(w);if(!mounted||worn!==w)return;
 if(supplied!==null){
  const approximate=ids.filter(id=>{
   const x=items.find(item=>item.id===id);
   return ['generada','gris','variante'].includes(x?.spec?.[3])
  });
  info((query.get('uid')?'UID '+query.get('uid')+' · ':'')+
   (missing.length?'Sin modelo para '+missing.join(', '):
    approximate.length?'Ajuste aproximado para '+approximate.join(', '):
    'Equipamiento cargado del perfil'))
 }
}
$('profile').onclick=profile;

const db=await new Promise(resolve=>{try{let r=indexedDB.open('armario1',1);r.onupgradeneeded=()=>r.result.createObjectStore('glb');r.onsuccess=()=>resolve(r.result);r.onerror=()=>resolve(null)}catch{resolve(null)}});
function storage(action,...args){return new Promise((ok,no)=>{if(!db)return no(Error('Almacenamiento local bloqueado'));let r=db.transaction('glb','readwrite').objectStore('glb')[action](...args);r.onsuccess=()=>ok(r.result);r.onerror=()=>no(r.error)})}
if(db)for(let id of await storage('getAllKeys'))local.set(id,true);
let worn={},figure,selected,limit=50,seq=0,comparisonMode='equipped';
const base=(await loader.loadAsync('Maxim-base.glb')).scene;
// Keep the stage clear until the outfit and its textures are ready.
figure=new T.Group();scene.add(figure);draw();
info('Cargando las prendas del perfil…');
const fitDefaults=key=>approvedFits[key]?.slice()||[0,0,0,0,0,0,100];
function loadFit(key){
 try{return JSON.parse(localStorage.getItem(key))||fitDefaults(key)}catch{return fitDefaults(key)}
}
function applyFit(a,values){
 const [x,y,z,yaw,pitch,roll,size]=values;
 const c=a.userData.anchor;
 a.scale.setScalar(size/100);a.rotation.set(pitch*Math.PI/180,yaw*Math.PI/180,roll*Math.PI/180,'YXZ');
 a.position.set(...c).add(new T.Vector3(x,y,z).multiplyScalar(.001)).sub(new T.Vector3(...c).multiply(a.scale).applyQuaternion(a.quaternion))
}
function adjusted(a,x){
 const node=new T.Group();node.name=x.id;node.add(a);a.name='pieza-'+x.id;
 node.userData.anchor=new T.Box3().setFromObject(a).getCenter(new T.Vector3()).toArray();
 node.userData.fitKey='ajuste10-'+x.id+'-'+(x.sex||'base');
 applyFit(node,loadFit(node.userData.fitKey));return node
}

const chestPrints=new Set(["203000089", "203000080", "203000148", "203037035", "203000013", "203000014", "203000015", "203000020", "203000074", "203000075", "203000076", "203000077", "203000078", "203000079", "203000085", "203000086", "203000087", "203000088", "203000101", "203000103", "203000104", "203000105", "203000106", "203000107", "203000108", "203000109", "203000110", "203000111", "203000112", "203000113", "203000114", "203000115", "203000116", "203000117", "203000118", "203000119", "203000120", "203000121", "203000122", "203000123", "203000124", "203000125", "203000126", "203000140", "203000141", "203000142", "203000143", "203000144", "203000145", "203000146", "203000147", "203000149", "203000175", "203000176", "203000203", "203000205", "203000207", "203000208", "203000227", "203000237", "203000238", "203000250", "203000262", "203000288", "203000289", "203000290", "203000361", "203000362", "203000378", "203000419", "203000427", "203000428", "203000442", "203000475", "203000492", "203000493", "203000494", "203000495", "203000496", "203000497", "203000498", "203000499", "203000500", "203000501", "203000504", "203000558", "203000564", "203000580", "203000591", "203000611"]);
function installPrint(a,x){
 if(!['9999_51','9999_179'].includes(x.spec?.[0]))return;
 const part=a.children[0],original=part.geometry.attributes.uv;
 part.geometry=part.geometry.clone();
 const uv=part.geometry.attributes.uv,storageKey='print24-'+x.id+'-'+x.sex;
 let mode=chestPrints.has(x.id)?'chest':'original';
 try{mode=localStorage.getItem(storageKey)||mode}catch{}
 function project(next){
  mode=next;
  for(let j=0;j<uv.count;j++){
   const u=original.getX(j),v=original.getY(j);
   if(next==='chest'&&v>.208)uv.setXY(j,u+.5,.27+.86*(v-.212));
   else uv.setXY(j,u,v);
  }
  uv.needsUpdate=true;
 }
 project(mode);
 part.switchPrint=()=>{
  project(mode==='chest'?'original':'chest');
  try{localStorage.setItem(storageKey,mode)}catch{}
  draw()
 };
 part.printMode=()=>mode;
}
function fitPanel(){
 const panel=$('fitFields'),id=$('fitItem').value;
 const a=figure.children.find(n=>n.name===id);
 panel.replaceChildren();if(!a)return;
 const k=a.userData.fitKey,v=loadFit(k);
 function update(){
  applyFit(a,v);draw();
  try{localStorage.setItem(k,JSON.stringify(v))}catch{info('Este navegador no permite guardar el ajuste.')}
 }
 a.traverse(m=>{
  if(!m.switchPrint)return;
  const btn=document.createElement('button');
  function label(){btn.textContent=m.printMode()==='chest'?'Restaurar estampado original':'Pasar estampado al pecho'}
  btn.onclick=()=>{m.switchPrint();label()};label();panel.append(btn)
 });
 const sliders=[];
 ['Horizontal','Altura','Profundidad','Giro','Inclinación','Lateral','Escala'].forEach((label,j)=>{
  const line=document.createElement('label'),slider=document.createElement('input'),readout=document.createElement('output');
  slider.type='range';slider.min=j===6?25:j<3?-200:-180;slider.max=j===6?200:j<3?200:180;
  const set=n=>{slider.value=n;v[j]=Number(slider.value);readout.textContent=v[j]+(j===6?'%':j>=3?'°':'')};
  slider.oninput=()=>{set(slider.value);update()};set(v[j]);sliders.push(set);line.append(label,slider,readout);panel.append(line)
 });
 const flip=document.createElement('button'),reset=document.createElement('button');
 flip.textContent='Girar 180°';flip.onclick=()=>{sliders[3](v[3]>0?v[3]-180:v[3]+180);update()};
 reset.textContent='Restaurar pieza';reset.onclick=()=>{
  try{localStorage.removeItem(k)}catch{}
  fitDefaults(k).forEach((n,j)=>sliders[j](n));applyFit(a,v);draw()
 };
 panel.append(flip,reset)
}
$('fitItem').onchange=fitPanel;
function fitDraft(){
 const pieces=figure.children.slice(1).flatMap(node=>{
  const key=node.userData.fitKey;if(!key)return[];
  let raw;try{raw=localStorage.getItem(key)}catch{return[]}
  if(!raw)return[];
  const values=loadFit(key);
  return [{id:node.name,variant:key.split('-').at(-1),key,values}]
 });
 return {schema:1,uid:new URLSearchParams(location.search).get('uid')||'',
  createdAt:new Date().toISOString(),pieces};
}
$('fitDraft').onclick=()=>{
 const draft=fitDraft();
 if(!draft.pieces.length){info('Ajusta una prenda antes de guardar un borrador.');return}
 const json=JSON.stringify(draft,null,2);
 if(window.webkit?.messageHandlers?.fitDraft){window.webkit.messageHandlers.fitDraft.postMessage(json);return}
 const url=URL.createObjectURL(new Blob([json],{type:'application/json'}));
 const link=document.createElement('a');link.href=url;link.download='ajustes-vestuario.json';link.click();
 setTimeout(()=>URL.revokeObjectURL(url),1000)
};

const retired=[];
function releaseRetired(){
 const used=new Set();
 for(const root of [figure,...cache.values()])root?.traverse(o=>{
  if(!o.isMesh)return;
  used.add(o.geometry);
  for(const m of Array.isArray(o.material)?o.material:[o.material])if(m){used.add(m);if(m.map)used.add(m.map)}
 });
 for(let i=retired.length-1;i>=0;i--){
  let held=false;
  retired[i].traverse(o=>{
   if(!o.isMesh)return;
   if(used.has(o.geometry))held=true;
   for(const m of Array.isArray(o.material)?o.material:[o.material])if(m&&used.has(m))held=true
  });
  if(held)continue;
  retired[i].traverse(o=>{
   if(!o.isMesh)return;
   o.geometry.dispose();
   for(const m of Array.isArray(o.material)?o.material:[o.material])if(m){m.map?.dispose();m.dispose()}
  });
  retired.splice(i,1)
 }
}
function applyComparison(){
 if(!figure)return;
 const baseBody=figure.children[0];
 baseBody?.traverse(node=>{
  if(node.isMesh)node.visible=comparisonMode==='base'?node.userData.baseVisible!==false:node.userData.equippedVisible!==false
 });
 for(const piece of figure.children.slice(1))piece.visible=comparisonMode!=='base';
 draw()
}
window.wardrobeViewer={
 setMode(mode){comparisonMode=mode==='base'?'base':'equipped';applyComparison()},
 focus(part){
  const views={all:[[0,.56,2.12],[0,.5,0]],head:[[0,.86,.78],[0,.83,0]],
   torso:[[0,.53,1.05],[0,.55,0]],feet:[[0,.14,.72],[0,.10,0]],
   back:[[0,.56,-2.12],[0,.5,0]]};
  const [position,target]=views[part]||views.all;
  cam.position.set(...position);ctrl.target.set(...target);ctrl.update();draw()
 }
};
const ok=x=>x.key||local.has(x.id);
function info(t){$('msg').textContent=t}
function list(){
 let query=$('q').value.trim().toLowerCase(),s=$('slot').value;
 const filter=$('filter').value;
 const rows=items.filter(x=>(s==='all'||x.s===s)&&(filter==='all'||(filter==='ready'?(query||ok(x)):filter==='loose'?!ok(x)&&!!loose[x.id]:filter==='missing'?!ok(x):filter==='direct'?x.spec?.[3]==='directa':filter==='guess'?x.spec?.[3]==='variante':filter==='generated'?x.spec?.[3]==='generada':x.spec?.[3]==='gris'))&&(!query||[x.id,x.name,...x.refs].join(' ').toLowerCase().includes(query))).sort((a,b)=>Number(!!ok(b))-Number(!!ok(a)));
 $('count').textContent=rows.length+' resultados · '+rows.filter(ok).length+' con modelo';$('list').replaceChildren();
 for(let x of rows.slice(0,limit)){
  let btn=document.createElement('button'),sub=document.createElement('small');btn.textContent=x.name;
  sub.textContent=(/^\d/.test(x.id)?x.id:'Muestra')+' · '+(local.has(x.id)?'GLB local':x.key?desc(x):loose[x.id]?'Solo textura':'Falta GLB')+' · '+slots[x.s];
  btn.append(sub);if(worn[x.s]===x)btn.className='on';
  btn.onclick=()=>{selected=x;$('file').disabled=!!x.key&&x.spec?.[3]!=='generada';$('forget').disabled=!local.has(x.id);
   if(!ok(x)){info('Falta el modelo de '+x.id+' · '+(x.refs.join(' / ')||x.name));for(const [sex,k] of Object.entries(loose[x.id]||{})){
    const link=document.createElement('a');link.textContent='Descargar textura '+sex;link.href='armario/'+k+'.jpg';link.download=x.id+'-'+sex+'.jpg';$('msg').append(document.createElement('br'),link)
   }
   document.querySelector('details').open=true;return}
   equip(x)
  };$('list').append(btn)
 }
 if(rows.length>limit){let b=document.createElement('button');b.textContent='Ver más';b.onclick=()=>{limit+=50;list()};$('list').append(b)}
}
function baseOutfitFor(sex){
 const prefix=sex==='F'?'creator':'basic',w={};
 for(const slot of ['head','hair','top','bottom','shoe'])w[slot]=items.find(item=>item.key===prefix+slot);
 return w
}
function wornSex(w){
 if(w.head?.key?.startsWith('creator'))return 'F';
 if(w.head?.key?.startsWith('basic'))return 'M';
 return Object.values(w).find(item=>item?.sex)?.sex||'M'
}
function equip(x){let w={...worn};
 if(x.sex&&x.sex!==wornSex(w)){
  const compatible=Object.values(w).filter(item=>item?.sex===x.sex);
  w=baseOutfitFor(x.sex);
  for(const item of compatible)w[item.s]=item;
 }
 if(x.paint)w.head=face;
 if(x.s==='head'&&x!==face)delete w.paint;
 if(x.s==='head'&&w.head===x)delete w.paint;
 
 if(x.s==='hair'&& !['creatorhead','basichead','automaximhead'].includes(w.head?.key))delete w.head;
 if(x.s==='head'&&!['creatorhead','basichead','automaximhead'].includes(x.key))delete w.hair;
 if(x.s==='shoe'&&w.bottom?.key==='icebottom')delete w.bottom;
 if(x.key==='icebottom')delete w.shoe;
if(w[x.s]===x)delete w[x.s];else w[x.s]=x;show(w)}
async function parse(buf){
 const v=new DataView(buf);if(v.getUint32(0,true)!==0x46546c67)throw Error('Archivo GLB inválido');
 const j=JSON.parse(new TextDecoder().decode(new Uint8Array(buf,20,v.getUint32(12,true))));
 if([...j.buffers||[],...j.images||[]].some(x=>x.uri)||!j.meshes?.length||j.skins?.length)throw Error('Usa un GLB estático con los recursos integrados');
 const g=(await loader.parseAsync(buf,'')).scene;let count=0;g.traverse(o=>{if(o.isMesh)count++});if(!count)throw Error('Escena vacía');return g
}
async function show(w){
 let token=++seq;$('save').disabled=true;info('Montando…');
 try{
 const g=new T.Group();let b=base.clone();g.add(b);
 b.traverse(o=>{if(o.isMesh){o.userData.baseVisible=o.visible;let s=o.name.replace(/[0-9]/g,'');if(w[s]||(s==='hair'&&(w.head||w.helmet))||(s==='shoe'&&w.bottom?.key==='icebottom'))o.visible=false;o.userData.equippedVisible=o.visible}});
 for(const x of Object.values(w)){
  if(x.paint||(w.helmet&&x.s==='hair'))continue;
  const fromLocal=local.has(x.id)&&x.spec?.[3]==='generada';
  const ck=fromLocal?'local'+x.id:x.spec?x.id+x.sex:x.id;
  if(!cache.has(ck))cache.set(ck,fromLocal?await parse(await storage('get',x.id)):x.spec?await build(x.spec,x.s):x.key?(await loader.loadAsync('parts/'+x.key+'.glb')).scene:await parse(await storage('get',x.id)));
  if(cache.size>40){
    const old=cache.keys().next().value;
    retired.push(cache.get(old));
    cache.delete(old)
  }const a=cache.get(ck).clone();a.name=x.id;installPrint(a,x);
  if(x.s==='shoe'&&w.bottom&&x.spec){
   const legSex=w.bottom.sex||(w.bottom.key?.startsWith('creator')?'F':'M');
   if(legSex!==x.sex){
    const offset=legSex==='M'?.018:-.018;
    a.traverse(m=>{
     if(!m.isMesh)return;
     m.geometry=m.geometry.clone();const v=m.geometry.attributes.position;
     for(let i=0;i<v.count;i++)v.setX(i,v.getX(i)+Math.sign(v.getX(i))*offset);
     v.needsUpdate=true;m.geometry.computeBoundingBox();m.geometry.computeBoundingSphere();m.userData.adjustedLeg=true;
    })
   }
  }
  if(x.s==='bottom'&&w.shoe&&!/swimsuit|bathrobe|summer2021|flipflop|sandals/.test(w.shoe.spec?.[4]||''))a.traverse(m=>{if(m.userData.feet)m.visible=false});
  if(x===face&&w.paint?.paint)await painted(a,w.paint.id);
  if(x.s==='bag'){
   const preview=x.key.startsWith('bag');
   a.rotation.setFromRotationMatrix(new T.Matrix4().set(...(preview?[1,0,0,0,0,0,-1,0,0,1,0,0,0,0,0,1]:[0,1,0,0,0,0,-1,0,-1,0,0,0,0,0,0,1])));
   a.updateMatrixWorld(true);const bounds=new T.Box3().setFromObject(a),c=bounds.getCenter(new T.Vector3()),size=bounds.getSize(new T.Vector3());
   const scale=(preview?.205+.02*Number(x.key.at(-1)):.245)/size.y;
   a.scale.setScalar(scale);a.position.set(-c.x*scale,.701-c.y*scale,-.046-bounds.max.z*scale)
  }
  if(x.id==='204000136'){
   const leg=await build(catalog['204000002'][x.sex],'bottom');
   const calves=leg.children[1];if(calves)a.add(calves)
  }
  g.add(adjusted(a,x))
 }
 if(token!==seq)return;
 $('piece').replaceChildren(new Option('Conjunto completo',''));
 for(let a of g.children.slice(1))$('piece').add(new Option(items.find(x=>x.id===a.name)?.name||a.name,a.name));
 if(figure){figure.traverse(m=>{if(m.userData.adjustedLeg)m.geometry.dispose();if(m.isMesh&&m.material.map?.isCanvasTexture){m.material.map.dispose();m.material.dispose()}});scene.remove(figure)}figure=g;scene.add(g);worn=w;
 releaseRetired();
 const last=$('fitItem').value;
 $('fitItem').replaceChildren(...Array.from($('piece').options).slice(1).map(o=>new Option(o.text,o.value)));
 const target=selected&&g.children.some(c=>c.name===selected.id)?selected.id:last;
 if(target&&g.children.some(c=>c.name===target))$('fitItem').value=target;
 fitPanel();applyComparison();list();info('Pulsa de nuevo una pieza para quitarla.');
 $('wear').textContent=Object.values(w).filter(x=>!(w.helmet&&x.s==='hair')).map(x=>x.name+(x.spec?" ("+desc(x)+")":"")).join(' • ')||'Maxim · Base sin texturas';return true
 }catch(e){info('No se pudo montar la pieza. '+e.message);return false}finally{if(token===seq)$('save').disabled=!figure}
}
$('file').onchange=async e=>{const x=selected,f=e.target.files[0];if(!x||!f)return;e.target.value='';
 try{const buf=await f.arrayBuffer(),obj=await parse(buf);await storage('put',buf,x.id);cache.set(x.spec?.[3]==='generada'?'local'+x.id:x.id,obj);local.set(x.id,true);$('forget').disabled=false;await show({...worn,[x.s]:x})}catch(err){info(err.message)}};
$('forget').onclick=async()=>{let x=selected;await storage('delete',x.id);local.delete(x.id);cache.delete('local'+x.id);cache.delete(x.id);$('forget').disabled=true;if(worn[x.s]===x)show({...worn});else list()};
for(let id of ['filter','slot','q'])$(id).oninput=()=>{limit=50;$('list').scrollTop=0;list()};
$('batch').onchange=async e=>{
 let added=0,skipped=0,failed=0;
 const files=Array.from(e.target.files);e.target.disabled=true;
 for(const f of files){
  const x=items.find(v=>v.id===f.name.replace(/\.glb$/i,''));
  if(!x||(ok(x)&&x.spec?.[3]!=='generada')){skipped++;continue}
  try{const buf=await f.arrayBuffer(),model=await parse(buf);await storage('put',buf,x.id);local.set(x.id,true);added++;
   model.traverse(o=>{if(o.isMesh){o.geometry.dispose();o.material.map?.dispose();o.material.dispose()}})
  }catch{failed++}
 }
 e.target.disabled=false;e.target.value='';list();info(added+' añadidos · '+skipped+' omitidos · '+failed+' fallidos')
};
function preset(k){let w={};for(let x of items)if(x.key?.startsWith(k))w[x.s]=x;return show(w)}
$('reset').onclick=()=>show({});$('king').onclick=()=>preset('monkeygod');$('ice').onclick=()=>preset('ice');
$('save').onclick=async()=>{try{const data=await new GLTFExporter().parseAsync($('piece').value?figure.children.find(o=>o.name===$('piece').value):figure,{binary:true,onlyVisible:true});let a=document.createElement('a');a.href=URL.createObjectURL(new Blob([data],{type:'model/gltf-binary'}));a.download=($('piece').value||'Conjunto')+'.glb';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),30000)}catch(e){info(e.message)}};
for(const k of ['creator','basic','bro'])$(k).onclick=()=>preset(k);
$('sideCam').onclick=()=>{ctrl.target.set(0,.5,0);cam.position.set(2.12,.56,0);ctrl.update()};
$('feetCam').onclick=()=>{ctrl.target.set(0,.08,0);cam.position.set(.65,.14,.1);ctrl.update()};
$('back').onclick=()=>{ctrl.target.set(0,.5,0);cam.position.set(0,.56,-2.12);ctrl.update()};$('front').onclick=()=>{ctrl.target.set(0,.5,0);cam.position.set(0,.56,2.12);ctrl.update()};await profile()
