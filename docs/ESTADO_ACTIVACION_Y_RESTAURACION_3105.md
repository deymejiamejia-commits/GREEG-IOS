# Estado de activación y restauración: X-TERMINIO basado en 3105

Fecha: 17 de noviembre de 2026.

## Error corregido en el código fuente

La aplicación conservaba un diario de transacción en estado `prepared` cuando una escritura quedaba interrumpida. El método histórico `latestReceipt` devuelve tanto `applied` como `prepared` porque ambos pueden necesitar una restauración. Sin embargo, la interfaz llamaba `activeSlot` y consideraba ambos estados como **ACTIVADO**, aunque el diario `prepared` no confirma una aplicación correcta.

Cambios:
- `helpers/PatchTransaction.swift`: nuevo `isConfirmedAppliedReceipt` que exige diario compatible, identidad de transacción/proyecto concordante y estado `applied`.
- `helpers/DevicePatchService.swift`: nuevo `confirmedAppliedReceipt`, solo consulta historiales; no escribe en ninguna otra app.
- `DRTBundledPatchService.swift`: nuevo `confirmedActiveSlot` para distinguir activaciones confirmadas de operaciones pendientes de restauración. `activeSlot` se preserva para localizar diarios `prepared` al recuperar.
- `DRTExternalUI.swift`: los siete puntos de consulta de estado en personaje, hologramas y cielos usan exclusivamente `confirmedActiveSlot`.

Esto evita que una operación interrumpida sea señalada como activa **por el mero hecho de existir un diario**. Un diario `applied` sigue siendo evidencia histórica de escritura, no una comprobación en tiempo real de que un archivo externo siga intacto.

## Estados y expectativa

| Estado del diario | Se muestra como ACTIVADO | Recuperación |
| --- | --- | --- |
| `applied` | Sí, como última operación registrada | Disponible |
| `prepared` | **No** | Se conserva para intentar restauración |
| `restored` | No | Ya restaurado según el diario |
| `rolledBack` | No | Ya revertido según el diario |

## Versiones públicas solicitadas

Se registra iOS 27.0.1, 27.2 y 27.2.1 para información y diagnósticos. Esto **no** confirma acceso a contenedores de Free Fire y no equivale a compatibilidad funcional. No se modificó el motor de exploits, las rutas de juego ni los permisos del sistema. Tampoco se ha ejecutado una compilación de Xcode o una prueba en un iPhone.

## Comprobación recomendada después de compilar

1. Comprobar que la app inicia, valida la KEY y carga los tres menús.
2. Revisar que las operaciones fallidas o interrumpidas no dejen opciones verdes/doradas como si se hubieran aplicado.
3. Probar los mecanismos de copia y restauración **en un archivo de prueba propio o un contenedor autorizado**.
4. Ante errores de acceso a archivos externos, recopilar la versión/build exactos, código de error y registros desde el menú de diagnóstico.
5. Verificar por separado la firma y los permisos reales de la aplicación instalada; una IPA sin firmar no demuestra entitlements concedidos.

No se deben reportar las activaciones de Free Fire como funcionales en iOS 27 sin verificación real.
