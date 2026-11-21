# Protección de paquetes privados en 3105

## Estado del código

- Hologramas: Morado, Celeste, Cuadros, Neblusa, Tocino y Pablo Escobar.
- Aimbots/controles: Head, Neck, Chest, Balas Mágicas y Drag.
- Cielos: Mia Khalifa, Scarface y Cartas.
- Todos estos paquetes se solicitan por `DRTRemoteProtectedResources.fetch` y pasan por validación de licencia, firma Ed25519 y SHA-256.
- Los recursos binarios heredados de estas funciones, incluidas las vistas previas de hologramas/cielos, se retiraron de los Assets de la rama actual.
- La clave AES original y el cargador `bundledPackage` fueron retirados del código actual, junto con la exportación offline de los paquetes protegidos.
- La restauración de un parche activo se permite sin descargar otro paquete.

## Configuración

Las tres opciones públicas de `Info.plist` ya están configuradas:
`BRUJULA_SECURE_ASSETS_BASE_URL`, `BRUJULA_SECURE_ASSETS_HOST`,
`BRUJULA_SECURE_ASSETS_PUBLIC_KEY_B64`. No introducir las claves secretas de Render en el repositorio.

En el servidor Render debe cargarse `ASSET_CATALOG_JSON` con las **23 entradas por app**.
Subir antes al bucket privado los 11 recursos adicionales del ZIP
`recursos_aimbots_y_cielos.zip` dentro de `ARCHIVOS_PARA_SUBIR/`.
Los 12 anteriores ya se comprobaron en Supabase. Las 23 rutas deben existir
antes de considerar lista la nueva versión.

El despliegue del backend y la prueba `/health` solo prueban arranque. Se deben
hacer pruebas reales con licencias válidas y revocadas, un archivo con hash
incorrecto y activación/restauración en iPhone para verificar el sistema.

En 3105 los recursos de cielos están autorizados por el motor remoto, aunque el menú público actual sigue centrado en controles y hologramas.

## Advertencias

No hay anticrack absoluto: los binarios de iOS son analizables y los recursos
ya descargados/escritos pueden recuperarse en dispositivos comprometidos.
Las claves y archivos antiguos continúan en versiones anteriores de Git y
en IPAs ya distribuidas. Para protección de identidad de app contra copias,
se requiere firma legítima y atestación compatible (por ejemplo App Attest).
La autenticación solo por `device_id` y `app_id` suministrados por el cliente
no confirma que el cliente sea una IPA original.
