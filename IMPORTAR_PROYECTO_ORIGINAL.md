# Integración del proyecto Swift original

Este repositorio contiene la información decompilada de una IPA. El proyecto compilable de Xcode está en el repositorio privado **EXTERNAL-GREGG**, rama **main**.

El flujo manual **Importar proyecto Swift de main al repositorio decompilado** importa sus archivos sin borrar los decompilados. No repara ni recupera automáticamente el código original perdido: conserva los archivos Swift que ya existen en `EXTERNAL-GREGG/main`.

## Antes de ejecutar (una sola vez)

1. Crea un token personal **fine-grained** en GitHub que tenga acceso **solo** al repositorio `deymejiamejia-commits/EXTERNAL-GREGG`. Asigna permiso **Contents: Read-only**; no hacen falta permisos de escritura para ese repositorio.
2. En este repositorio (`GREEG-IOS-HACK`) abre **Settings → Secrets and variables → Actions → New repository secret**.
3. Nombre: `ORIGEN_MAIN_READ_TOKEN`. Valor: el token que acabas de crear. **No lo publiques en archivos ni lo envíes por chat.**
4. Abre **Actions → Importar proyecto Swift de main al repositorio decompilado → Run workflow → main → Run workflow**.
5. El proceso revisa que no haya colisiones y copia los archivos del proyecto Swift de `EXTERNAL-GREGG/main` encima de la estructura actual, conservando `app/`, `headers/`, `info/`, `swift/` y `DECOMPILATION-NOTES.txt`.
6. El flujo crea un commit en `main`. Comprueba el resultado en **Actions** y después compila el proyecto de Xcode.

**Nota de permisos:** el flujo omite únicamente `.github/workflows/ios.yml` del origen porque GitHub Actions no autoriza crear ese workflow con su token. Se importan los otros 392 archivos versionados, incluidos Swift, el proyecto Xcode, imágenes, videos y recursos. Este workflow de importación permanece intacto.

**Importante:** el ZIP decompilado incluye binarios, metadatos y encabezados; no incluye los cuerpos de todas las funciones Swift. La transferencia no garantiza por sí sola compatibilidad con versiones concretas de iOS ni reproduce automáticamente el comportamiento del ejecutable original.
