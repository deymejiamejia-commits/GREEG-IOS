ALOK 3D PARA DRT IOS EXTERNAL

Alok.dae fue convertido del FBX binario proporcionado en esta conversación.
Incluye 7 mallas trianguladas y sus coordenadas UV; los seis JPEG
se enlazan mediante las conexiones material-textura del archivo FBX.

IMPORTANTE: El FBX original NO contiene huesos/armature en su lista de objetos.
Este recurso es un modelo estático, no un avatar animado ni intercambiable
por prendas arbitrarias. No se han inventado prendas o modelos.

INSTALACIÓN EN XCODE:
1. Descomprime esta carpeta.
2. Arrastra la carpeta Alok_SceneKit a ThreeOneOSFive en Xcode.
3. Marca "Copy items if needed" y selecciona el target de la app.
4. Usa "Create folder references" (carpeta azul) para conservar rutas.
5. Comprueba que Alok.dae y 1.jpeg ... 6.jpeg se copien al bundle.
6. Ejecuta en iPhone y verifica textura, orientación, escala y cámara.

El código de DRTCharacterPreviewStore intenta cargar automáticamente
Alok_SceneKit/Alok.dae desde el bundle y permite restaurar el respaldo.

La API por UID entrega IDs de ropa si el proveedor los expone, pero
no se dispone de mallas correspondientes a todos esos IDs.
