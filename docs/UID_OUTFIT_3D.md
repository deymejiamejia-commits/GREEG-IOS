# UID / Ropa equipada — 22 noviembre 2026

## ACCOUNTS_EMPTY y HTTP 404

El error ACCOUNTS_EMPTY de FreeFireAPIs indica que el proveedor no tiene cuentas disponibles en la región consultada. No prueba que el UID sea inválido y no puede solucionarse siempre desde la IPA. La app deja de consultar durante 90 segundos esa pareja de proveedor y región, pero sigue probando otros proveedores y regiones. El selector manual permite volver a consultar.

Los 404 de FWX/HostFreeFire se diferencian entre player_not_found y ruta genérica inexistente. Un 404 HTML, código genérico o cuerpo JSON vacío desactiva esa ruta durante la ejecución; player_not_found no la desactiva. Las rutas que dieron 404 se relegan al final.

## Endpoints activos en orden de prioridad

La compatibilidad se deduce de documentación pública; no existe prueba HTTP en vivo para el UID indicado.

1. NFToken AUTO: https://api2.nftoken.info/player-info?uid=UID — sin clave, devuelve AccountInfo y AccountProfileInfo.EquippedOutfit.
2. NFToken manual: https://api2.nftoken.info/get?uid=UID&region=REGION — admite SAC y EUROPE.
3. FreeFF: https://free-ff-api-src-5plp.onrender.com/api/v1/account?uid=UID&region=REGION — basicInfo y profileInfo.clothes.
4. FreeFireAPIs: https://freefireapis.lat/GetPlayer — uid, region, formatar=false, images=false, forceRefresh.
5. PerfilPublico: https://freefireinfo-zy9l.onrender.com/api/v1/player-profile — uid, server, need_gallery_info=false.
6. FWX: https://freefirefwx-beta.squareweb.app/api/info_player — uid, region (latam, sac, br...), clothes=false.
7. HostFreeFire y HostFreeFire-cache: https://hostfreefire-api.squareweb.app/api/info_player y /api/info_player_cached — últimos respaldos.

Las llamadas se agrupan en hasta 6 tareas concurrentes. Se cancela el resto cuando hay ropa equipada. La región manual tiene prioridad; modo AUTO combina región guardada, detección y alternativas.

Regiones candidatas: LAT/LATAM=SAC, BR, US, NA, IND, SG, BD, ID, EU, VN, TH, ME, PK, RU, CIS, TW. El código evalúa las siete primeras según la preferencia y omite proveedores sin soporte para una región determinada. NFToken convierte EU en EUROPE.

## Qué ID de prenda se extrae

- NFToken: AccountProfileInfo.EquippedOutfit, nunca EquippedSkills.
- FreeFF: basicInfo.accountId y profileInfo.clothes.
- FreeFireAPIs: result.basicInfo.accountId y result.inventory.clothes.
- Otros: clothes, outfit, equippedItems/equipedItems, avatar, slots y equipment.

Los IDs deben ser numéricos. Si la respuesta entrega un ID de cuenta explícito distinto, siempre se descarta. El ejemplo de NFToken no incluye ID de cuenta: solo para ese proveedor, si no hay ID explícito, se acepta la lista devuelta por el endpoint HTTPS solicitado para ese UID si contiene AccountInfo y AccountProfileInfo.EquippedOutfit. Esto no es una verificación independiente del UID del contenido.

## Experiencia de error

La interfaz conserva el visor de Alok y añade selector REGIÓN AUTO / LAT / SAC / BR / US / NA / IND / SG / BD / ID / EU / VN, botón REINTENTAR, y VER DETALLES DE LOS SERVICIOS desplegable. Un error ACCOUNTS_EMPTY genera texto corto de falta de disponibilidad y sugerencia de otra región. Otros errores/404 muestran un aviso corto. Los detalles técnicos se pueden expandir. Un perfil en caché solo puede pertenecer al mismo UID y se marca como anterior, nunca como recién obtenido.

El SCNView conserva cámara y plataforma fijas; únicamente giran el Alok y la base sobre Y. Sin modo demo, sin bloques inventados ni cuadrícula de íconos.

## Validación y límites

El script scripts/validate_outfit_catalog.py revisa rutas, caché de stock, parser y control de reintento; sigue integrado en Codemagic antes de xcodebuild. No hay una compilación Xcode/Codemagic verificada para estos commits, ni una prueba HTTP en vivo del UID 2033719139. Si todas las APIs públicas fallan o carecen de cuentas, ninguna modificación local puede garantizar datos reales.

Documentación:
- https://github.com/ravi252/Freefireapi
- https://github.com/jinix6/free-ff-api
- https://github.com/HubsGGx/FreeFire-Apis
- https://github.com/Biel-x/Free-Fire-Apis
- https://github.com/PRINCE-LKTEAM/Free-Fire-API
