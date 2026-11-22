# Ropa 3D por UID · 3105 / 3106

## Inspección del proyecto

- La UI mantiene la entrada de UID, botón CONSULTAR ID, estado de carga, caché y actualización al volver a primer plano (intervalo mínimo 60 s).
- El wrapper VMAlokModelView usa UIViewRepresentable, SCNView y VMOutfit3DCoordinator.
- La jerarquía creada por código es:

```text
SCNScene.rootNode
├── vm-alok-turntable (giro de 360 grados)
│   ├── vm-rotating-pedestal
│   ├── vm-neon-purple-rim
│   ├── vm-neon-gold-rim
│   └── vm-alok-base
│       ├── mallas OBJ importadas (nombres por inspeccionar en Xcode)
│       └── vm-outfit-slot-<slot> (escenas de ropa nuevas)
├── cámara
├── luz principal
├── luz de contorno
└── luz ambiental
```

La geometría Alok se descarga de una URL fijada con SHA-256 y se convierte a OBJ estático durante el build de Codemagic mediante scripts/build_alok_static.py. Un OBJ no conserva por sí mismo SCNSkinner ni un rig animado. El repositorio aún no tiene un conjunto de prendas 3D con IDs reales verificados. Es imprescindible agregar recursos compatibles con el personaje.

## Código: rutas exactas

| Capa | 3105 | 3106 |
|---|---|---|
| Vista y UID (sin cambiar diseño) | ThreeOneOSFive/DRTExternalUI.swift | ThreeOneOSSix/ContentView.swift |
| Normalización, servicio UID Codable y URLSession, catálogo, renderer SceneKit | ThreeOneOSFive/VMOutfit3DSystem.swift | ThreeOneOSSix/VMOutfit3DSystem.swift |
| Catálogo local | ThreeOneOSFive/AlokModel/catalogo_ropa.json | ThreeOneOSSix/AlokModel/catalogo_ropa.json |
| Escenas y texturas propias | ThreeOneOSFive/AlokModel/Outfits/ | ThreeOneOSSix/AlokModel/Outfits/ |
| Preparación OBJ (conserva catálogo) | scripts/build_alok_static.py | scripts/build_alok_static.py |

La UI sigue utilizando el servicio actual de búsqueda de UID por URLSession y añade VMOutfitUIDService.decode(_:expectedUID:) para normalizar las respuestas mediante Codable sin desactivar los proveedores existentes. VMOutfitUIDService.fetch(uid:endpoint:) está disponible para conectar la URL real de un endpoint propio autorizado. No guardar claves privadas en la IPA.

## Ejemplo de respuesta JSON (no es respuesta oficial verificada)

```json
{
  "data": {
    "basicInfo": {
      "accountId": "123456789",
      "nickname": "JugadorDemo",
      "region": "SAC"
    },
    "profileInfo": {
      "clothes": [
        { "slot": "head", "itemId": "100000001" },
        { "slot": "top", "itemId": "100000002" },
        { "slot": "pants", "itemId": "100000003" },
        { "slot": "shoes", "itemId": "100000004" }
      ]
    }
  }
}
```

Los IDs anteriores son SOLO de demostración. La normalización admite estructuras por slot o arrays de IDs; los IDs sin slot únicamente permiten seleccionar ranura cuando están catalogados. Se exige que el accountId devuelto coincida con el UID solicitado.

## Añadir una prenda al catálogo

En el objeto items de catalogo_ropa.json, agregar este ejemplo (cambiar ID, nodo y recursos por valores reales):

```json
"100000002": {
  "slot": "top",
  "name": "Chaqueta de prueba",
  "scene": "TopDemo.scn",
  "node": null,
  "baseNode": "NOMBRE_REAL_TORSO",
  "texture": "TopDemo.png",
  "material": null
}
```

Colocar TopDemo.scn y TopDemo.png bajo AlokModel/Outfits/; deben estar alineados con el sistema local de coordenadas del Alok OBJ y con su escala. Si el material ya viene integrado, dejar texture en null. Si la prenda es un subnodo del modelo, usar node y dejar scene en null. Para solo textura en nodo base: scene y node en null, baseNode con nombre real y texture con archivo. El campo material opcional limita qué SCNMaterial recibe esa textura.

El gestor guarda/restaura visibilidad y geometría, destruye las piezas temporales anteriores de cada ranura y aplica una sola pieza por slot sin cambiar la cámara, iluminación ni rotación. Las geometrías con SCNSkinner se dejan intactas en el modo textura para no romper su enlace. Si falta un ID mapeado, escena o imagen, el fallback mantiene la apariencia original de Alok.

## Incluir recursos en Xcode

Se comprobó en ambos project.pbxproj que VMOutfit3DSystem.swift figura en Compile Sources y que AlokModel es una folder reference presente en Copy Bundle Resources. Por tanto catalogo_ropa.json y cualquier archivo agregado a su subcarpeta Outfits viajan dentro de AlokModel sin añadir una segunda referencia individual. El catálogo anterior VMOutfitCatalog.dataset/wardrobe.json sigue en Assets.xcassets como respaldo. El cargador busca primero Bundle.main/AlokModel/catalogo_ropa.json.

