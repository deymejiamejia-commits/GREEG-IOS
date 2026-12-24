# Payload: los ZIP que traen cada opción

Los dos ZIP de `payload-zips/` son la forma en que llegan los mods:

| ZIP | Qué trae |
| --- | --- |
| `AVATAR.zip` | Los 8 mods de AIM (cuello, pecho, cabeza, drag, con y sin antena). |
| `SHADER.zip` | Los 4 hologramas (neblusa, relieve, plasmatic, tocino). |

## Cómo viene cada opción

Una carpeta por opción, y dentro tres capas:

```text
AIM CUELLO/
├── ARCHIVO_DEL_JUEGO/Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer.…~3D
│      el asset que se escribe en el juego, en su ruta exacta
├── CONTENIDO_INTERNO/CAB-5c944700d27cfde7fcdedefb5e98ad87
│      el mismo bundle Unity por dentro
└── PAQUETE_3105/AIM CUELLO.3105
       el paquete original (el que la app ya no usa)
```

## El nombre de la carpeta no es el nombre de la opción

Ojo con esto, porque es la trampa del formato:

| Carpeta del ZIP | Opción del catálogo | Se escribe en |
| --- | --- | --- |
| `AIM CUELLO` | **AIM CUELLO ANTENA** | `assetindexer.dPZCmLmuumo4oaLW5H6oNbHz1EI~3D` |
| `AIM CUELLO SIN ANTENA` | **AIM CUELLO** | el mismo archivo |
| `AIM HEAD` | **AIM CABEZA ANTENA** | el mismo archivo |
| `AIM HEAD SIN ANTENA` | **AIM CABEZA** | el mismo archivo |
| `AIM PECHO` | **AIM PECHO ANTENA** | el mismo archivo |
| `AIM PECHO SIN ANTENA` | **AIM PECHO** | el mismo archivo |
| `AIM DRAG` | **AIM DRAG ANTENA** | el mismo archivo |
| `AIM DRAG SIN ANTENA` | **AIM DRAG** | el mismo archivo |

Los archivos originales etiquetan la variante normal como "SIN ANTENA" y la de
antena con el nombre pelado, así que **el nombre de la carpeta va al revés**
respecto de la opción que muestra la app. Por eso la ingesta no se fía del
nombre: lee el UUID del paquete `.3105` de la carpeta y lo busca en el
manifiesto. El UUID no se puede confundir.

Los hologramas sí usan su propio nombre (`HOLO NEBLUSA`, `HOLO RELIEVE`,
`HOLO PLASMATIC`, `HOLO TOCINO`).

## Dentro de una misma familia el archivo es el mismo

Los 8 AIM se escriben **todos** sobre el mismo
`assetindexer.dPZCmLmuumo4oaLW5H6oNbHz1EI~3D` y los hologramas sobre
`shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D` (dos hologramas van al otro,
`shaders.P0K3UG2TfecMBhWMMV~2Fu8ReudIk~3D`). Lo que cambia es el contenido:
por eso cada mod va en su propia carpeta y se aplica solo el que quieras.

## Reingesta

```bash
python3 scripts/ingest_patch_zips.py --zips payload-zips --dry-run
python3 scripts/ingest_patch_zips.py --zips payload-zips
```

El script:

1. abre cada ZIP y, por cada carpeta de opción, lee `ARCHIVO_DEL_JUEGO/`,
2. saca el UUID del sobre `.3105` y lo busca en `ITUNES273Patches/catalog.json`,
3. comprueba el SHA-256 y escribe los bytes en `ITUNES273Patches/files/`,
4. actualiza el `sha256` y el `size_bytes` del manifiesto.

**La ruta no se toca nunca**: la decide el manifiesto, el ZIP solo decide qué
lleva el archivo.

Las tablas completas están en [`manifest-avatar.csv`](manifest-avatar.csv) y
[`manifest-shader.csv`](manifest-shader.csv), con los textos originales en
[`README-avatar.txt`](README-avatar.txt) y [`README-shader.txt`](README-shader.txt).
