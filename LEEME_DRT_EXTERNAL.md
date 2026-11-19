# DRT IOS EXTERNAL · Edición roja (diseño de referencia)

Proyecto **3105** original con una nueva capa de presentación.

## Licencias de un solo iPhone

- Las nuevas keys siguen el formato **`DRT EXTERNAL IOS XXXXX`**; al validarlas, la app envía la KEY y un identificador del teléfono guardado en el **Keychain de iOS** con protección `ThisDeviceOnly`.
- El servidor liga cada key al primer iPhone que la use. Si se intenta abrir en otro, la app muestra **«Esta KEY ya está vinculada a otro iPhone»**.
- El administrador puede liberar la key para un cambio de teléfono desde el bot con **`/reset KEY`**. La siguiente validación vuelve a vincularla.
- **Hay que desplegar el servidor nuevo y recompilar esta versión de la IPA juntos**; el servidor rechazará las versiones antiguas que no manden `device_id`.
- Se guarda en el servidor únicamente una huella SHA-256 del identificador del teléfono. Este mecanismo no es una prueba de hardware inalterable: una app manipulada puede falsificar el identificador.
- **Persistencia de sesión (nueva):** al verificar una KEY válida se guarda en el Keychain y se conserva una marca de comprobación reciente. Si vuelves a abrir la app en las siguientes 24 horas, se muestra el personaje inmediatamente y se comprueba la KEY en segundo plano; un timeout temporal de Render ya no te devuelve al login. Una KEY revocada, vencida o eliminada del servidor sigue siendo rechazada cuando este responde. Tras 24 horas sin validación exitosa, se requiere conexión para revalidar al abrir.
- **Importante:** guardar la sesión no repara keys borradas del servidor. Para impedir que Render Free pierda la base SQLite es obligatorio desplegar el backend actualizado con `DATABASE_URL` apuntando a una base PostgreSQL externa persistente (por ejemplo, Neon).

## Nuevo icono de la aplicación

- El icono que aparece en la pantalla de inicio del iPhone ahora utiliza el logo **DRT IOS EXTERNAL** cromado con rayos rojos de la referencia aportada.
- La versión cuadrada conserva el texto y el aspecto metálico, centrados sobre fondo negro. Se preparó en **1024 × 1024 píxeles, RGB sin transparencia**, formato apto para el recurso universal de Xcode.
- No se modificaron las pantallas internas ni los siete patches por este cambio de icono.

## Actualización: hologramas y recursos protegidos

- En **••• → HOLOGRAMA ARMAS** aparece la pantalla de Goku con **HOLOGRAMA PABLO ESCOBAR** y **HOLOGRAMA EL MENCHO**. La voz anuncia «HOLOGRAMA ACTIVADO» únicamente después de que el motor confirme la operación.
- **BALAS MÁGICAS** y **DRAG** ahora están en el panel principal del personaje, junto a HEAD/NECK/CHEST; ya **no** aparecen en Holograma armas. HEAD/NECK/CHEST/MAGIC/DRAG forman un grupo que comparte el archivo de avatar; PABLO/MENCHO forman otro grupo que comparte el archivo de shaders. Solo hay una opción activa por grupo, pero puede coexistir una de cada grupo.
- Los siete paquetes están dentro de `Assets.car` como recursos cifrados, no en una carpeta `DRTPatches` visible al abrir la IPA con WinRAR. En ejecución, se descifran y se importan a la biblioteca interna de Parches de 3105.
- **Límite:** la clave para descifrarlos viaja dentro del ejecutable. Esto impide extraer fácilmente los `.3105` como archivos sueltos, pero no protege frente a ingeniería inversa ni frente a alguien que pueda acceder a los datos internos de la app. Para mayor protección se necesitaría entregar los paquetes desde un servidor autorizado después de validar la KEY.
- Las animaciones repetidas de brillo respetan «Reducir movimiento» y se detienen cuando la app está inactiva para reducir el uso de recursos. Esto **no garantiza** eliminar todo tirón del juego ni de los componentes originales de 3105.
- No se modificó el identificador de bundle ni el código original de acceso. Los nuevos parches siguen pendientes de prueba real en el iPhone.

## Cambios realizados

