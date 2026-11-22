# Visor Alok fijo + UID real (3105 / 3106)

## Estado actualizado

- Se mantiene la interfaz existente, el control de UID, CONSULTAR ID, acceso/keys, Alok OBJ y el pedestal giratorio.
- El SCNView no permite movimientos: allowsCameraControl = false e isUserInteractionEnabled = false. Cámara y pivote fijos.
- Alok y la base giran juntos en Y mediante SCNAction.rotateBy y repeatForever, velocidad uniforme, solo cuando la aplicación está activa y no se ha solicitado Reducir movimiento.
- No existe el botón PROBAR ROPA 3D DEMO, ni el mensaje DEMO LOCAL, ni la cuadrícula inferior ROPA EQUIPADA, ni la fábrica de figuras geométricas falsas.
- Los IDs obtenidos de la API se validan contra el UID consultado y pueden mantenerse como información de perfil. No se fabrica ropa 3D.

## URLs existentes y prioridad

La solicitud recibida contenía un marcador de posición, no URLs nuevas. Se usan los proveedores presentes en el proyecto; su orden se fundamenta en documentación, no en pruebas en vivo.

1. FWX: https://freefirefwx-beta.squareweb.app/api/info_player (uid, region, clothes=false).
2. HostFreeFire: https://hostfreefire-api.squareweb.app/api/info_player (uid, region, clothes=false).
3. FreeFireAPIs: https://freefireapis.lat/GetPlayer (uid, region, images=false).
4. Último recurso: https://hostfreefire-api.squareweb.app/api/info_player_cached.

Detección automática de región desde /api/region?id=UID y /api/nick?id=UID. LAT/LATAM se normaliza como SAC, con el alias latam para FWX. Luego se prueban otras regiones compatibles (BR, NA, US, SG, IND, EU, VN, ID). Hay lotes de hasta seis consultas en paralelo y un timeout de 4 s por petición de perfil; las solicitudes de región tienen timeout de 3,5 s. Se cancela el lote cuando llega un perfil con IDs de ropa verificados.

Se analizan clothes, outfit, equippedItems, equipedItems, avatar, inventory, profileInfo, equipment y slots, además de arrays de IDs y objetos con itemId/id. Se comprueba que el accountId corresponda EXACTAMENTE al UID solicitado. No se aceptan perfiles ajenos, respuestas sin datos o IDs inventados.

Al fallar los proveedores, la app informa qué proveedor y región devolvieron HTTP 400/404/500, timeout, JSON inválido, UID distinto o HTTP 200 sin IDs. Si existen IDs anteriores para el mismo UID, se identifican como datos guardados.

## Sobre la ropa exacta en SceneKit

Un UID no incluye geometría 3D. Algunos proveedores publican imágenes 2D del outfit, pero una imagen no sustituye mallas, materiales, esqueleto ni skinning de Alok. Por eso se eliminó la representación sintética y se conserva Alok original sin prendas falsificadas. Mostrar ropa 3D exacta requiere mallas compatibles y con uso autorizado; esta parte NO está implementada solo a partir de UID.

## Archivos

- 3105: ThreeOneOSFive/DRTExternalUI.swift, ThreeOneOSFive/VMOutfit3DSystem.swift, ThreeOneOSFive/AlokModel/catalogo_ropa.json
- 3106: ThreeOneOSSix/ContentView.swift, ThreeOneOSSix/VMOutfit3DSystem.swift, ThreeOneOSSix/AlokModel/catalogo_ropa.json
- Ambas ramas: scripts/validate_outfit_catalog.py y codemagic.yaml

AlokModel sigue como folder reference en Copy Bundle Resources y VMOutfit3DSystem.swift sigue en Compile Sources.

## Cómo probar

1. Compilar la rama 3105/main o 3106/feature/x-terminio-ui con Codemagic y verificar xcodebuild SUCCESS (preflight de Python NO sustituye compilación real).
2. Instalar en iPhone; comprobar que ni arrastrar ni tocar mueven Alok, el pedestal o la cámara, pero sigue el giro 360° sobre Y.
3. Consultar un UID real con CONSULTAR ID. El mensaje debe mostrar datos de la cuenta realmente consultada, o un error específico con proveedor/HTTP.
4. Si el UID real tiene ropa y la API entrega IDs, se guardan los IDs verificables. Cambiar ropa en Free Fire y volver a la app fuerza la actualización del perfil sin esperar 60 segundos.
5. La ausencia de ropa en el modelo 3D no indica un error de consulta: sin geometría 3D compatible no es posible representar exactamente las prendas.

Nota: Se hizo una revisión estática del código y los recursos. Todavía no se dispone de una compilación de Xcode/Codemagic ni de un test HTTP en vivo confirmado para los commits nuevos.
