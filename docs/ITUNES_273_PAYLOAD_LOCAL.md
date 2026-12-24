# ITUNES 27.3 · Payload local con su ruta

Este repositorio construye la misma app que **ITUNES STORE**, con la misma
interfaz, las mismas opciones y la misma licencia, pero **sin catálogo
privado**: el payload viaja dentro de la app.

## Qué cambia

| | ITUNES STORE (catálogo) | ITUNES 27.3 (payload local) |
| --- | --- | --- |
| Origen de las opciones | `itunes-store-private-api` (con attestation y licencia) | `ITUNES273Patches/catalog.json` dentro del bundle |
| Formato del payload | paquete `.3105` cifrado | archivo plano con su ruta |
| Red en el momento de activar | descarga + descifrado | ninguna |
| Copia en el disco del dispositivo | caché cifrada en Keychain | ninguna |

La **licencia no cambia**: la key se sigue validando contra
`itunes-store-keys-bot.onrender.com` y la sesión se revalida cada 300 s.

## Cómo funciona

1. `DRTLocalPatchBundle` lee `ITUNES273Patches/catalog.json` del bundle.
2. El manifiesto se publica en el modelo de catálogo que ya usa la interfaz,
   así que las tarjetas, los nombres y las categorías se muestran **igual**.
3. Al activar una opción, la app lee `ITUNES273Patches/files/<slot>.bin`,
   comprueba su SHA-256 contra el manifiesto y construye un proyecto de parche
   con **una** regla: bundle id de destino, ruta relativa y bytes de reemplazo.
4. Ese proyecto lo aplica `DevicePatchService`, el mismo motor transaccional
   de siempre: copia de seguridad verificada, recibos y restauración.

El **error de activation** sigue siendo el mismo: si el archivo original del
juego no está en la ruta declarada, la operación se detiene sin escribir nada.

## La ruta es dato, no código

Ninguna ruta del juego está escrita en el Swift. El manifiesto es el único
sitio que la nombra, y el build protegido lo verifica:

```bash
python3 scripts/prepare_greeg_3105_protected_build.py --root . --ci-ephemeral
```

El script comprueba que cada opción publicada tiene su archivo, que el
SHA-256 coincide con el manifiesto y que no queda ningún `.3105` suelto.

## Regenerar el payload

Desde una exportación del catálogo privado (`catalog.json` + `packages/`):

```bash
python3 scripts/extract_raw_patches.py --export catalog_export.zip --out ITUNES273Patches
```

El script:

- autentica cada sobre 3105 (AES-GCM con la clave pública del sobre),
- extrae los bytes de reemplazo y la ruta de destino,
- conserva del catálogo los nombres, identidades y categorías,
- escribe `catalog.json` y `files/<slot>.bin`.

## Formato del manifiesto

```json
{
  "version": 2,
  "app_id": "3105",
  "slots": {
    "holo_relieve": {
      "displayName": "HOLO RELIEVE",
      "packageID": "d2ff96c7-d2ac-41fa-9abd-074fb4b449e0",
      "sha256": "…64 hex…",
      "size_bytes": 1650997,
      "enabled": true,
      "deleted": false,
      "generation": 1,
      "category": "hologram",
      "file": "files/holo_relieve.bin",
      "bundleID": "com.dts.freefireth",
      "relativePath": "Documents/contentcache/Optional/ios/gameassetbundles/shaders.…~3D",
      "replacementFilename": "shaders.…~3D"
    }
  }
}
```

El `version` es `2` y el `app_id` es `3105` porque es el formato que
valida el modelo de catálogo de la app (mismo validador que usaba el catálogo
privado).

## Qué sigue igual

- La interfaz (INICIO / HOLOGRAMAS / INFO / ESTADISTICAS) y sus opciones.
- El gate de licencia y la revalidación periódica.
- La matriz de versiones de iOS (`version-matrix.json` → `SupportPolicy.swift`).
- El motor de aplicación, los recibos y la restauración.
- Los servicios de Render: la app sigue hablando con el servidor de keys.
