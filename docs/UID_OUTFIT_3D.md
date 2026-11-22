# Perfil y ropa por UID — proveedores principales (22/11/2026)

## Prioridad de consulta

Las consultas por UID ahora usan tres proveedores principales, con failover por respuesta vacía, error HTTP, JSON inválido o timeout:

1. **Paulafredo:** GET https://glob-info2.vercel.app/info?uid=UID — región automática (no usa parámetro regional). JSON: basicInfo.accountId y profileInfo.clothes.
2. **PRINCE-LKTEAM:** GET https://freefireinfo-zy9l.onrender.com/api/v1/player-profile?uid=UID&server=REGION&need_gallery_info=false. JSON: basicinfo.accountid / profileinfo.clothes; también admite data anidada.
3. **0xMe:** GET https://freefire-api-six.vercel.app/get_player_personal_show?server=region_en_minusculas&uid=UID&need_gallery_info=false. JSON del perfil, incluidos profileinfo/clothes cuando están presentes.

**Timeout:** cada consulta de perfil tiene 8 segundos. Las solicitudes se ejecutan en lotes de hasta seis simultáneas; si una entrega IDs de ropa verificables, se cancelan las restantes.

**Regiones:** la región seleccionada en el menú se intenta primero. Se consideran SAC/LAT, BR, US, NA, IND, SG, BD, ID, EU, VN y otras compatibles. Los proveedores PRINCE y 0xMe documentan códigos como US, BR, IND, SG; SAC/NA se traducen al alias US, sin afirmar que la cuenta pertenezca a esa región. Se evita repetir la misma consulta duplicada.

**Respaldo:** NFToken automático/manual, FreeFF y FreeFireAPIs quedan como alternativas posteriores. FWX y HostFreeFire no se consultan en el recorrido normal, porque devolvían HTTP 404 repetidamente.

## Extracción y validación

El parser admite basicInfo/basicinfo/basic_info, profileInfo/profileinfo/profile_info, data/result, inventory.clothes, clothes, outfit, equipedItems/equippedItems, avatar y objetos por ranura. Los IDs de prendas deben ser numéricos con 5-15 dígitos y estar presentes en campos de vestuario; no se confunden equipedSkills, datos del gremio ni imágenes con prendas.

Para Paulafredo, PRINCE y 0xMe se exige que la respuesta incluya un UID de cuenta explícito igual al solicitado. Si falta o es diferente, se descarta sin mostrar ropa de otra persona. NFToken conserva su manejo específico, documentado previamente. Los IDs reconocidos por el catálogo local se asignan a la ranura exacta por metadatos, **sin inferir categorías por el prefijo ni inventar geometría**.

En caso de error la UI muestra un mensaje corto, el selector de región, botón REINTENTAR y diagnóstico técnico expandible. Los datos guardados no se atribuyen a un UID distinto.

## Visor 3D

Sin cambios: Alok y la base comparten pivote fijo y giran 360° automáticamente sobre Y. allowsCameraControl=false e isUserInteractionEnabled=false impiden manipular cámara/base/personaje. No se restauran demos ni bloques geométricos. La obtención de IDs reales no incluye las mallas 3D originales del juego.

## Comprobación

1. Compilar `3105` desde `main` y `3106` desde `feature/x-terminio-ui` en Codemagic.
2. Ejecutar el preflight de `scripts/validate_outfit_catalog.py` (ya incluido en codemagic.yaml) y comprobar la salida de xcodebuild.
3. En la IPA consultar el UID `2033719139`: primero REGIÓN AUTO, después BR / US / IND si la fuente no entrega datos. Abrir VER DETALLES DE LOS SERVICIOS para ver errores HTTP sin listas largas.
4. Si todos los proveedores fallan, la app mostrará el problema sin inventar IDs. La disponibilidad externa no está garantizada.

**Estado:** cambios subidos a GitHub y verificaciones estáticas. No se ha ejecutado aquí un build macOS/Xcode ni se ha confirmado una respuesta HTTP válida para este UID.

## Documentación de proveedores

- https://github.com/paulafredo/free-fire-info-api
- https://github.com/PRINCE-LKTEAM/Free-Fire-API
- https://github.com/0xMe/FreeFire-Api
