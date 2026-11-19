# Auditoría de compatibilidad iOS 27 para X-TERMINIO

Fecha de revisión: 17 de noviembre de 2026. Esta auditoría es un registro de evidencia, **no una certificación de acceso o funcionamiento en hardware**.

## Objetivo

Diferenciar entre (a) arrancar la interfaz, (b) reconocer la versión de iOS, (c) acceder al contenedor de una aplicación y (d) completar una operación de escritura con verificación y respaldo. Las cuatro condiciones son distintas.

## Evidencias comprobadas

- X-TERMINIO, rama `feature/gregg-hack`: `App.swift` permite arrancar la interfaz en iOS 16 o posterior. `helpers/SupportPolicy.swift` conserva restricciones para rutinas de acceso avanzado. Las versiones públicas iOS 27.0.1, 27.2 y 27.2.1 **no están verificadas** por la lógica avanzada actual.
- `DevicePatchService.swift` usa `ContainerStore.resolveAppContainerPath(bundleID:)` para localizar el contenedor. Cuando falla, devuelve `PatchPackageError.targetAppUnavailable`. Por eso ver el menú no implica tener acceso al juego.
- X-TERMINIO y `YangJiiii/3105` comparten versiones idénticas (SHA de Git) de `KernelExploit.swift`, `ContainerStore.swift` y `PatchTransaction.swift` (revisión del 17-11-2026).
- Los ZIP aportados de 3105 son empaquetados de aplicaciones compiladas, no fuentes de Xcode. Se excluyó deliberadamente `3105_2.1_1791064556.ipa`, por petición del usuario.
- Al inspeccionar los ejecutables de los ZIP aportados: las variantes 2.1 contienen la cadena `AirLift`, pero no `worse_query`; la variante 2.2 beta2 build16 contiene cadenas `worse_query`, `com.apple.security.application-groups`, `27.0.1` y `27.2.1`. **Las cadenas no prueban que esas funciones se ejecuten correctamente.**
- El proyecto derivado de código fuente abierto [QuinnTang74/3106](https://github.com/QuinnTang74/3106) publica una arquitectura y una política de compatibilidad diferentes para iOS 27. Su documentación declara el requisito de firmar con una capacidad App Groups para ese backend. No se ha importado su código de acceso.
- El flujo `codemagic.yaml` de X-TERMINIO produce una IPA **sin firmar**. Su firma posterior y las capacidades reales del perfil deben verificarse separadamente.

## Lista de comprobación para pruebas legítimas

1. Registrar iOS exacto y número de build del dispositivo de prueba, y distinguir versión de la aplicación de versión de iOS.
2. Comprobar el identificador de la app, la firma y las capacidades habilitadas en el perfil instalado; una IPA sin firmar no acredita sus permisos finales.
3. Confirmar que la aplicación objetivo está instalada sin confundir este hecho con permiso para abrir su contenedor.
4. Revisar los mensajes `MHA-C2` y los códigos de error sin compartir rutas privadas, identificadores sensibles ni bases de datos.
5. Verificar operaciones únicamente sobre archivos propios o compartidos mediante mecanismos autorizados; conservar copia de respaldo y comprobar la restauración.
6. No marcar HEAD, NECK, CHEST, DRAG u otras opciones como activas si no se confirma la escritura y el estado real del cambio.

## Estado

- Interfaz iOS 16+: habilitada.
- Reconocimiento informativo de iOS 27: posible.
- Escritura en contenedores privados de otras aplicaciones en iOS 27.0.1/27.2/27.2.1: **no demostrada ni habilitada por esta auditoría**.
- Compilación y pruebas de X-TERMINIO en esos dispositivos: **pendientes**.

## Licencias

El código original 3105 se publica bajo GPL-3.0 y contiene avisos sobre componentes de terceros. 3106 también declara GPL-3.0. Las redistribuciones modificadas deben respetar las licencias y avisos aplicables.

## Implementado en X-TERMINIO tras comparar 3106 (17-11-2026)

- `ThreeOneOSFive/views/SettingsView.swift`: diagnóstico visible desde el menú principal, datos exactos del sistema y build, estado de interfaz frente a acceso avanzado, prueba de escritura/lectura en un fichero temporal **del contenedor propio** y exportación de resumen sin rutas de terceros.
- `ThreeOneOSFive/DRTExternalUI.swift`: entrada al diagnóstico desde el menú de tres puntos; botón para copiar errores; preserva código Cocoa/POSIX cuando aparece; no declara éxito si la operación de archivos falla.
- `codemagic.yaml`: informa los metadatos del ejecutable empaquetado y recuerda que la IPA generada no tiene firma ni permisos de distribución.
- El proyecto Xcode conserva `CODE_SIGN_ENTITLEMENTS = ""` para la construcción sin firmar. No se ha configurado un App Group autorizado. La capacidad debe corresponder a una identidad y un perfil válidos; añadirla como texto no concede permisos.
- Las pantallas KEY, HEAD/NECK/CHEST/DRAG, hologramas, cielos y la lógica de copias de seguridad de X-TERMINIO se conservan sin modificación en esta fase.
- **No se han importado los componentes de evasión del aislamiento del sistema del repositorio 3106.** El acceso y la modificación de archivos privados de Free Fire en iOS 27.0.1/27.2/27.2.1 siguen sin verificarse.

## Evidencia del proyecto 3106

El README de `QuinnTang74/3106` declara iOS 27.0 a 27.3 beta 1 y una arquitectura de acceso distinta. La versión 3.2.6 (17-11-2026) documenta mejoras de reporte de errores, comprobación real de escritura y recuperación ante fallos. Su documentación señala que el backend de iOS 27 necesita capacidades App Groups en la firma efectiva.

Estas afirmaciones son del proyecto de referencia: **no son resultados de pruebas hechas a X-TERMINIO**. No se ha compilado con Xcode ni probado en un iPhone físico desde esta sesión.

## Retorno a la base 3105: versiones públicas solicitadas

- El objetivo vuelve a ser **X-TERMINIO basado en 3105**, rama `feature/gregg-hack` de `Externos-me-`. No se traslada el motor 3106 ni se modifica el repositorio `X-TERMINIO` basado en 3106.
- `helpers/SupportPolicy.swift` reconoce informativamente iOS **27.0.1**, **27.2** y **27.2.1** mediante `isIOS27PublicTestVersion`; `App.swift`, `views/SettingsView.swift` y `DRTExternalUI.swift` muestran diagnósticos específicos.
- `supportsApplication` ya permitía abrir la interfaz desde iOS 16; esta mejora **no amplía los permisos del sistema**.
- El motor de parches y las rutinas de acceso avanzado no se modificaron. Su comprobación `isSupported` sigue limitada a las versiones para las que el código original declara soporte.
- Es **incorrecto** interpretar reconocimiento de iOS como éxito de acceso, activación de HEAD/NECK/CHEST/DRAG/hologramas/cielos o compatibilidad de archivos. Se requieren comprobaciones reales en un dispositivo y operaciones que cuenten con permisos autorizados.
- No se ha recompilado la IPA ni efectuado pruebas físicas en iOS 27.0.1, 27.2 o 27.2.1 desde este trabajo.
