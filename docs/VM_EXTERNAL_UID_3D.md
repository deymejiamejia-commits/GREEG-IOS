# VM EXTERNAL · Atuendo automático por UID

## Funcionamiento

La pantalla presenta el **visor → Hologramas → AIM → Cielos Mod**.

Cuando se introduce un UID válido, VM EXTERNAL consulta el proveedor
`https://freefireapis.lat/GetPlayer` con `images=true`. Lee los IDs de
vestimenta entregados por `inventory.clothes`,
`profileInfo.clothes` o `profileInfo.clothes.ids`, según el formato
de la respuesta.

La primera vista muestra el **atuendo completo del personaje** si la API
generó `clothesCard` o una URL de la imagen del outfit. Esta imagen del
conjunto ya incorpora, cuando el proveedor dispone de los recursos, las
prendas equipadas por el jugador según sus IDs, como camiseta, pantalón,
calzado y accesorios.

El usuario **no tiene que elegir fotos, pasar IDs de prendas individuales
ni proporcionar mallas 3D**. Basta con introducir el UID. Los iconos de
cada ítem también se muestran debajo como referencia.

Cuando la API devuelve IDs sin la imagen completa, la app informa que
el proveedor no ha podido generar el render. **No coloca iconos de ropa
sobre el avatar base ni simula que este lleva prendas que no se ven**.
Se conserva el modelo 3D original y giratorio en el selector opcional
`MODELO BASE 3D`. Ese modelo es independiente del render 2D del outfit.

El botón `ACTUALIZAR ROPA` solicita un refresh del perfil y la imagen
actual. La app vuelve a consultar al abrirse después de cierto tiempo.

## Límite técnico

Los IDs son identificadores, no geometría, imágenes ni texturas de ropa.
Para visualizar las prendas **sin recursos 3D locales** se utiliza
`clothesCard`, que el proveedor genera a partir de los IDs y de su
catálogo de recursos. Si el proveedor no genera la tarjeta de vestimenta
o deja de funcionar, no existe información visual suficiente para
reproducir la ropa exacta únicamente a partir de los números.

La API es pública/no oficial y su disponibilidad y cobertura pueden cambiar.
No se modifica la ropa de una cuenta de Free Fire: únicamente se muestra su
apariencia consultada en el visor de VM EXTERNAL.

## Verificación necesaria

Comprobar en un iPhone real con un UID propio:
1. Resultado de `inventory.clothes` y/o `profileInfo.clothes.ids`.
2. Render `clothesCard` correcto.
3. Cambiar la ropa dentro del juego, pulsar `ACTUALIZAR ROPA` y comprobar
   que la imagen refleja el cambio.
4. Confirmar que el selector `MODELO BASE 3D` sigue girando normalmente.

Estos pasos requieren una compilación iOS exitosa; guardarlos en GitHub
no equivale a una prueba realizada.
