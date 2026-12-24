# GREEG-IOS 3105 — protección privada y login persistente

> **Nota para ITUNES 27.3:** este documento describe el modelo de distribución
> por catálogo privado. En este repositorio el payload **viaja dentro de la
> app**, con su ruta, y no hay descarga de paquetes. El modelo vigente está en
> [ITUNES_273_PAYLOAD_LOCAL.md](ITUNES_273_PAYLOAD_LOCAL.md); la validación de
> licencia y la persistencia de la keydescribed aquí siguen vigentes.

Rama de trabajo: `feature/x-terminio-3105-vm-sync`. El proyecto
`VM-STORE-KERNAL` no se altera desde esta rama.

## Estado

- Servicio independiente de Render: `https://catalgo-de-itunes.onrender.com`.
- URL de validación compartida con el sistema de keys: `https://vm-store-keys.onrender.com/api/validate`, con `app_id=3105`.
- La compilación de Codemagic activa el modo protegido (`GREEG_3105_PROTECTED_PATCHES=1`).
- El modo protegido elimina los datasets binarios y la clave antigua del cliente
  y deja los paquetes originales (14 verificados mediante SHA-256) exclusivamente
  en el servicio de distribución.
- La aplicación sigue empleando el motor de aplicación y restauración original.
  La selección conjunta de holograma + AIM valida la ruta del paquete remoto.
- El login inicial carga la key guardada desde Keychain antes del primer
  renderizado de SwiftUI. Si la key no está vencida, se presenta el panel sin
  pasar por la vista de login.
- La API de keys devuelve `expires_at`. Se guarda su fecha absoluta y
  se verifica nuevamente al abrir o regresar a primer plano.
- Si internet falla, no se descarta una key guardada. Una expiración o
  revocación confirmada sí cierra la sesión.

## Pruebas

El build del servidor verificó 14 paquetes y superó 11 pruebas Python
(3 de compilación protegida, 5 de API y 3 de persistencia de key).
**Estas pruebas no son una compilación de Swift.**

Antes de publicar una IPA comprueba con una key real:

1. Instalar y abrir por primera vez: el login debe aparecer.
2. Ingresar una key válida: entrar al panel, cerrar completamente y
   reabrir. No debe haber destello del login.
3. Repetir sin conexión: la key no se borra por un error de red.
4. Probar una key vencida o revocada: debe regresar al login.
5. Verificar la activación y la restauración de AIM, hologramas y una
   combinación guardada, además de las acciones de Atajos.
6. Inspeccionar el `Assets.car` final: no debe contener datasets de
   parches ni archivos `.3105` accesibles directamente.

## Catálogo privado y publicación de un holograma nuevo

El perfil `three_holograms` publica 14 opciones: las 8 de AIM y 6 hologramas
(`holo_relieve`, `holo_electrico`, `holo_neblusa`, `holo_tocino`,
`holo_marihuana`, `holo_fantasmas`). El cliente exige 13 (las 8 de AIM y 5
hologramas) y acepta los 14, de modo que un catálogo sin `holo_electrico`
sigue siendo válido para la app.

El servicio descarga los paquetes del commit fijado en `source_commit`
(`services/greeg_3105_private/main.py`). Ese pin debe apuntar a un commit que
contenga **todos** los archivos de `private_packages_3105/`:

1. Copia el paquete en `private_packages_3105/` con el nombre exacto del
   registro en `holo_files` (por ejemplo `HOLO ELECTRICO.3105`).
2. Registra el slot en `THREE_HOLOGRAM_SLOTS` y en `holo_files`.
3. Commitea el paquete y mueve `source_commit` a ese commit. Si el pin no
   avanza, el seed falla con un archivo ausente en vez de publicar la opción.
4. Despliega la rama `itunes-store` en Render con
   `ITUNES_STORE_CATALOG_PROFILE=three_holograms`.
5. Ejecuta `POST /internal/private-storage/seed-from-github` con la cabecera
   `Authorization: Bearer <ITUNES_STORE_PRIVATE_ADMIN_TOKEN>`. El servicio
   descarga y revalida los 14 paquetes antes de publicar el manifiesto.
6. En la app, la tarjeta nueva aparece con el arte incluido en la IPA
   (`ITunesHoloElectrico`) y el título `HOLO ELECTRICO`.

El servicio también se repara solo. Cuando el catálogo almacenado deja de
cubrir el perfil, la petición del catálogo lo reconstruye en segundo plano
con un enfriamiento de 15 minutos, así que un despliegue nuevo publica las
opciones nuevas sin que nadie ejecute el seed a mano. La reconstrucción
conserva los metadatos del catálogo (nombre, categoría y generación de cada
opción) y las opciones que se subieron al servicio y que el repositorio no
lleva. Una opción cuyo paquete ya no está en el disco se descarta en vez de
publicarse con una identidad que nadie puede comprobar.

El paquete de un holograma es un *asset bundle* de Unity que reemplaza el
bundle de shaders del juego: no se puede sintetizar desde una imagen. La
imagen solo sirve para la tarjeta de la interfaz.

## Limitaciones

Un paquete que finalmente se utiliza en un dispositivo puede ser
capturado por un usuario con acceso suficiente. Esta arquitectura
dificulta su extracción desde la IPA, pero no la hace imposible.
Los bytes originales ya presentes en versiones anteriores o en el
historial público de Git no desaparecen por activar esta protección.

No se ha certificado el comportamiento en un iPhone real ni se ha
verificado la compilación de iOS en Codemagic desde este cambio.
