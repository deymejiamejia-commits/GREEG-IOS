# Generador de conjuntos 3D

Usa Python 3.11 o superior e instala requirements.txt de este servicio.
Monta el mismo catálogo de solo lectura en cada instancia y configura
FREEFIRE_OUTFIT_DIR con su ruta absoluta. La carpeta predeterminada es outfits
junto a main.py. Los GLB generados son accesibles a quien tenga su URL.
Usa únicamente recursos que puedas distribuir.

Para profileInfo.avatarId igual a 7 y profileInfo.clothes igual a [11, 0, 20],
el servidor combina estos archivos de ejemplo dentro de la carpeta del catálogo.

- 7/body.glb contiene el cuerpo sin ropa fija.
- 7/11.glb contiene la primera prenda.
- 7/20.glb contiene la segunda prenda.

Exporta mallas triangulares estáticas en la misma pose, escala y origen, con
el eje Y hacia arriba y texturas integradas. Aplica los modificadores antes
de exportar. No se ajustan tallas ni se conservan animaciones. El límite es
32 MiB tanto para la suma de entradas como para el resultado.

El perfil entrega modelUrl relativa. Al solicitarla se genera el GLB y se
guardan los dos conjuntos más recientes en memoria por proceso. Si falta
alguna pieza, se usa FREEFIRE_OUTFIT_BASE_URL solo si existe un catálogo
externo configurado. En otro caso iOS muestra ROUK.

Desde la raíz ejecuta la prueba con datos sintéticos y dos camisetas.

    python -m unittest services.greeg_3105_private.test_outfit

## Catálogo ilustrativo

Desde este directorio ejecuta `python wardrobe.py nombres.json outfits/shared`.
El destino debe ser nuevo. Se aceptan diccionarios de ID a nombre y listas
con id y nombre o itemId e itemName. Revisa catalog.json antes de publicar.
El generador crea aproximaciones originales por categoría y color. Los nombres
ambiguos quedan pendientes. Los ejemplos de examples usan un maniquí común.
Si existe body.glb específico para el avatar, el servidor evita mezclarlo
con ropa del maniquí. El conjunto de ejemplo se llama conjunto.glb.