- Login sin logo ni los dos recuadros superiores «DRT IOS» / «EXTERNAL», con el fondo Tony restaurado en alta resolución / «THE WORLD IS YOURS», contraste y saturación **y nitidez** mejorados, y **una sola tarjeta de cristal eléctrico rojo con esquinas curvas** en la parte inferior. El fondo original también se conserva en los recursos.
- Los rayos rojos cubren de **borde a borde toda la tarjeta de login** (sin segundo marco interior), y los campos KEY/UID conservan una superficie roja más oscura y legible. El botón **ENTER** sigue con su forma de placa dorada biselada y rayos dorados intensos; se reforzaron la saturación, la nitidez y el brillo pulsante.
- Al aceptar una KEY, **no aparece el texto «ACCESO CONCEDIDO» debajo de ENTER**; el iPhone anuncia «DRT External, mejor external del momento» mediante voz sintética en español. Los errores de KEY siguen siendo visibles.
- Verificación real de KEYs en `https://drt-ios-keys.onrender.com/api/validate` mediante POST JSON `{ "key": "DRT EXTERNAL IOS Q7M2K", "device_id": "UUID-DEL-IPHONE" }`.
- Las credenciales secretas de Telegram/Render **no** están incluidas en el proyecto; la KEY del usuario se guarda en el Keychain de iOS.
- Panel **DRT IOS EXTERNAL**, título grande, grueso y de alto contraste, con blanco metálico y rojo eléctrico brillante. El personaje central ahora usa **la fotografía JPG exacta** proporcionada por el usuario, sin modificarla, sin recolorearla ni reemplazar su rostro, ropa o pose. Se escala proporcionalmente, sin filtros de saturación/contraste; el fondo puede quedar recortado horizontalmente por el ancho del iPhone, sin recortar al personaje. Permanecen el escenario rojo y las placas **HEAD**, **NECK** y **CHEST** con líneas técnicas. Se añadieron abajo dos botones rojos **BALAS MÁGICAS** y **DRAG** con el mismo mecanismo de activación del motor 3105.
- Se retiró el giro por ocho vistas aproximadas de IA: **una única fotografía frontal no contiene vistas reales posteriores**, y se respeta la petición de mostrar al personaje exactamente como en la foto. Las ocho imágenes anteriores se conservan como recursos históricos pero no se muestran en la nueva pantalla.
- Al completar correctamente una operación, el iPhone anuncia **por voz** «HEAD ACTIVADO» (o el estado correspondiente). Un segundo toque restaura la copia de seguridad y anuncia «DESACTIVADO». Se eliminó el aviso emergente visual y la etiqueta inferior «Desliza para girar». La app tiene **soporte para siete grabaciones exactas personalizadas** (seis botones y el mensaje de login) en el catálogo de recursos (`NSDataAsset`); si falta alguna, utiliza voz sintética española de tono digital. El vídeo de referencia `OPCION.MP4` dura solo ~2 segundos y no contiene las siete frases independientes necesarias para reproducirlas literalmente con ese timbre. No se ha clonado su voz.
- Se retiró completamente la etiqueta **v3.1.0.5**; el menú superior derecho ahora tiene **tres puntos** en vez de una raya.
- Los tres puntos muestran **una sola opción: «Holograma armas»**. La anterior pantalla de ID no es accesible desde ese menú (su código heredado permanece en el proyecto pero ya no está enlazado).
- El código heredado de consulta por UID puede seguir incluido en el proyecto original, pero **no sustituye automáticamente la nueva fotografía fija** en el panel principal.
- Se incorporaron siete archivos `.3105` suministrados por el usuario, empaquetados como recursos cifrados en el catálogo de assets. Al abrir el panel se importan a la biblioteca local de **Parches** de 3105 si todavía no están.
- Cada botón utiliza el motor de 3105: al activar, aplica su paquete mediante `DevicePatchService.apply` y guarda un respaldo transaccional. Al pulsarlo otra vez, restaura el respaldo mediante `DevicePatchService.restore`. **No son señales en memoria; son reemplazos de archivo con reversión**.
- **Exclusividad por grupo:** HEAD/NECK/CHEST/MAGIC/DRAG modifican exactamente el mismo archivo de `com.dts.freefireth`; PABLO/MENCHO modifican otro distinto. Al cambiar de opción dentro de un grupo se restaura primero el parche anterior. No se fuerza una restauración si el archivo objetivo cambió posteriormente.
- **No se verificó aún la aplicación real**: depende de que 3105 pueda resolver y escribir el contenedor de Free Fire en el iPhone, de los permisos disponibles y de que los parches proporcionados correspondan a la versión instalada. El video es ilustrativo, no demuestra efectos en el juego.
- Elementos SwiftUI responsivos con `GeometryReader`, `ScrollView`, medidas proporcionales, safe areas y tamaño máximo en pantallas grandes.
- Las pantallas originales de 3105 permanecen en el proyecto fuente, pero **ya no aparecen en el menú de tres puntos**, que únicamente abre Holograma armas.
- El onboarding preexistente de 3105 aparece después de validar una KEY, si no se había completado.

## Abrir en Xcode

1. Abre `ThreeOneOSFive.xcodeproj` en **Xcode** (Mac).
2. En **Signing & Capabilities**, usa un Team y un identificador de bundle compatible con tu certificado. Cambiar el bundle ID puede afectar funciones dependientes del proyecto original; verifícalo antes de firmar.
3. Selecciona un simulador iPhone (SE 3, 13 mini, 15/16, Pro Max) y ejecuta.
4. Comprueba el inicio de sesión con una KEY válida generada por tu bot, y luego los tres interruptores.
5. Para generar una IPA, compila y archiva con un entorno de firma iOS válido. **Este ZIP es fuente Xcode, no es una IPA firmada.**

