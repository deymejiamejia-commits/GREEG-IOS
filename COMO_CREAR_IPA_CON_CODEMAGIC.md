# DRT IOS EXTERNAL — IPA sin firmar con Codemagic

Este proyecto incluye `codemagic.yaml` y un esquema de Xcode compartido (`3105`) para generar una **IPA de iPhone sin firma**. Después podrás firmarla en ESign con tu certificado y perfil compatibles.

## Paso 1. Preparar el repositorio

1. Descomprime el ZIP preparado para Codemagic. Verás `codemagic.yaml`, `ThreeOneOSFive.xcodeproj`, la carpeta `ThreeOneOSFive` y los demás archivos.
2. Crea un repositorio **privado** en GitHub (por ejemplo, `DRT-IOS-EXTERNAL`).
3. Publica allí **los contenidos extraídos**, de modo que `codemagic.yaml` quede en la **raíz** del repositorio, junto a `ThreeOneOSFive.xcodeproj`. No subas únicamente el ZIP como archivo dentro del repositorio.
4. Puedes usar GitHub Desktop en Windows: **File → Add local repository → Create a repository here** (si no está inicializado), realiza un commit y pulsa **Publish repository** (marca *Keep this code private*).

## Paso 2. Configurar Codemagic

1. Abre [codemagic.io](https://codemagic.io) y conecta la cuenta de GitHub donde subiste el proyecto.
2. En **Applications**, pulsa **Add application** y elige el repositorio. Si te pregunta el tipo, escoge una aplicación iOS nativa / *Other*.
3. Utiliza la configuración del archivo `codemagic.yaml`.
4. Selecciona el workflow **DRT IOS EXTERNAL - IPA sin firmar** y la rama de tu repositorio (`main`, normalmente).
5. Pulsa **Start new build** y espera a que terminen los tres pasos: verificar, compilar y empaquetar.

**Importante:** no añadas certificado, `.p12`, `.mobileprovision`, credenciales de Apple ni un workflow de firma en Codemagic. Este flujo está diseñado para omitir la firma.

## Paso 3. Descargar la IPA

Cuando el build sea **Success**, abre el resultado y ve a **Artifacts**. Descarga:

`DRT_IOS_EXTERNAL_SIN_FIRMAR.ipa`

Es una IPA con la carpeta `Payload/3105.app`, compilada para **iPhone real** (SDK `iphoneos`), pero todavía **no instalable** porque no está firmada.

## Paso 4. Firmar con ESign

1. Copia la IPA a tu iPhone.
2. En ESign importa la IPA, tu certificado de firma y su perfil de aprovisionamiento correspondiente.
3. Firma la app usando un identificador de paquete admitido por tu perfil y comprueba el resultado.
4. Instala la IPA firmada según las opciones y requisitos de tu certificado.

El workflow actualizado **no fuerza un identificador diferente**: conserva el configurado en `ThreeOneOSFive.xcodeproj` y en `Info.plist`. Revisa que ambos coincidan con la configuración que ya probaste en tu propio dispositivo antes de compilar. El proyecto original utiliza un identificador reservado de Apple; la firma y la instalación pueden requerir ajustes según las reglas de tu certificado, y cambiarlo puede afectar funciones heredadas de 3105.

## Si Codemagic da error

- **No scheme found / scheme not shared:** confirma que `ThreeOneOSFive.xcodeproj/xcshareddata/xcschemes/3105.xcscheme` se subió a GitHub.
- **No such project / no codemagic.yaml:** pusiste los archivos dentro de una carpeta adicional. El repositorio debe tener el `.xcodeproj` y el `.yaml` directamente en la raíz, o tendrás que ajustar las rutas del script.
- **Swift compile error:** copia las líneas del paso **2 - Compilar para iPhone sin firmar**. La firma no causa errores del compilador Swift; hay que corregir el código que indique el log.
- **Signing requires a development team:** comprueba que estás usando el workflow `drt-ios-unsigned`; el build tiene `CODE_SIGNING_ALLOWED=NO`.
- **Build success pero no IPA:** revisa el paso **3 - Empaquetar Payload en IPA sin firmar** y su salida. El empaquetado exige que exista `_DerivedData/Build/Products/Release-iphoneos/3105.app`.

## Limitaciones

- No se puede compilar una IPA desde esta máquina Linux: **se ejecutará en el Mac de Codemagic**. Que el YAML sea válido no garantiza que todos los archivos Swift compilen.
- No es una IPA firmada; ESign deberá firmarla correctamente antes de instalar.
- Las funciones de parches/exploit heredadas del proyecto original pueden requerir permisos y compatibilidad que una firma ordinaria no proporciona. **Compilar y firmar no garantiza que funcionen.**

Fuentes de configuración: [Codemagic — iOS nativo](https://docs.codemagic.io/yaml-quick-start/building-a-native-ios-app/), [compilaciones sin firma](https://docs.codemagic.io/yaml-quick-start/first-signed-build/) y [configuración YAML](https://docs.codemagic.io/yaml-basic-configuration/yaml-getting-started/).
