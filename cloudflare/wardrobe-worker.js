// Public 3D catalog proxy. A reviewed catalog commit on this branch becomes
// visible without rebuilding the iOS app. Cache briefly to bound GitHub traffic.
const catalog = 'https://raw.githubusercontent.com/deymejiamejia-commits/GREEG-IOS/refs/heads/codex/wardrobe-site/avatar-lab/';
const files = new Set([
  'probador.html', 'vestir.js', 'Maxim-base.glb', 'ajustes.json',
  'aproximadas.json', 'mapa.json', 'otras.json', 'piel.json',
  'pintura.json', 'ready.json', 'ropa.json', 'texturas.json',
  'catalog-status.json', 'catalog-status-v2.json', 'complete-ids-v1.json',
  'revisados.json'
]);

export default {
  async fetch(request) {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return new Response('Método no permitido', { status: 405 });
    }
    const url = new URL(request.url);
    let path;
    try { path = decodeURIComponent(url.pathname).replace(/^\/+/, '') || 'probador.html'; }
    catch { return new Response('Ruta inválida', { status: 400 }); }
    if (!files.has(path) &&
        !/^lib\/[A-Za-z0-9._-]+\.js$/.test(path) &&
        !/^parts\/[0-9]{9}\.glb$/.test(path) &&
        !/^armario\/[A-Za-z0-9._-]+\.(bin|jpg|png)$/.test(path)) {
      return new Response('No encontrado', { status: 404 });
    }
    const ttl = path === 'vestir.js' || path.startsWith('catalog-status') ||
      path === 'complete-ids-v1.json' || path === 'revisados.json' ? 30 : 300;
    const sourceURL = path === 'vestir.js'
      ? 'https://raw.githubusercontent.com/deymejiamejia-commits/GREEG-IOS/5c30f701/avatar-lab/vestir.js'
      : catalog + path;
    const upstream = await fetch(sourceURL, {
      cf: { cacheEverything: true, cacheTtl: ttl }
    });
    if (!upstream.ok) return new Response('Recurso no disponible', { status: upstream.status });
    const headers = new Headers();
    headers.set('Content-Type', path.endsWith('.html') ? 'text/html; charset=utf-8' :
      path.endsWith('.js') ? 'text/javascript; charset=utf-8' :
      path.endsWith('.json') ? 'application/json; charset=utf-8' :
      path.endsWith('.glb') ? 'model/gltf-binary' :
      path.endsWith('.png') ? 'image/png' :
      path.endsWith('.jpg') ? 'image/jpeg' : 'application/octet-stream');
    headers.set('Cache-Control', `public, max-age=${ttl}`);
    headers.set('Access-Control-Allow-Origin', '*');
    headers.set('X-Content-Type-Options', 'nosniff');
    return new Response(request.method === 'HEAD' ? null : upstream.body,
      { status: upstream.status, headers });
  }
};
