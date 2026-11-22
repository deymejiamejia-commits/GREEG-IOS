# VM EXTERNAL · Vestimenta del visor 3D por UID

## Estado

La pantalla principal presenta los componentes en el orden
**Visor 3D + UID → Hologramas → AIM → Cielos Mod**.

El usuario introduce su UID y la app consulta la API pública de Free Fire
con detección de región de la lista configurada. La respuesta proporciona
identificadores de prendas y, cuando está disponible, una tarjeta PNG/JPG.
Se actualiza al introducir un UID, pulsar «ACTUALIZAR ROPA» o regresar a la
app después de un intervalo.

El visor SceneKit recibe los identificadores obtenidos y equipa
automáticamente todas las **mallas 3D reales instaladas** que correspondan.
Al cambiar de UID, retira las prendas anteriores antes de aplicar las nuevas.

## Cómo añadir recursos 3D compatibles (sin modificar el código Swift)

Por cada identificador numérico del atuendo, añadir un **Data Set** al
catálogo `Assets.xcassets` con el nombre exacto
`VMOutfit3D_<ID>` (p. ej. `VMOutfit3D_205047025`) y una escena
binaria **SceneKit** `.scn` autocontenida (geometría + materiales + texturas
integradas). Un dataset típico:

```text
ThreeOneOSFive/Assets.xcassets/
  VMOutfit3D_205047025.dataset/
    Contents.json
    outfit.scn
```

`Contents.json`:

```json
{
  "data": [{"filename": "outfit.scn", "idiom": "universal"}],
  "info": {"author": "xcode", "version": 1}
}
```

**Requisitos técnicos:**

- La escena debe poseer nodos de geometría y compartir el origen, la pose,
  la escala y la orientación del OBJ incluido como modelo base.
- El código coloca las mallas como hijos del nodo `vm-external-avatar`,
  por lo que heredan el mismo centrado, pivote y escala del personaje.
- Cada malla debe estar ya adaptada a la pose/esqueleto del avatar. No
  realizamos autorigging ni convertimos iconos 2D en ropa 3D.
- El sistema busca por ID y no necesita que el usuario seleccione un modelo
  ni una foto manualmente.
- Solo añadir recursos cuya utilización y distribución esté autorizada.

## Límite actual

En este repositorio existe el OBJ del personaje base, **pero todavía no hay
escenas 3D `VMOutfit3D_<ID>` de ninguna prenda**. Por eso el visor seguirá
mostrando el personaje original y, en paralelo, la imagen 2D de ropa o
los identificadores devueltos por la API. No se afirma que esa imagen sea
3D ni que el modelo luzca la ropa exacta hasta incorporar mallas reales.

La API utilizada es no oficial, puede cambiar o dejar de responder, y no
garantiza obtener el perfil de todas las regiones. El sistema de mallas 3D
está preparado, pero todavía falta poblar el catálogo y comprobarlo en un
iPhone real. Los archivos de Free Fire del dispositivo no se modifican por
consultar un UID ni por mostrar prendas.
