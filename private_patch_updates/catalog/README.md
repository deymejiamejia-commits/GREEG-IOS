# Catalogos privados de Brújula

Dos generaciones de la app conviven en el repo y cada una valida el catalogo
con reglas distintas:

| Cliente | `app_id` que pide | Slots que exige |
| --- | --- | --- |
| rama `LUCIO-ACTUALIZADO` | `LUCIO` | los 18 base, `holo_borde` incluido |
| rama `itunes-store` | `3105` | los 13 del perfil `three_holograms` |

El validador del cliente (`DRTBundledPatchService.swift`) descarta el catalogo
entero si le falta un solo slot obligatorio, asi que el servidor debe servir el
conjunto completo que pide cada app.

## Catalogos de este directorio

| Archivo | `app_id` | Slots | Destino |
| --- | --- | --- | --- |
| `catalog_metadata_v2.json` | `3105` | 22 | namespace compartido 3105/3106 |
| `catalog_metadata_v2.LUCIO.json` | `LUCIO` | 22 | **servidor propio de Brújula** |
| `catalogo_three_holograms.json` | `3105` | 13 | perfil `three_holograms` (rama `itunes-store`) |

Los 22 slots son los 8 paths AIM y los 14 hologramas del repositorio.

## Paths AIM

| Slot | Variante en la app | Archivo en `private_packages_3105/` |
| --- | --- | --- |
| `head` | HEAD NORMAL | `AIM HEAD SIN ANTENA.3105` |
| `head_antena` | HEAD ANTENA | `AIM HEAD.3105` |
| `neck` | NECK NORMAL | `AIM CUELLO SIN ANTENA.3105` |
| `neck_antena` | NECK ANTENA | `AIM CUELLO.3105` |
| `chest` | CHEST NORMAL | `AIM PECHO SIN ANTENA.3105` |
| `body_antena` | CHEST ANTENA | `AIM PECHO.3105` |
| `drag` | DRAG NORMAL | `AIM DRAG SIN ANTENA.3105` |
| `drag_antena` | DRAG ANTENA | `AIM DRAG.3105` |

Los archivos "SIN ANTENA" son la variante NORMAL; los que no llevan ese sufijo
son la variante ANTENA. El servicio lo comprueba por si mismo: descifra el
sobre con `publicContentKey` y clasifica la etiqueta interna del proyecto con
`classify_native_package_variant` ("SIN ANTENA" = NORMAL, el nombre AIM sin
sufijo = variante ANTENA). `resolve_render_slot_sources` invierte el mapping si
el disco quedara cruzado y `validate_antenna_variant` rechaza un paquete ANTENA
que comparta reemplazo con su NORMAL.

## Hologramas incluidos

| Slot | Archivo | Etiqueta interna |
| --- | --- | --- |
| `holo_calavera` | `HOLO CALAVERA.3105` | HOLO CALAVERA |
| `holo_fuego` | `HOLO FUEGO.3105` | HOLO FUEGO |
| `holo_hallowen` | `HOLO HALLOWEN.3105` | HOLO HALLOWEN |
| `holo_neblusa` | `HOLO NEBLUSA.3105` | HOLO NEBLUSA |
| `holo_plasmatic` | `HOLO PLASMATIC.3105` | HOLO PLASMATIC |
| `holo_relieve` | `HOLO RELIEVE.3105` | HOLO RELIEVE |
| `holo_sangre` | `HOLO SANGRE.3105` | HOLO SANGRE |
| `holo_tocino` | `HOLO TOCINO.3105` | HOLO TOCINO |
| `holo_verde` | `HOLO VERDE.3105` | HOLO VERDE |
| `holo_fantasmas` | `Holo Fantasma.3105` | HOLO FANTASMA |
| `holo_marihuana` | `Holo Marihuana.3105` | HOLO MARIHUANA |
| `holo_morty` | `morty.3105` | MORTY |
| `holo_bicho_raro` | `bicho_raro.3105` | BICHO VERDE |
| `holo_borde` | `BORDE LUCIO.3105` | BORDE LUCIO |

`morty.3105` y `bicho_raro.3105` venian de
`private_patch_updates/hologram_replacements/` (ramas `feature/*`) y ahora
estan tambien en `private_packages_3105/` para que el catalogo sea
autocontenido.

## Generar y publicar

```bash
# Catalogo de Brújula (app_id LUCIO, 22 slots)
python scripts/build_private_catalog.py --app-id LUCIO \
    --output private_patch_updates/catalog/catalog_metadata_v2.LUCIO.json \
    --staging-dir /tmp/paquetes_lucio

# Publicar en el servidor propio
export ITUNES_STORE_PRIVATE_ADMIN_TOKEN="..."   # el de ESE servidor
python scripts/upload_itunes_private_packages.py --app-id LUCIO \
    --api-url https://catalogo-brujula.onrender.com \
    --catalog private_patch_updates/catalog/catalog_metadata_v2.LUCIO.json \
    --packages-dir /tmp/paquetes_lucio
```