El generador scripts/build_alok_static.py fue modificado para NO borrar catalogo_ropa.json al convertir OBJ. Las imágenes sueltas dentro de AlokModel/Outfits se conservan; es más seguro situar ahí las texturas que usar un imageset decorativo eliminado por la optimización CI.

## Pruebas recomendadas

1. Abrir el proyecto en un Mac con Xcode y verificar el target 3105 o 3106, y que el JSON está dentro del bundle generado.
2. Agregar una escena TopDemo.scn real alineada a Alok, su textura si corresponde, y una entrada de catálogo con un ID de prueba. Un JSON sin piezas reales NO puede mostrar ropa distinta.
3. Consultar un UID con un proveedor que entregue IDs de prendas. Probar cuenta correcta, IDs desconocidos, ausencia de datos, servicio caído y cambios de ropa.
4. Alternar entre dos IDs top reales mapeados: debe quedar una sola prenda en esa ranura. Head, pants y shoes no deben cambiar.
5. Verificar que el fallback mantiene Alok cuando falta malla, que el giro y cámara funcionan y que volver a la app tras un minuto provoca la consulta de refresco existente.
6. Inspeccionar el árbol de vm-alok-base mediante el depurador de Xcode para identificar nombres reales de SCNNode; el repositorio no contiene un inventario verificable de submallas ni SCNSkinner del OBJ generado en CI.

## Compilar sin firma para verificar

3105:

```bash
xcodebuild -list -project ThreeOneOSFive.xcodeproj
xcodebuild -project ThreeOneOSFive.xcodeproj -scheme 3105 -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

3106:

```bash
xcodebuild -list -project ThreeOneOSSix.xcodeproj
xcodebuild -project ThreeOneOSSix.xcodeproj -scheme 3106 -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

Después de compilar, comprobar dentro de la .app que existen AlokModel/Alok.obj, AlokModel/catalogo_ropa.json y los archivos Outfits agregados. Se verificaron estáticamente referencias en el .pbxproj, archivos del catálogo y equilibrio de bloques Swift; esto NO constituye una compilación Xcode ni una prueba de iPhone.



## Actualización visual inmediata (prueba sin API)

Se incorporó el botón secundario **PROBAR ROPA 3D · DEMO** al panel de UID existente. Cada pulsación alterna entre dos conjuntos de IDs reales catalogados, pero usa el UID ficticio 123456789 y una respuesta local con región LOCAL. No se atribuyen estas prendas a una cuenta real ni se guardan en la caché. El botón **CONSULTAR ID** sigue consultando los proveedores reales.

**Demo A:**
- Head: 211044041 — Crown Academy Band.
- Mask: 211047043 — Naruto Headwear.
- Top: 203047031 — Naruto Top.
- Pants: 204047026 — Naruto Bottom.
- Shoes: 205047025 — Naruto Shoes.
- Backpack: 904041001 — Unlawful Backpack.

**Demo B:**
- Head: 211000538 — Kitsune's Revenge (Head).
- Mask: 211000926 — Cursed Beast Tamer (Mask).
- Top: 203001360 — White Turtleneck.
- Pants: 204000100 — Grey Techwear Pants.
- Shoes: 205035014 — Infernal Carnizard (Shoes).
- Backpack: 904037009 — Backpack - Venom Rush.

Las 47 asignaciones de IDs y nombres en catalogo_ropa.json se comprobaron en el catálogo público https://github.com/Duenss/clothers (ROPA/TXT). **Las formas, materiales y colores 3D son aproximaciones originales** generadas en Swift mediante SCNBox, SCNCapsule y SCNSphere, no assets 3D de Garena. Para un ID desconocido con ranura explícita, el sistema genera una variante determinista (hash FNV-1a). Para listas sin ranuras: prefijos 203/204/205/904/214 proporcionan categorías probables; el prefijo 211 puede designar HEAD o MASK y su clasificación es solo heurística visual. No se inventa ropa si el servicio no entregó ningún ID.

Los nodos de ropa se agregan directamente al nodo giratorio de Alok (como hermanos de vm-alok-base, bajo vm-alok-turntable), medidos a partir de los límites reales de las submallas originales. De ese modo giran con el avatar sin cambiar su transform, SCNSkinner, SCNAction, pointOfView o luces. En cada actualización se retiran los nodos con prefijo vm-outfit-slot- y se vuelven a crear únicamente los correspondientes a los IDs devueltos.

## Verificación añadida a Codemagic

En ambos codemagic.yaml, después de generar Alok.obj y antes de llamar a xcodebuild:

```bash
test -s "$CM_BUILD_DIR/ThreeOneOSFive/AlokModel/catalogo_ropa.json" # 3105
python3 scripts/validate_outfit_catalog.py ThreeOneOSFive
```

Para 3106 sustituir ThreeOneOSFive por ThreeOneOSSix. El script valida 47 IDs, fallback por ranura, catálogo, SceneKit y referencias de Copy Bundle Resources. La compilación Xcode y ejecución en iPhone solo pueden declararse exitosas después de observar un build de Codemagic real. La disponibilidad de los proveedores públicos no está garantizada: documentan campos de ropa, pero no se pudo verificar una respuesta HTTP de cuenta en vivo desde este entorno.
