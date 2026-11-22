# VM EXTERNAL · Visor estable y datos de ropa por UID

## Diseño actual

La pantalla se organiza así:

1. **Visor de personaje 3D y UID**
2. **Hologramas**
3. **AIM**
4. **Cielos Mod**

El visor siempre conserva el personaje base en SceneKit; se puede girar
aunque el proveedor externo no responda. Introducir un UID válido hace
que la app consulte únicamente los identificadores de las prendas
(`images=false`). Lee listas numéricas desde `inventory.clothes`,
`profileInfo.clothes` y `profileInfo.clothes.ids`.

La última consulta válida se guarda localmente por UID. Cuando el proveedor
no responde, el visor permanece visible y la interfaz indica que los datos
son guardados, no actuales. El botón permite consultar de nuevo y la vista
se actualiza al volver a primer plano.

## Limitación fundamental

**Los IDs identifican prendas, pero no incluyen su aspecto visual.**

Este código **no viste todavía al modelo 3D con camisas, pantalones,
zapatos u otros cosméticos exactos**, porque no hay un catálogo de
recursos visuales del juego asociado a cada ID ni mallas adaptadas
al modelo. El visor muestra el modelo original y, por separado,
la lista de IDs de prendas de la cuenta.

Para representar fielmente las prendas hará falta un catálogo autorizado
`ID -> recurso visual` (modelo/textura/material compatible) o
un servicio que produzca una representación de la apariencia.
Ninguno puede inferirse de los números solos.

No es posible garantizar disponibilidad permanente de la API ni
compatibilidad automática con futuros ítems. El enfoque ID-first
evita que fallen descargas de imágenes; mantener el último resultado
y el visor base evita que una falla de red deje la pantalla vacía.

## Pruebas pendientes

- Compilar una IPA de ambas ramas para iOS y ejecutar en iPhone.
- Introducir UID válido, confirmar los IDs mostrados y guardados.
- Desconectar la red y confirmar que no se cierra el visor.
- Volver a conectar, actualizar y comprobar que marca datos recientes.
- No afirmar que un modelo lleva la ropa visualmente hasta completar
  el catálogo de recursos asociados a IDs.

El flujo de parches y los servidores de licencias son independientes
y no se modifican en esta tarea.