El uploader vuelve a calcular el UUID y el SHA-256 a partir de los bytes reales
y sobrescribe los metadatos del catalogo antes de enviarlos, de modo que el
servidor valida cada paquete contra su propia identidad. `GET
/internal/private-storage/<app_id>/status` confirma `stored`, `missing` y
`drifted` de lo publicado.

## Servidor propio de Brújula

El servicio vive en `https://catalogo-brujula.onrender.com`, se construye
desde la rama `feature/brujula-catalog-service` (base `itunes-store` mas el
fix de `holo_borde`) y usa su propio `ITUNES_STORE_PRIVATE_ADMIN_TOKEN`, de
modo que su catalogo no dependa del de iTunes.

- Sin `ITUNES_STORE_CATALOG_PROFILE`: el perfil por defecto sirve los 19 slots
  base, que incluyen los 18 que exige el cliente de Brújula.
- `holo_borde` se añadio a `CATALOG_OPTIONAL_SLOTS` porque el gateway lo
  descartaba en silencio y el cliente lo exige (`isValid`).
- Disco persistente en `/var/data` (10 GB), raiz de datos
  `/var/data/catalogo-brujula/private` via `ITUNES_STORE_PRIVATE_STORAGE_ROOT`,
  start `uvicorn services.greeg_3105_private.main:app`, health `/health`.
- Servicio Render `catalogo-brujula` (`srv-dcksfsvlot8c73cfimo0`), plan `1c-2g`,
  region oregon, autoDeploy, token admin propio
  (`ITUNES_STORE_PRIVATE_ADMIN_TOKEN`), sin nada compartido con el gateway.
- `codemagic.yaml` y `.github/workflows/build-3105-ipa.yml` ya apuntan
  `GREEG_3105_PATCH_API_URL` a ese servidor.
- Estado: los 22 slots publicados (`stored=22, missing=0, drifted=0`) y los 18
  que exige el cliente de Brújula presentes en el manifiesto.
- Mientras la rama `feature/brujula-catalog-service` no este publicada en
  GitHub, el servicio arranca con un parche en memoria que anade `holo_borde`
  a `CATALOG_OPTIONAL_SLOTS` y `SUPPORTED_SLOTS` (misma semantica que la linea
  de este repo). Al publicar la rama, el parche deja de ser necesario.
- La app usa esa misma URL para `/api/v1/catalog`, `/api/v1/patches/{slot}`,
  `/nexus-ui` y `/api/v1/freefire/profile`, asi que el servicio replica del
  gateway `FREEFIRE_API_KEY`, `SIAMBHAU_API_KEY`, `ITUNES_STORE_KEYS_API_URL`,
  `AVATAR3D_PUBLIC_PREVIEW`, `AVATAR_ASSET_ROOT`, `AVATAR_NAMES_PATH`,
  `AVATAR_WEB_TOKEN`, `VM_PRIVATE_STORAGE_BACKEND`,
  `VM_DISTRIBUTED_QUOTA_ENABLED` y `VM_SECURITY_AUDIT_ENABLED`. El token admin,
  la raiz de datos y el perfil siguen siendo propios de Brújula.
- El cambio de servidor no rompe la atestación: la app recibe `409` la primera
  vez, rota la clave del dispositivo y se inscribe sola en el registro nuevo
  (`DRTClientAttestation.attestedPayload`).

## Scripts de operacion

| Script | Que hace |
| --- | --- |
| `scripts/build_private_catalog.py` | regenera el catalogo de cualquier namespace y perfil |
| `scripts/upload_itunes_private_packages.py` | publica catalogo y paquetes (acepta `LUCIO`) |
| `scripts/brujula_create_catalog_service.py` | crea el servicio Render de Brújula con su disco y su token |
| `scripts/brujula_activate_holo_borde.py` | apunta el servicio a la rama con el fix y publica los 22 slots |
| `scripts/brujula_restore_start_command.py` | deja el arranque original cuando la rama real este publicada |
| `scripts/brujula_catalog_smoke_test.sh` | salud, catalogo, NEXUS y emisor de keys |
| `scripts/brujula_verify_client_contract.py` | compara lo servido con los slots que exige el cliente |
| `scripts/brujula_push_branches.sh` | sube las dos ramas con un PAT fine-grained |

## Notas

- Los slots que el gateway no admite (`magic`, `aim_custom`, `cuadros`,
  `morado`, `celeste`, las texturas, ...) solo se anuncian cuando existen sus
  bytes; el repo no tiene esos paquetes todavia.
- El namespace `LUCIO` del gateway de iTunes no sirve `holo_borde`; por eso
  Brújula necesita su servidor propio.
