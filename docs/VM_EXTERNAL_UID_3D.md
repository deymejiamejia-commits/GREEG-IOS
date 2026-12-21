# VM EXTERNAL — Visor de vestimenta automático por UID

Estado: implementación de consulta y presentación guardada en el repositorio;
**pendiente de compilación e inspección en iPhone**.

## Pantalla principal
1. Visor del personaje y búsqueda por UID
2. Hologramas
3. AIM
4. Cielos Mod

## Cómo opera
- El usuario escribe únicamente el UID: no selecciona región, fotos ni IDs.
- La app consulta hasta tres proveedores públicos, con regiones candidatas.
  - GET https://freefireapis.lat/GetPlayer?uid=...&region=...&images=true
  - GET https://freefirefwx-beta.squareweb.app/api/info_player?uid=...&region=...&clothes=true
  - GET https://hostfreefire-api.squareweb.app/api/info_player?uid=...&region=...&clothes=true
- Lee los IDs de inventory.clothes, profileInfo.clothes o profileInfo.clothes.ids.
- Prefiere el render del conjunto, si el proveedor lo ofrece en clothesCard
  o profileInfo.clothes.images, y lo muestra como **ROPA EQUIPADA**.
- La interfaz también muestra miniaturas por ID y permite activar
  **MODELO 3D**, que muestra al personaje base giratorio con el nuevo
  cargador GLB rigged de Alok.
- Cada imagen se cachea asociada a UID + lista concreta de IDs; no se
  muestra para cuentas con diferente UID/ropa.
- Si falla Internet o expira una imagen, se intenta actualizar usando
  otro proveedor y se utiliza la última imagen guardada **marcada como
  antigua**; el visor base 3D sigue visible y la UI no queda vacía.
- Los URLs se aceptan solo de HTTPS y de los hosts permitidos.

## Límites que deben quedar explícitos
- La imagen generada por proveedor es **2D**, no una vestimenta exacta y
  giratoria sobre el modelo SceneKit. El GLB rigged de Alok está integrado
  como *base*, pero para vestirlo en 3D hacen falta geometría/materiales de
  cada prenda autorizados y compatibles con el esqueleto.
- Las APIs públicas son de terceros y no prometen datos o imágenes
  para cualquier UID. El fallback evita que desaparezca el visor,
  pero no puede mostrar una ropa que nunca ha sido proporcionada.
- Los recursos de Free Fire pueden estar sujetos a derechos de Garena:
  verificar permiso de redistribución de modelos y texturas antes de
  publicar una IPA.
- No se alteran los archivos de Free Fire para realizar esta consulta.

## Pruebas obligatorias
1. Compilar ambas IPA con Xcode en macOS.
2. UID con imagen de atuendo: aparece ROPA EQUIPADA, IDs correctos.
3. UID con IDs y sin imagen: modelo 3D visible, IDs correctos.
4. UID cambiado: nunca conserva la imagen de otra cuenta.
5. Sin conexión: contenido guardado etiquetado, no datos falsamente actuales.
6. Volver al juego, cambiar vestimenta y pulsar ACTUALIZAR.
7. Verificar que Hologramas, AIM y Cielos Mod mantienen su orden y controles.

Hasta completar estos pasos, el estado no es 'funciona en iPhone'.
