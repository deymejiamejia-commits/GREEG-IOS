# Ropa equipada por UID para el visor Alok (SceneKit)

## Flujo y ubicación de las capas
1. El botón **CONSULTAR ID** utiliza el \`VMWardrobeAPI\` ya existente.
2. \`VMOutfitProfileNormalizer.slots(from:)\` interpreta ranuras explícitas sin adivinar el orden de arrays numéricos.
3. La lista de IDs se guarda en \`VMWardrobeSnapshot\`, con el campo opcional \`slotIDs\` para mantener compatibilidad con cachés antiguos.
4. \`VMOutfitLocalCatalog\` carga el data asset \`Assets.xcassets/VMOutfitCatalog.dataset/wardrobe.json\`.
5. \`VMOutfitSceneRenderer\` reutiliza el \`vm-alok-base\` dentro de \`vm-alok-turntable\`, actualizando solo las piezas registradas.
6. Al volver al primer plano se vuelve a consultar el UID, con un mínimo de 60 segundos entre refrescos automáticos. El botón consulta siempre que se pulse.

No se cambia la navegación, los botones actuales, la cámara, la iluminación ni la plataforma giratoria.

## Ejemplo de respuesta de proveedor (datos ficticios)

\`\`\`json
{
  "success": true,
  "data": {
    "basicInfo": {
      "accountId": "123456789",
      "nickname": "Jugador de prueba",
      "region": "SAC"
    },
    "profileInfo": {
      "clothes": [
        {"slot": "head", "itemId": "100100001"},
        {"slot": "mask", "itemId": "100100002"},
        {"slot": "top", "itemId": "100100003"},
        {"slot": "pants", "itemId": "100100004"},
        {"slot": "shoes", "itemId": "100100005"},
        {"slot": "facepaint", "itemId": "100100006"}
      ]
    }
  }
}
\`\`\`

El UID devuelto debe coincidir con el consultado. La API real se configura en las funciones \`VMWardrobeAPI.fetch\` y \`VMWardrobeAPI.regionFrom\` del archivo que ya tenía el proyecto. Se conservan sus endpoints existentes, sin inventar uno nuevo.

## Incorporar una prenda 3D

Editar \`Assets.xcassets/VMOutfitCatalog.dataset/wardrobe.json\`:

\`\`\`json
{
  "version": 1,
  "items": {
    "100100003": {
      "slot": "top",
      "scene": "top_100100003.scn",
      "node": null,
      "baseNode": "AlokDefaultTop",
      "texture": "top_100100003"
    }
  },
  "defaults": {
    "head": {"slot":"head","scene":null,"node":null,"baseNode":null,"texture":null},
    "mask": {"slot":"mask","scene":null,"node":null,"baseNode":null,"texture":null},
    "top": {"slot":"top","scene":null,"node":null,"baseNode":null,"texture":null},
    "pants": {"slot":"pants","scene":null,"node":null,"baseNode":null,"texture":null},
    "shoes": {"slot":"shoes","scene":null,"node":null,"baseNode":null,"texture":null},
    "facepaint": {"slot":"facepaint","scene":null,"node":null,"baseNode":null,"texture":null},
    "accessory": {"slot":"accessory","scene":null,"node":null,"baseNode":null,"texture":null},
    "backpack": {"slot":"backpack","scene":null,"node":null,"baseNode":null,"texture":null}
  }
}
\`\`\`

**Ejemplo, no mapeo real:** el ID, el nodo \`AlokDefaultTop\` y el recurso \`top_100100003.scn\` son ilustrativos. Para habilitarlo, debe existir un mesh auténtico compatible en \`AlokModel/Outfits/top_100100003.scn\` y la malla base debe tener ese nombre de nodo. Cambiar \`texture\` por el nombre de una imagen existente en \`Assets.xcassets\` o usar \`null\`.

- \`scene\`: archivo \`.scn\` o \`.dae\` que tenga el mismo origen, orientación y escala que el modelo actual.
- \`node\`: nombre de un subobjeto de vestuario ya existente en la escena; solo una pieza de cada ranura queda activa.
- \`baseNode\`: nodo original opcional que se oculta **solo si** la nueva pieza se cargó correctamente.
- \`texture\`: textura opcional de un recurso incluido en Assets (aplicable a escenas importadas).
- \`defaults\`: al llegar un ID nuevo, una entrada sin pieza mantiene el modelo base visible; también puede definirse un recurso de respaldo real.

Si se usa un esqueleto animado, las prendas deben venir previamente preparadas con pesos y huesos compatibles. SceneKit no convierte automáticamente un OBJ estático en un personaje rigged ni reorienta pesos de otro esqueleto. El archivo GLB original no se importa durante la ejecución en iOS 27; conviértase antes de la compilación a un formato compatible.

## Pruebas

En macOS con Xcode instalado:

\`\`\`bash
xcodebuild -list -project PROYECTO.xcodeproj
xcodebuild -project PROYECTO.xcodeproj -scheme ESQUEMA \
  -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
\`\`\`

Sustituir \`PROYECTO.xcodeproj\` y \`ESQUEMA\` por los valores que muestre \`xcodebuild -list\`.

Casos mínimos: UID inválido (sin consulta), respuesta sin ropa (avatar base), ID desconocido (respaldo), ID con asset válido (cambia solo su ranura), cambio de atuendo + CONSULTAR ID (elimina la pieza anterior), vuelta al primer plano tras un minuto (refresh), giro de 360° y zoom intactos. Verificar en iPhone real antes de distribuir una IPA.

**Estado inicial:** el catálogo incluye ranuras y respaldos seguros pero todavía no incluye prendas 3D reales. No se puede reproducir ropa arbitraria por UID sin aportar mallas compatibles y una fuente de IDs válida.