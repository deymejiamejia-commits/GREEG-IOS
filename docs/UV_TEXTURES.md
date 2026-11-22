# Atlas UV vinculados al visor modular 3D

## Archivos empaquetados (sin descargas ni importación manual)
En `ThreeOneOSFive/AlokModel/Textures/` están cinco conversiones JPEG optimizadas de los atlas aportados por el usuario. Conservan la proporción y su disposición UV; no son texturas generadas con colores aleatorios.

| Original | Archivo IPA / repositorio | Ranura o superficie |
| --- | --- | --- |
| `rambut.png` | `rambut.jpg` | `head`, cabello |
| `20210528_115100.jpeg` | `20210528_115100.jpg` | `top`, chaqueta |
| `kacamata.png` | `kacamata.jpg` | `mask`, representación de lentes |
| `kulit.png` | `kulit.jpg` | Piel base y `facepaint` como parche provisional |
| `celana.png` | `celana.jpg` | `pants`, pantalón y temporalmente `shoes` |

**Archivo que falta:** `sepatu.png`. Para completar los zapatos, convertirlo a JPEG como `ThreeOneOSFive/AlokModel/Textures/sepatu.jpg`; el cargador `VMModularTextiles.atlasName(for: .shoes)` lo detecta automáticamente si está empaquetado. También falta un atlas propio de maquillaje para `facepaint` y un atlas propio de máscara facial; `kacamata` representa gafas, no una máscara de boca.

## Enlace Swift / SceneKit
- `ThreeOneOSFive/VMOutfit3DSystem.swift`, `VMModularTextiles.loadAtlas`: lee las imágenes incluidas en `AlokModel/Textures`.
- `VMModularTextiles.image(id:slot:layer:)`: selecciona recortes de píxeles del atlas en función del slot, del ID y de la capa de material. No aplica `multiply`, `emission`, colores lisos ni estampados inventados.
- `VMModularWardrobeFactory.garment`: aplica el material a las mallas del visor. En `mask` representa gafas porque la fuente aportada es `kacamata`.
- `VMOutfitSceneRenderer.update`: prioriza `slots` del backend y usa `clothes` solo cuando el catálogo puede comprobar la ranura. Cambia las seis piezas de una sola vez al actualizar UID/ropa.

La URL de perfiles sigue siendo `https://gameskinbo-ff-backend.onrender.com` con timeout de 12 segundos. No se modifica la lógica de HEAD/NECK/CHEST, el pedestal ni el giro automático 360°.

## Límite del mapeo exacto
Los atlas proporcionados pertenecen a un despliegue UV concreto. El visor actual usa mallas modulares creadas en SceneKit con otras coordenadas UV; por eso los recortes son **aproximaciones visuales**, no un ajuste píxel-perfecto ni una reproducción garantizada de prendas de Free Fire.

Para una coincidencia exacta hacen falta **el modelo o mallas de esas prendas** (por ejemplo `FBX`, `GLB` o `OBJ` con `MTL`), sus coordenadas UV originales y las correspondencias de materiales/submallas. Una vez disponibles, hay que integrarlas como nodos de SceneKit y sustituir los mapeos aproximados; no basta con cambiar el nombre de un atlas.

Las cinco imágenes originales eran recursos del usuario. Solo se han ajustado resolución y compresión JPEG para reducir tamaño del paquete, sin añadir una textura inventada de zapatos.
