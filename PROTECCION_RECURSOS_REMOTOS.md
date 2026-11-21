# Cliente de recursos privados — brújula 3105

Se incorporó \`DRTRemoteProtectedResources.fetch(assetID:license:deviceID:appID:)\`
en \`ThreeOneOSFive/DRTBundledPatchService.swift\`. El código compila en 3105; 3106 necesita compilación en macOS.

## Estado: preparado, NO activado en producción

Hasta desplegar la API, NO retirar los recursos antiguos ni activar rutas remotas.
El cliente aún no sustituye automáticamente el cargador \`DRTBundledPatchService\`.
Se dejó así intencionalmente para no romper el inicio de sesión ni el panel.

## Configurar en Info.plist cuando la API esté desplegada

Agregar tres claves sin secretos:

- \`BRUJULA_SECURE_ASSETS_BASE_URL\`: HTTPS del nuevo servicio Render de recursos privados (sin barra final), por ejemplo \`https://MI-SERVICIO.onrender.com\`.
- \`BRUJULA_SECURE_ASSETS_HOST\`: hostname EXACTO de Supabase (por ejemplo \`abc.supabase.co\`).
- \`BRUJULA_SECURE_ASSETS_PUBLIC_KEY_B64\`: clave **pública** Ed25519 de 32 bytes codificados en Base64.

Estos datos no son secretos. Jamás incluir \`ASSET_SIGNING_SEED_B64\`,
\`ASSET_SESSION_SECRET_B64\` o \`SUPABASE_SERVICE_ROLE_KEY\` en la app.

## Migración segura por etapas

1. Desplegar el microservicio \`secure_assets_api.py\` del repo privado DRT-IOS-KEYS.
2. Configurar el mismo servidor de licencias que usa actualmente esta IPA, preservando el formato \`key\`/\`device_id\`/\`app_id\`.
3. Crear bucket Supabase privado y subir los archivos autorizados de hologramas e imágenes. No usar bucket público.
4. Generar hashes SHA-256 y declarar IDs de recursos por aplicación en \`ASSET_CATALOG_JSON\`, sin nombres/rutas dentro de Swift.
5. Conectar la carga real de imágenes/paquetes al método \`fetch\`. Configurar la misma identidad de instalación utilizada en el login.
6. Probar licencias válidas, caducadas, revocadas, reuso entre apps, archivos alterados y red desconectada.
7. SOLO después retirar las copias antiguas \`NSDataAsset\`, el \`vaultKey\` embebido, exportaciones locales sensibles y los textos de rutas antiguas. Sin este paso, la IPA antigua se puede extraer como antes.
8. Recompilar, firmar e instalar el nuevo binario; no puede revocarse lo que ya se distribuyó.

**No confundir seguridad de contenido con autenticación de app:** una clave de licencia y un \`app_id\` enviado por el cliente se pueden falsificar si falta un sistema de atestación confiable. Verificar la compatibilidad de App Attest con el certificado/perfil real antes de exigirlo.

La UI Swift/SceneKit seguirá incluida en la IPA. Una persona con el ejecutable y los recursos descargados puede estudiar sus componentes. No existe un anticrack del 100 %.
