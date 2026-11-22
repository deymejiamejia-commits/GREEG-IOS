# UID y ropa de Free Fire — API única de Render (22/11/2026)

## Arquitectura

iPhone (3105 / 3106) → Render HTTPS /api/player → Games Kinbo GET /ff-info/get con x-api-key.

La clave NUNCA se almacena en iOS ni en GitHub. Se configura en Render exclusivamente como variable de entorno GAMESKINBO_API_KEY. El paquete FastAPI entregado contiene main.py, requirements.txt y render.yaml.

Documentación oficial: https://api.gameskinbo.com/documentation

## Configurar ambas aplicaciones

Editar SOLO la constante en la parte superior del archivo UI principal:

    private let RENDER_BASE_URL = "https://gameskinbo-ff-backend.onrender.com"

- 3105/main: ThreeOneOSFive/DRTExternalUI.swift
- 3106/feature/x-terminio-ui: ThreeOneOSSix/ContentView.swift

La URL de producción ya está fijada en ambas ramas, sin /api/player ni barra final. No hace falta editarla antes de compilar.

La aplicación hace GET a RENDER_BASE_URL + /api/player?uid=UID&region=REGION, timeout 12 segundos. El UID se valida de 8 a 12 dígitos ASCII antes de la solicitud. Regiones: AUTO, LAT, SAC, BR, US, NA, IND, BD, SG, ID, TH, PK. El backend convierte LAT en SAC para Games Kinbo (su código documentado).

Respuesta del servidor:
- success: boolean
- uid: string
- nickname: string
- region: string
- clothes: array de enteros
- slots: head/mask/top/pants/shoes/backpack/facepaint/accessory, valor entero o null
- error: string o null

No se infieren ranuras por orden del array. El renderizador aplica primero recursos de ropa 3D reales si existen. Si faltan, aplica variaciones de color a los materiales/submallas EXISTENTES de Alok, según IDs y slots recibidos, sin fabricar geometría demo. El catálogo contiene 47 entradas de nombres/IDs, pero sus campos scene, node, texture y baseNode están vacíos para las prendas: estas variaciones NO reproducen los modelos originales de Free Fire. Los tintes preservan las texturas base y se restauran al cambiar UID. SCNView mantiene allowsCameraControl=false, isUserInteractionEnabled=false y giro continuo de 360 grados sobre Y junto al pedestal. Se eliminaron bloques demo y consultas a proveedores gratuitos.

La pantalla secundaria de UID de 3105 consulta el mismo backend y no simula una imagen de ropa que Games Kinbo no entrega. Los nombres del catálogo se leen del JSON empaquetado en la IPA; no se descargan desde un CDN externo.

## Cambio visual por UID

Para el UID 2033719139, los seis IDs que devuelve Render se aplican sobre las ranuras head, mask, top, pants, shoes y facepaint. El aplicador VMAlokMaterialVariants intenta localizar piezas/materiales etiquetados; si la malla OBJ no trae etiquetas anatómicas, usa colores estables derivados de los IDs sobre las superficies que ya forman Alok. Cuando hay un único material, su tono resulta del conjunto de slots para que una actualización nunca deje un material estático por no tener seis submallas. No se crea un modelo de prenda que no esté en el repositorio.

## Desplegar en Render

1. Crear un nuevo repositorio para el backend y subir los tres archivos de la carpeta del paquete a su raíz.
2. En Render elegir Blueprint o Web Service Python, leyendo render.yaml.
3. Agregar GAMESKINBO_API_KEY en las variables de entorno seguras.
4. Probar GET https://TU-SERVICIO.onrender.com/health (debe devolver {"status":"ok"}).
5. Probar GET https://TU-SERVICIO.onrender.com/api/player?uid=2033719139&region=BR o region=AUTO.
6. Copiar la URL base real en RENDER_BASE_URL de las dos aplicaciones y volver a compilar.

El backend NORMALIZA las prendas cuando Games Kinbo proporciona los IDs; no inventa datos. Una cuenta podría devolver el perfil sin lista de ropa. En AUTO se pueden lanzar varias consultas; Games Kinbo limita el número de solicitudes por plan. Usar una región explícita reduce consumo. /api/player será accesible públicamente si no se implementan restricciones adicionales, por lo que antes de producción conviene añadir autenticación y limitación de peticiones del propio backend.

## Verificación

3105: python3 scripts/validate_outfit_catalog.py ThreeOneOSFive
3106: python3 scripts/validate_outfit_catalog.py ThreeOneOSSix

El preflight está conectado al workflow Codemagic, seguido de xcodebuild. Las comprobaciones estáticas y las pruebas simuladas de FastAPI no sustituyen una compilación real de Xcode, un despliegue Render ni una prueba con la clave real. No se ha consumido la API key del usuario desde esta sesión.
