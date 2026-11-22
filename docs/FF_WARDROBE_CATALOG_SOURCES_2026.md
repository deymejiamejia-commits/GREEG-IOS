# Catálogos comprobados para la vestimenta de VM EXTERNAL (2026-11-21)

## 1) Catálogo local prioritario: Duenss/clothers

- https://github.com/Duenss/clothers
- 17.624 items de ROPA, 17.541 imágenes de ropa, y 34.210 artículos en total.
- Estructura:
  - ROPA/TXT/_TODOS.txt (tabla TSV: ITEM_ID, ICON_ID, NOMBRE, TIPO,
    RAREZA, TAG, IMAGEN, DESCRIPCION; 2.331.789 bytes)
  - ROPA/TXT/{ITEM_ID}.txt
  - ROPA/imagenes/{ITEM_ID}.png
- Ejemplos verificables:
  - 203000000: Default, tipo Top
  - 204000103: Angelic pants, tipo Bottom
  - 205000001: Casual (Black), tipo Shoe
- El árbol completo tiene 68.406 archivos: TXT/PNG y README.
  No tiene archivos OBJ/GLB/FBX/USD de prendas.
- El repositorio no publica licencia reconocida en metadatos. Verificar
  permiso para copiar/redistribuir la base y los iconos en una IPA.

## 2) Catálogo optimizado: AfnanTawsif/ff-catalog

- https://github.com/AfnanTawsif/ff-catalog
- Base comprimida: item-data.msgpack.gz (589.674 bytes).
- Aproximadamente 34.175 items registrados en versión 2026-09-14;
  34.178 imágenes WebP en carpeta Item-icons.
- Convención iconos: Item-icons/{ITEM_ID}.webp, CDN publicitado:
  https://cdn.jsdelivr.net/gh/AfnanTawsif/ff-catalog@main/Item-icons/{ITEM_ID}.webp
- Es una opción para catálogo descargable/cacheado por ID.
- El código del proyecto está bajo GPL-3.0. Los activos del juego
  pueden conservar derechos de Garena. No copiar el código GPL
  al producto sin analizar obligaciones de licencia.

## 3) JSON sencillo: 0xMe/ItemID2

- https://github.com/0xMe/ItemID2
- assets/itemData.json (12.648.834 bytes); assets/cdn.json;
  referencias para iconos y metadatos; catálogo sin mallas 3D.
- Útil para búsquedas e identificar el tipo de prenda.

## 4) Modelos base reales 3D: iamdinhduchuy/3d-free-fire

- https://github.com/iamdinhduchuy/3d-free-fire
- 148 GLB de 74 personajes predeterminados (Lobby / InGame),
  con rigs y texturas; NO contiene un GLB por cada ID de ropa.
- Alok/Alok_Default_Lobby.glb: 1.798.008 bytes.
- Los personajes y texturas son obras cuya propiedad sigue en Garena.

## 5) Ejemplo de arquitectura modular con mallas (NO ropa Free Fire)

- https://github.com/LuanDucate/Ducz.CharacterCreator
- Implementa mezcla de piezas de 21 atuendos de Quaternius,
  esqueleto compartido, exportación GLB. Código de referencia:
  src/catalog.js, src/character.js.
- Las prendas de esta app NO corresponden a IDs de Free Fire.

## 6) Modelos de conjuntos sueltos para inspección manual

- https://sketchfab.com/01ayushranjan/3d-models/free-fire-all-jerseys-and-angelic-pant-4d0362ca2400415da21e34705b9ee47a
- https://sketchfab.com/DomineSama/collections/free-fire-game-free-dl-8bb04ae63c7b45aa81e1f76d88b19398
- Son conjuntos/modelos sueltos, NO un catálogo de mallas
  versionadas con relación garantizada ID -> pieza del atuendo.
- Verificar licencia y permiso sobre el contenido original.

## Integración recomendada y límites

A. Conservar la lista por UID de las prendas equipadas que devuelve
   el proveedor.
B. Resolver tipo/nombre/icono por ID mediante un catálogo local
   versionado (Duenss o un catálogo cuyo uso esté autorizado).
C. Para 3D exacto, exigir por cada ID una malla con materiales,
   rig compatible y procedencia/licencia. Mantener un manifest:
   itemID -> slot, authorizedGLB, sha256, compatibleRig, version.
D. Equipar solo las mallas verificadas; el visor no debe afirmar
   que una foto o icono es una prenda 3D real.
E. Cachear metadatos y recursos con actualizaciones independientes
   de la IPA, respetando licencias.
F. Probar en iPhone antes de fusionar nueva funcionalidad.

Conclusión comprobada: encontramos catálogos extensos con IDs y fotos,
y modelos 3D de personajes, pero no una colección pública completa
de mallas 3D de todas las prendas con mapeo por ID y derechos de distribución.
