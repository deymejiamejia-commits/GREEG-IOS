# Consulta UID — proveedores y diagnóstico de Free Fire (noviembre 2026)

## Corrección del error HTTP 404 y success=false

Los diagnósticos indicaron HTTP 404 de FWX/HostFreeFire y HTTP 200 con success=false de FreeFireAPIs para un UID concreto. **No se ha verificado en vivo que el UID se resuelva correctamente**: una respuesta 404 puede significar jugador no encontrado en esa región o ruta inexistente. Por eso se inspecciona el cuerpo JSON antes de clasificar el error. No se cambian rutas documentadas por nombres inventados.

### Proveedores, rutas y parámetros

| Proveedor | URL | Parámetros de consulta |
| --- | --- | --- |
| FreeFireAPIs | https://freefireapis.lat/GetPlayer | uid, region (SAC, BR, NA, US...), formatar=false, images=false, forceRefresh=true/false |
| PerfilPublico (alternativo nuevo) | https://freefireinfo-zy9l.onrender.com/api/v1/player-profile | uid, server (US/BR/IND etc.), need_gallery_info=false |
| FWX | https://freefirefwx-beta.squareweb.app/api/info_player | uid, region=latam o region=sac para LATAM, clothes=false |
| HostFreeFire, degradado | https://hostfreefire-api.squareweb.app/api/info_player | uid, region=sac/br/us..., clothes=false |
| HostFreeFire-cache, último recurso | https://hostfreefire-api.squareweb.app/api/info_player_cached | uid, region, clothes=false, refresh=true/false |

**Fuentes consultadas:**
- https://github.com/HubsGGx/FreeFire-Apis — README, GET /GetPlayer e inventario en result.inventory.clothes.
- https://github.com/Biel-x/Free-Fire-Apis — README, GET /api/info_player; las regiones br, sac, us, na y latam están documentadas. HTTP 404 puede ser player_not_found.
- https://github.com/PRINCE-LKTEAM/Free-Fire-API — README, GET /api/v1/player-profile con los campos basicinfo, profileinfo y parámetro server.
- https://github.com/Biel-x/Free-Fire-Info-Apis — rutas HostFreeFire documentadas, sin garantías de que continúen disponibles.

### Prioridad y cortes de fallo

Las solicitudes de perfil se hacen por lotes concurrentes de hasta seis. Se priorizan FreeFireAPIs y PerfilPublico, luego FWX; HostFreeFire se prueba solo al final para no bloquear ante los 404 previamente observados. Las variantes LAT/LATAM se normalizan a SAC para FreeFireAPIs; FWX prueba explícitamente latam y sac cuando corresponde, y PerfilPublico usa US para el grupo SAC/NA de acuerdo con sus códigos de servidor documentados. Si ningún servicio reconoce la región, se prueban BR, US, NA, SG, IND, EU, ID, VN. La detección de región utiliza endpoints ya incluidos en el proyecto.

El error HTTP incluye, cuando existen, los campos error, message, solution, detail y type. Ejemplos:
- HTTP 200 success=false; error=PLAYER_NOT_FOUND; message=... — la API respondió, pero no entregó perfil/ropa.
- HTTP 404; error=player_not_found — ruta existente; el UID no apareció en esa consulta.
- HTTP 404 con HTML o detalle genérico Not Found — posiblemente ruta inexistente; se deja de consultar esa ruta hasta reiniciar la app.
- Timeout/errores de conectividad — se pasa al siguiente proveedor, mostrando nombre y región.

La respuesta debe incluir un accountId que **coincida con el UID solicitado**. Se admiten FreeFireAPIs result.basicInfo.accountId e inventario result.inventory.clothes, FWX basicInfo y profileInfo.clothes.ids, y el fallback con basicinfo.accountid y profileinfo.clothes en minúsculas. No se inventan IDs cuando faltan. El visor de Alok sigue fijo, sin controles táctiles, y sin mallas demo ni cuadrícula inferior.

## Prueba y compilación

Los cambios están en el SwiftUI principal de cada rama y el script scripts/validate_outfit_catalog.py (ejecutado en Codemagic) verifica que la petición y el parser mantengan los contratos nuevos. El proyecto Xcode no necesita incorporar recursos adicionales.

Compilar en Codemagic y consultar el UID en el iPhone. Si FreeFireAPIs vuelve a devolver success=false, la pantalla debe incluir los códigos y explicaciones aportadas por el servidor. Esas respuestas nuevas son las que permitirán distinguir UID/región incorrectos, indisponibilidad o un fallo de autenticación en el proveedor.

**No se ha ejecutado aún un build Xcode/Codemagic del último commit ni se ha confirmado una respuesta HTTP real para este UID desde esta sesión.** Las verificaciones estáticas y una prueba aislada de concurrencia Swift no sustituyen la compilación iOS completa.