Si deseas **una IPA sin firmar usando Codemagic** para firmarla después con ESign, el proyecto ya incluye `codemagic.yaml` y el esquema compartido `3105`. Sigue las instrucciones detalladas en `COMO_CREAR_IPA_CON_CODEMAGIC.md`.

## Voz de referencia de OPCION.MP4

La grabación corta proporcionada permite identificar una referencia de timbre, pero **no convierte palabras nuevas a esa voz**. Para reproducir exactamente esa voz, hay que recibir y añadir las grabaciones correspondientes (no se incluyen voces clonadas):

| Frase que se escucha | Nombre de Data Set en Assets.xcassets |
| --- | --- |
| HEAD ACTIVADO | `DRTVoiceHeadActivado` |
| HEAD DESACTIVADO | `DRTVoiceHeadDesactivado` |
| NECK ACTIVADO | `DRTVoiceNeckActivado` |
| NECK DESACTIVADO | `DRTVoiceNeckDesactivado` |
| CHEST ACTIVADO | `DRTVoiceChestActivado` |
| CHEST DESACTIVADO | `DRTVoiceChestDesactivado` |
| DRT External, mejor external del momento | `DRTVoiceLogin` |

Cuando se entreguen esos audios, crear siete **Data Sets** con esos nombres y colocar la grabación de cada frase dentro. El programa ya los busca y reproduce automáticamente, con voz sintética de respaldo si faltan.

## Compatibilidad

- El objetivo original declara **iOS 16.0+**.
- Retrato en iPhone. La composición se adapta a ancho y altura, pero aún debe probarse en simuladores/dispositivos reales antes de distribuir.
- No se pudo compilar aquí con Xcode (no hay macOS/Xcode disponible en este entorno). Se revisó el código, la estructura del proyecto y la integridad del ZIP; es imprescindible compilar y probar en Xcode antes de firmar o distribuir.
- No incluye garantía de compatibilidad del exploit original de 3105 en cada versión de iOS.

## Importante para tus KEYS

El servidor que ya configuraste usa SQLite. Si corre en **Render Free** sin disco o base de datos externa persistente, **puede perder las KEYS al reiniciar o redesplegarse**. Resuelve el almacenamiento persistente antes de vender acceso.

## Archivos editados o nuevos

- `ThreeOneOSFive/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` — nuevo logo rojo y plateado como icono de inicio de la app.
- `ThreeOneOSFive/DRTExternalUI.swift` — nuevo login, validación y panel adaptable.
- `ThreeOneOSFive/App.swift` — presenta el login antes de la pantalla original, manteniendo el onboarding.
- `ThreeOneOSFive/Info.plist` — nombre visible de la app.
- `ThreeOneOSFive.xcodeproj/project.pbxproj` — añade archivo Swift al target y cambia el nombre visible.
- `ThreeOneOSFive/Assets.xcassets/DRTTonyBackground.imageset` — fondo Tony original de la referencia (también se conserva el render alternativo).
- `ThreeOneOSFive/Assets.xcassets/DRTCharacterCenter.imageset` — personaje negro/dorado frontal en alta resolución.
- `ThreeOneOSFive/Assets.xcassets/DRTOriginalCharacter.imageset/character-original.jpg` — fotografía JPEG recibida, copiada bit a bit, mostrada en el panel principal sin filtros.
- `ThreeOneOSFive/Assets.xcassets/DRTTurn0.imageset` a `DRTTurn7.imageset` — recursos históricos de ocho ángulos aproximados, ya no utilizados para el personaje principal.
- `ThreeOneOSFive/Assets.xcassets/DRTRedArena.imageset` — escenario rojo con humo y plataforma de neón.
- `ThreeOneOSFive/Assets.xcassets/DRTGokuEnergy.imageset` — ilustración nueva de Goku y rayos para la vista de ID.
- `ThreeOneOSFive/Assets.xcassets/DRTLightningRedCard.imageset`, `DRTLightningRedField.imageset` y `DRTLightningGoldButton.imageset` — texturas originales de rayos rojos para tarjetas/campos y dorado para acciones, generadas para esta revisión; las texturas azules previas permanecen en recursos pero no se usan en estos formularios.
- `ThreeOneOSFive/Assets.xcassets/DRTTargetHead.imageset`, `DRTTargetNeck.imageset`, `DRTTargetChest.imageset` — iconos PNG de alta definición de calavera, calavera con señal de cuello y camisa, usados dentro de las placas de activación redondeadas.
- `ThreeOneOSFive/Assets.xcassets/DRTVault*.dataset` — siete recursos cifrados, en lugar de la carpeta `DRTPatches` dentro de la IPA.
- `ThreeOneOSFive/DRTBundledPatchService.swift` — descifra y valida los siete paquetes, los importa a Parches y controla su aplicación exclusiva por grupo y restauración.

No se alteraron `exploit/`, `kexploit/` ni el motor transaccional original de 3105; la integración utiliza sus API existentes.
