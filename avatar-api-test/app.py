import os,json,re,urllib.request,urllib.parse,urllib.error
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer

from pathlib import Path
from functools import lru_cache
ROOT=Path(os.environ.get('AVATAR_ASSET_ROOT','/var/data/avatar3d'))
@lru_cache(maxsize=1)
def catalog():
 names=json.loads((ROOT/'nombres (2).json').read_text())
 report=json.loads((ROOT/'reporte_catalogo_3d.json').read_text())
 meshes=[m['name'] for b in report['bundles'] for m in b['meshes']]
 return names,meshes,report
def resolve(items):
 names,meshes,_=catalog()
 result=[]
 for item in items or []:
  item=str(item)
  name=names.get(item)
  tokens=[t for t in re.findall(r'[a-z0-9]+',(name or '').lower()) if len(t)>3 and t not in ('male','female','shoes','preset')]
  candidates=sorted(set(m for m in meshes if any(t in m.lower() for t in tokens)))[:12]
  result.append({'id':item,'name':name,'status':'unverified','candidates':candidates})
 return result

PAGE="""<!doctype html><html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Avatar API Lab</title><script type="module" src="https://ajax.googleapis.com/ajax/libs/model-viewer/4.0.0/model-viewer.min.js"></script><style>body{background:#0b100e;color:#eee;font:16px system-ui;max-width:960px;margin:40px auto;padding:16px}input,button{background:#17271e;color:white;border:1px solid #42634c;padding:12px;border-radius:8px;margin:4px}button{background:#17643c;cursor:pointer}model-viewer{width:100%;height:420px;background:#142019;border-radius:12px}pre{white-space:pre-wrap;overflow-wrap:anywhere}</style><h1>Avatar API Lab</h1><p>Consulta real de prendas. El GLB local es una referencia, no el resultado de la consulta.</p><input id="uid" value="2723703142" placeholder="UID"><input id="region" value="br" placeholder="Región"><input id="key" type="password" placeholder="API key"><button id="go">Consultar ropa equipada</button><p id="status"></p><pre id="result"></pre><input id="file" type="file" accept=".glb"><model-viewer id="viewer" camera-controls auto-rotate></model-viewer><script>const el=id=>document.getElementById(id);let url;el('file').onchange=()=>{if(url)URL.revokeObjectURL(url);if(el('file').files[0])el('viewer').src=url=URL.createObjectURL(el('file').files[0])};el('go').onclick=async()=>{el('go').disabled=true;el('status').textContent='Consultando API real...';el('result').textContent='';try{const r=await fetch('/lookup',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({uid:el('uid').value,region:el('region').value,key:el('key').value})});const d=await r.json();el('result').textContent=JSON.stringify(d,null,2);el('status').textContent=r.ok?'Consulta recibida. Candidatos del catálogo disponibles; correspondencias pendientes de verificar.':'Consulta rechazada';}catch(e){el('status').textContent='Error de conexión';}finally{el('go').disabled=false}};</script></html>"""
class Handler(BaseHTTPRequestHandler):
 def send(self,status,data,typ='application/json'):
  b=(json.dumps(data,ensure_ascii=False) if typ=='application/json' else data).encode()
  self.send_response(status);self.send_header('Content-Type',typ+'; charset=utf-8');self.send_header('Cache-Control','no-store');self.send_header('Content-Length',str(len(b)));self.end_headers();self.wfile.write(b)
 def do_GET(self):
  if self.path=='/health': self.send(200,{'ok':True})
  elif self.path=='/catalog-status':
   try:
    names,meshes,report=catalog()
    self.send(200,{'items':len(names),'meshRecords':len(meshes),'basePresent':(ROOT/'Golden_Sakura_rig_con_animaciones_prueba.glb').is_file(),'packagesWithErrors':report['packages_with_errors']})
   except (OSError,ValueError,KeyError):self.send(503,{'error':'Catalog unavailable'})
  elif self.path=='/': self.send(200,PAGE,'text/html')
  else:self.send(404,{'error':'Not found'})
 def do_POST(self):
  if self.path!='/lookup':return self.send(404,{'error':'Not found'})
  try:
   n=int(self.headers.get('Content-Length','0'))
   if not 0<n<=8192:return self.send(400,{'error':'Invalid request'})
   d=json.loads(self.rfile.read(n));uid=str(d.get('uid',''));region=str(d.get('region','')).lower();key=str(d.get('key','')).strip()
   if not re.fullmatch(r'[0-9]{5,15}',uid) or not re.fullmatch(r'[a-z]{2,8}',region) or not key or len(key)>2048:return self.send(400,{'error':'UID, región o API key inválidos'})
   q=urllib.request.Request('https://developers.freefirecommunity.com/api/v1/info?'+urllib.parse.urlencode({'uid':uid,'region':region}),headers={'x-api-key':key,'User-Agent':'AvatarOutfitLab/1.0','Accept':'application/json'})
   class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*a,**kw):return None
   with urllib.request.build_opener(NoRedirect()).open(q,timeout=20) as f: data=json.loads(f.read(4000000))
   p=data.get('profileInfo') or {};b=data.get('basicInfo') or {}
   self.send(200,{'uid':uid,'region':region,'nickname':b.get('nickname'),'avatarId':p.get('avatarId'),'clothes':p.get('clothes'),'profileInfo':p,'outfitResolution':resolve(p.get('clothes')),'modelStatus':'mapping_unverified'})
  except urllib.error.HTTPError as e:self.send(502,{'error':'Proveedor respondió HTTP '+str(e.code)})
  except Exception:self.send(502,{'error':'Consulta no completada'})
if __name__=='__main__':ThreadingHTTPServer(('0.0.0.0',int(os.environ.get('PORT','10000'))),Handler).serve_forever()
