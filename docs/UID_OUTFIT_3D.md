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

No se infieren ranuras por el orden del array: las asignaciones explícitas de `slots` tienen prioridad, y los IDs sueltos de `clothes` se asignan solamente si el catálogo local verifica su ranura. El visor crea en SceneKit un **avatar autónomo estilizado** con seis grupos independientes de mallas para `head`, `mask`, `top`, `pants`, `shoes` y `facepaint`. Incluye un torso y piernas de geometría triangular con UV, además de cabeza, casco/gorra, máscara, mangas, bolsillos, zapatos, cordones y placas de pintura facial. Los cinco atlas UV entregados por el usuario se empaquetan dentro de `AlokModel/Textures` en formato JPEG optimizado; cada ID determina una pequeña región de muestreo, pero ninguna textura se recolorea; **no se aplica `multiply` ni `emission` sobre el OBJ original**. Cada consulta cambia los seis grupos en una sola transacción SceneKit sin reutilizar prendas del UID anterior. No hace falta importar un OBJ/GLB para compilar el visor modular: sus piezas se generan en Swift y los cinco atlas JPEG ya quedan guardados en el repositorio. `sepatu.png` no se adjuntó y, por ahora, las botas usan un recorte del atlas oscuro de pantalón. Si existe un OBJ legado en la IPA, se oculta para evitar solapamientos. El pedestal y el giro de 360 grados se mantienen con `SCNView.allowsCameraControl=false` e `isUserInteractionEnabled=false`.

La pantalla secundaria de UID de 3105 consulta el mismo backend y no simula una imagen de ropa que Games Kinbo no entrega. Los nombres del catálogo se leen del JSON empaquetado en la IPA; no se descargan desde un CDN externo.

## Cambio visual por UID

Por ejemplo, si Render entrega `head=205000070`, `mask=211000754`, `top=203001360`, `pants=204000090`, `shoes=211000168` y `facepaint=214035012`, cada ranura recibe una pieza 3D con su propia geometría y un estampado UV reproducible dependiente del ID. Las variantes se generan en Swift y se empaquetan como código fuente; no requieren archivos `.obj`, `.scn` o PNG adicionales de prendas. Si falta un ID, esa ranura recibe un estilo local por defecto. **Limitación:** el endpoint no devuelve vértices, texturas ni metadatos geométricos de las prendas originales; por ello las piezas generadas son representaciones artísticas, no una copia fiel de la ropa de Free Fire. Esto tampoco convierte automáticamente un inventario de IDs desconocidos en una asignación de ranuras sin datos de `slots`.

## Desplegar en Render

1. Crear un nuevo repositorio para el backend y subir los tres archivos de la carpeta del paquete a su raíz.
2. En Render elegir Blueprint o Web Service Python, leyendo render.yaml.
3. Agregar GAMESKINBO_API_KEY en las variables de entorno seguras.
4. Probar GET https://TU-SERVICIO.onrender.com/health (debe devolver {"status":"ok"}).
5. Probar GET https://TU-SERVICIO.onrender.com/api/player?uid=2033719139&region=BR o region=AUTO.
6. Verificar que `RENDER_BASE_URL` siga apuntando al servicio de producción ya configurado; solo editarlo si se cambia de servidor.

El backend NORMALIZA las prendas cuando Games Kinbo proporciona los IDs; no inventa datos. Una cuenta podría devolver el perfil sin lista de ropa. En AUTO se pueden lanzar varias consultas; Games Kinbo limita el número de solicitudes por plan. Usar una región explícita reduce consumo. /api/player será accesible públicamente si no se implementan restricciones adicionales, por lo que antes de producción conviene añadir autenticación y limitación de peticiones del propio backend.

## Verificación

3105: python3 scripts/validate_outfit_catalog.py ThreeOneOSFive
3106: python3 scripts/validate_outfit_catalog.py ThreeOneOSSix

El preflight está conectado al workflow Codemagic, seguido de xcodebuild. Las comprobaciones estáticas y las pruebas simuladas de FastAPI no sustituyen una compilación real de Xcode, un despliegue Render ni una prueba con la clave real. No se ha consumido la API key del usuario desde esta sesión.
