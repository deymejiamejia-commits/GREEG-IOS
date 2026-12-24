# Auditoría comparativa de las IPA 3105 y X-TERMINIO

Fecha: 2026-11-17. Esta nota registra únicamente datos observados mediante lectura estática de las IPA proporcionadas por el usuario. No sustituye una prueba funcional en un iPhone.

## IPA estudiadas

| IPA | Versión CFBundle | Build | Ejecutable (bytes) | 27.0.1 | 27.2 / 27.2.1 | Marcadores relevantes |
| --- | --- | --- | ---: | --- | --- | --- |
| `3105-2.1-beta2-crack-by-jvztxn.ipa` | 2.1 | 2 | 19.771.976 | Sin coincidencia literal | Referencia 27.2, no 27.2.1 | `bad_query`, `MCMActivateContainerPath` |
| `3105-2.1-beta6-build8.18-public-unsigned.ipa` | 2.1 | 8.18 | 18.674.704 | Sin coincidencia literal | Referencia 27.2, no 27.2.1 | `bad_query`, `MCMActivateContainerPath` |
| `3105-2.2-beta2-build16-unsigned-LC.ipa` | 2.2 | 16 | 12.948.976 | Referencia literal | Referencias literales a las dos | `worse_query`, `bad_query`, `application-groups` |

Se excluyó deliberadamente `3105_2.1_1791064556.ipa` porque el usuario indicó no utilizarla.

## Hechos confirmados

1. Las tres IPA contienen ejecutable precompilado con `CFBundleExecutable=3105` y `MinimumOSVersion=16.0`.
2. En estos paquetes no se encontraron archivos fuente Swift ni proyecto Xcode. La IPA 2.2 contiene referencias binarias de versiones iOS 27 públicas y símbolos/cadenas relacionadas con `worse_query`; las 2.1 no contienen la cadena literal `worse_query`.
3. Ningún paquete inspeccionado incluye `embedded.mobileprovision` ni carpeta `_CodeSignature`. Esto impide comprobar en esas IPA las capacidades de la firma *realmente instalada* en el iPhone. La cadena `application-groups` en el ejecutable NO equivale a tener concedido ese entitlement.
4. La presencia de cadenas de texto no acredita que una función se haya ejecutado exitosamente, ni que cambie archivos privados de aplicaciones de terceros. El comportamiento puede depender de firma, versión/build exacto, dispositivo y permisos.
5. La rama `feature/gregg-hack` conserva su sistema de menús, KEY, opciones y rutas del 3105. En iOS 27.0.1, 27.2 y 27.2.1 se reconoce la versión para diagnósticos, pero el acceso avanzado no se marca como confirmado.

## Consecuencias prácticas

- El paquete 2.2 beta 2 es la referencia de comparación más relevante para estudiar diferencias entre versiones, **no** un parche binario que pueda copiarse directamente al proyecto Xcode.
- Añadir los números de versión al archivo `SupportPolicy.swift` **no otorga permisos** para modificar contenedores de otras apps.
- El camino verificable es compilar y firmar la app legítimamente, revisar en el producto firmado los entitlements efectivamente concedidos y ejecutar diagnósticos de lectura/escritura sobre ubicaciones autorizadas. Los permisos de una app no pueden presumirse por cadenas del ejecutable.
- No se ha comprobado activación/desactivación de HEAD/NECK/CHEST/DRAG/hologramas/cielos en Free Fire con esta rama.
- La auditoría no implementa elusión de protecciones de iOS, acceso a contenedores privados ni evasión de defensas del juego.

## Pruebas reproducibles de metadatos

En un equipo propio se pueden listar los paquetes con `unzip -l archivo.ipa`, extraer `Payload/3105.app/Info.plist` y leer su versión con `plutil`. La firma y sus permisos deben inspeccionarse sobre la aplicación **después de firmarla**, no inferirse de una IPA `unsigned`.

## Conservación de base

Se mantiene la base 3105 en `deymejiamejia-commits/Externos-me-`, rama `feature/gregg-hack`. El repositorio separado basado en 3106 no participa de esta auditoría.
