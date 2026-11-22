# VM EXTERNAL — Investigación del vestuario 3D por UID

Fecha: 2026-11-21
Estado: FUENTES INVESTIGADAS; no existe implementación de vestuario fiel verificada.

## 1. Cómo funciona dentro de Free Fire
Los IDs son claves para buscar objetos visuales; NO contienen geometría.
Garena documenta GetOutfit, SetOutfit, SetBundle y CheckWardrobeResourceDownloadStatus
en su motor Craftland, pero estas funciones no son una API pública de Swift.
Fuentes:
https://ffcraftland.garena.com/en/docs/api-17-512
https://ffcraftland.garena.com/en/docs/api-17-513
https://ffcraftland.garena.com/en/docs/api-17-574
https://ffcraftland.garena.com/en/docs/api-17-8066

## 2. Recursos encontrados y verificados documentalmente
- Base Alok con rig: https://github.com/iamdinhduchuy/3d-free-fire
  Alok/Alok_Default_Lobby.glb (1,798,008 bytes), hasSkins=true,
  13,518 vértices y 11,340 triángulos, validación glTF sin errores;
  74 personajes base / 148 GLB. Este repositorio NO contiene todas
  las ropas exactas por ID. Materiales y personajes pertenecen a Garena.
- Catálogo de prendas y fotografías, NO geometría:
  https://github.com/Duenss/clothers (17,624 prendas, 17,541 iconos).
- Otro catálogo de nombres y PNGs:
  https://github.com/AfnanTawsif/ff-catalog (~33,000 ítems).
- Referencia para construir una biblioteca local 3D:
  https://alphaff.gg/character-studio-guide/
  PeakRig: Windows 64 bits; recursos de una instalación de Free Fire
  descargada en emulador, vista 3D, búsqueda por ID, exportación Blender/GLB,
  esqueleto y skin weights cuando estén disponibles.
  El fabricante advierte que algunas piezas carecen de malla o texturas
  y otras necesitan adaptarse al cuerpo; herramienta NO probada aquí.
- Derechos: https://content.garena.com/legal/tos/tos_es.html

## 3. Qué tienen actualmente 3105 y 3106
3105: ThreeOneOSFive/DRTExternalUI.swift.
3106: ThreeOneOSSix/ContentView.swift.
El visor actual usa una malla OBJ. OBJ no provee un esqueleto completo
con pesos para adaptar ropas como un modelo GLB rigged.
El prototipo actual de estas ramas coloca iconos en geometría simplificada.
NO equivale a vestir al avatar con las prendas exactas.
Las compilaciones de iOS tampoco se han verificado en un iPhone.

## 4. Requisitos mínimos para lograr el visor solicitado
A. Un modelo de personaje con esqueleto y skin weights compatibles.
B. Biblioteca autorizada por ID, con malla + UVs + texturas/materiales
   de cada camisa, pantalón, zapatos, cabello, accesorios y variantes.
C. Manifest versionado y validado que resuelva:
   itemID -> slot, rigType, assetURL, SHA-256, version.
D. Retarget de las prendas al esqueleto del personaje y ocultación
   selectiva de la ropa/cuerpo base, para evitar superposiciones.
E. Pipeline de conversión de GLB al formato de renderizado iOS compatible:
   USDZ/RealityKit o DAE/SCN/SceneKit, verificado con rig/materiales.
   Blender 4.5 LTS aún exporta DAE, Blender 5.0 eliminó COLLADA.
F. API de ropa por UID + descarga autorizada de recursos 3D por ID,
   caché local y recurso de fallback que no finge ser el atuendo actual.
G. Prueba de combinación de 3-5 prendas reales sobre Alok, cambio UID,
   vista trasera, personaje alternativo y fallos de red.

Apple sandbox impide leer libremente los archivos privados de otra app:
https://support.apple.com/en-ie/guide/security-pdf/sec15bfe098e/1/web/1

## 5. Viabilidad y restricciones
Los IDs permiten selección exacta SI existe un recurso 3D compatible
para cada ID. Una foto/icono NO basta para reconstruir toda la malla
y la espalda fielmente. Una app independiente NO puede llamar las APIs
internas de Craftland como si fueran endpoints públicos.
No se localizó una API pública completa de mallas 3D por ID.
Los assets de terceros no deben redistribuirse en una IPA comercial
sin permiso de Garena o del titular de los derechos.

No fusionar la rama experimental en producción hasta obtener
recursos autorizados y superar las pruebas reales de iPhone.
