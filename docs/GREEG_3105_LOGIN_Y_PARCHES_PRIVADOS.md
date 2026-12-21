# GREEG-IOS 3105 — protección privada y login persistente

Rama de trabajo: `feature/x-terminio-3105-vm-sync`. El proyecto
`VM-STORE-KERNAL` no se altera desde esta rama.

## Estado

- Servicio independiente de Render: `https://greeg-3105-private-patches.onrender.com`.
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

## Limitaciones

Un paquete que finalmente se utiliza en un dispositivo puede ser
capturado por un usuario con acceso suficiente. Esta arquitectura
dificulta su extracción desde la IPA, pero no la hace imposible.
Los bytes originales ya presentes en versiones anteriores o en el
historial público de Git no desaparecen por activar esta protección.

No se ha certificado el comportamiento en un iPhone real ni se ha
verificado la compilación de iOS en Codemagic desde este cambio.
