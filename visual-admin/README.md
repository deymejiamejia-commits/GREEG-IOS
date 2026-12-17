# Editor visual independiente

Publicar solo index.html, style.css y app.js. El directorio schema.sql documenta la migración, no debe servirse como parte del sitio.

El panel administra exclusivamente imágenes JPG, PNG y WebP de Inicio, Hologramas y Login. Cada publicación crea una revisión inmutable; restaurar crea otra revisión. No toca licencias, parches, recursos de juegos, BOLSA ni servicios ya existentes. El cliente solo lee el último registro (intervalo 30 segundos en primer plano) y conserva el fondo original si no existe configuración. Las imágenes son públicas; no subir datos sensibles. Las imágenes antiguas se conservan para restauración y consumen espacio.

## Configuración

- Aplicar schema.sql una sola vez al proyecto previsto, si la migración no está aplicada.
- En Authentication > Users, crear una cuenta propia con contraseña fuerte. El administrador del proyecto debe añadir su UUID en public.itunes_visual_admins. No concederlo a otros usuarios. La cuenta no obtiene permisos sobre ninguna tabla anterior por esta migración.
- La clave incluida en app.js y en Swift es la clave publicable de Supabase, no una clave de servicio. RLS limita las escrituras a miembros de la lista. No sustituirla por service_role.
- Render Static Site: branch itunes-store, rootDir visual-admin, buildCommand: mkdir -p dist && cp index.html style.css app.js dist/, publishPath dist.
- Compilar una nueva IPA para que lea la configuración. Las versiones anteriores no leen estos campos.

## Verificación

Comprobar con un usuario no autorizado que se deniega el acceso al editor y la escritura; con el administrador autenticado, publicar una imagen por pantalla y verificar que se descarga en el iPhone. Luego restaurar una revisión y probar sin red. No implica control remoto del dispositivo ni distribución de IPA.
