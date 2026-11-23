# Texturas originales Gregg — FBX ASD(1)

Se usan los seis PNG originales, idénticos a los archivos recibidos (sin recomprimir).
Son archivos NSDataAsset dentro de Assets.xcassets, se integran en Assets.car con actool.

| Archivo | Dataset | Parte de la malla del FBX |
| --- | --- | --- |
| Tex_0000_0out.png | GreggAtlasFootwear | footwear, dos submallas |
| Tex_0045_0out.png | GreggAtlasJacket | jacket y pants (no existe atlas separado de pantalón) |
| Tex_0063_0out.png | GreggAtlasFace | skin (malla facial) |
| Tex_0261_0out.png | GreggAtlasHair | hair |
| Tex_0225_0out.png | GreggAtlasSkinStylized | atlas original auxiliar, sin malla/UV adicional confirmada |
| Tex_0027_0out.png | GreggAtlasSkinDetail | atlas original auxiliar, sin malla/UV adicional confirmada |

El FBX convertido tiene seis submallas (footwear dos veces, pants, skin, jacket y hair).
Los seis PNG se empaquetan, pero hay solo cinco categorías de geometría. No es posible
asignar fielmente las dos texturas de piel suplementarias a nuevas partes sin UV propios.
No se mezclan atlas incompatibles ni se inventan coordenadas UV.

La carga usa UIImage(data: NSDataAsset(...).data), evitando el recurso obsoleto AlokModel/Textures.
El render usa SCNMaterial.lightingModel = .constant para mostrar los RGB originales
sin aclararlos por luces PBR. No hay tintes artificiales ni fallback gris.
El personaje permanece inmóvil, sin plataforma ni consulta por UID.
