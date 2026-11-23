# Reducción de metadatos visibles — Release

## Qué modificamos

En el **checkout temporal de Codemagic**, antes de compilar, el script
`scripts/minimize_release_surface.py`:

- Sustituye las referencias Swift visibles `PatchProjectStore`,
  `PatchWorkspaceService` y `DRTPrivatePatchMetadata` por identificadores
  internos menos descriptivos.
- Sustituye las claves `VM_STORE_LICENSE_URL` y
  `VM_STORE_PATCH_API_URL` / `GREEG_3105_PATCH_API_URL` por dos claves
  neutrales del plist, cuyo contenido se codifica en base64.
- Elimina de Swift el texto literal del endpoint de validación de keys.
  La aplicación reconstruye el enlace desde el plist; **la red sigue
  revelando el dominio del servidor**.
- Usa un identificador nuevo de Keychain para metadatos privados, sin
  anunciar su finalidad. La aplicación volverá a consultar el catálogo
  con una key vigente cuando haga falta; no reutiliza el caché de la
  versión anterior.
- Desactiva `UIFileSharingEnabled` en la versión protegida para impedir
  el acceso directo a Documents mediante el compartido de archivos de iOS.
- Rechaza la IPA si la auditoría encuentra las referencias descriptivas
  anteriores, archivos `.3105` privados, material de clave privada o
  rutas originales integradas.

Los archivos Swift originales en GitHub siguen siendo editables y
legibles. El script no debe ejecutarse sobre el único ejemplar del proyecto.

## Qué NO soluciona

- El nombre, versión, identificador y declaraciones de tipos de iOS
  siguen siendo metadatos visibles por necesidad del sistema.
- Base64 y nombres neutros **no son cifrado**. La IA puede recuperarlos;
  no deben contener secretos.
- El dominio del servidor será observable cuando la app se conecte.
- Los nombres de componentes Swift no son secretos. Otras estructuras
  pueden seguir siendo reconocibles por análisis del binario.
- Ninguna IPA descargada antes de esta compilación se modifica.
- Falta compilar con Codemagic, inspeccionar los binarios y probar
  login, guardado de licencia, ACTiVAR/APAGAR, selección, y restauración
  en un dispositivo real.

**Seguridad real:** validación de claves en el servidor; paquetes de
Supabase privados; firma de las solicitudes Render→Supabase, control
de cuota y revocación. Nunca confiar en la ofuscación como único control.
