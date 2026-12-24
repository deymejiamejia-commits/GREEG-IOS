# X TERMINIO — traslado de VM STORE KERNAL a 3105

Origen de los cambios visuales y paquetes:
`deymejiamejia-commits/VM-STORE-KERNAL`,
`feature/vm-store-interface-preserve-core`.

Destino:
`deymejiamejia-commits/GREEG-IOS`,
`feature/x-terminio-3105-vm-sync` (desde `main`).

## Cambios trasladados

- Nombre visible de la app: **X TERMINIO**. El identificador del paquete 3105
  y la configuración de compatibilidad quedan sin alterar.
- Login rediseñado con la imagen **GREGG HACK**, sin círculo exterior; el mismo
  recurso se usa atenuado tras las secciones **HOLOGRAMAS** y **AIM**.
- Campo de key y botón **ENTRAR** conservados; la API sigue siendo
  `https://vm-store-keys.onrender.com/api/validate`, con `app_id=3105`.
  No se acepta una key sin respuesta válida del servidor.
- Sección «COMPRAS EN MIS PERFILES OFICIALES» bajo el campo de key:
  - TikTok: `https://www.tiktok.com/@gregg_top`.
  - WhatsApp: `https://wa.me/51918681029` (chat con mensaje redactado,
    sin envío automático).
- Botones metálicos de alto contraste con tipografía condensada, estilo
  inspirando en el emblema GREGG HACK; accesibilidad nativa de SwiftUI.
- Codemagic conserva el esquema y los pasos propios de **3105** y genera el
  AppIcon 1024×1024 desde el mismo JPG del login, usando `sips`.
  En el empaquetado mantiene `GreggHackBackground.imageset`.
- Menú de seis hologramas, incluido **HOLOGRAMA NARCOS M** y
  **HOLOGRAMA NARCOS P**; nombres coherentes en la selección guardada.
- Los paquetes modificados .3105 Mencho y Pablo fueron copiados y contrastados
  mediante **Git SHA** con los bytes del proyecto fuente. Sus nuevos
  packageID y SHA-256 se verifican antes de la aplicación; quedan preservados
  los IDs anteriores para localizar recibos de restauración.
- Gregg Personalizado ya estaba en 3105 como `Holo-2.3105`; su Git SHA es
  idéntico al paquete fuente y se conservó sin duplicar el archivo.

## Mantenido, no sustituido

- No se han sobrescrito `ThreeOneOSFive/helpers/`, la resolución de
  contenedores, los permisos, los mecanismos de restauración o los componentes
  KERNAL específicos de 3105.
- No se cambió el `CFBundleIdentifier` ni los identificadores existentes de
  las opciones AIM, ni la forma de validar la key en el cliente 3105.
- El motor de 3106 y sus posibles protecciones de distribución específicas
  **no** deben copiarse a 3105 sin una migración independiente y probada.

## Verificación pendiente

La migración de código y datos queda registrada en GitHub, pero **no** se afirma
que el proyecto compile o active opciones correctamente en iPhone. Antes de
fusionar: ejecutar el workflow de Codemagic para esta rama, revisar errores de
Swift/Xcode y probar el login, enlaces, visor, selecciones, restauraciones y
permisos en un dispositivo compatible. No fusionar la rama sin esa revisión.
