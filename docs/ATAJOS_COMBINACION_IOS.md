# Atajos VM EXTERNAL — GUARDAR / ACTIVAR / APAGAR

## Selección
1. Abre la app, valida la key y entra en la pantalla principal.
2. Elige un holograma, por ejemplo **HOLOGRAMA TOCINO**.
3. Elige un AIM, por ejemplo **DRAG**, y toca **CON ANTENA**.
4. Pulsa **GUARDAR SELECCIÓN**. Se guarda en el iPhone, en la instalación actual de esta app.
5. Guardar NO modifica archivos del juego ni ejecuta la activación.

Al volver a abrir la app se restaura la selección. Se conservan todos los efectos y botones originales fuera de esta pantalla.

## Atajos
Después de instalar la nueva IPA y abrir la app una vez:
1. En **Atajos > + > Añadir acción**, busca tu app (VM EXTERNAL / VM STORE).
2. Elige **ACTIVAR combinación guardada**, y pon al atajo el nombre **ACTIVAR**.
3. Crea otro con **APAGAR combinación guardada**, y llámalo **APAGAR**.
4. Para el tercero, crea **ABRIR FREE FIRE**, añade **Abrir app** y selecciona **Free Fire**. No presupone un esquema URL privado de Garena.

ACTIVAR y APAGAR solicitan ejecutarse en segundo plano sin llevar VM EXTERNAL al frente. En iOS 26+ usan `supportedModes = .background` y mantienen `openAppWhenRun = false` para versiones anteriores. Si la operación requiere permiso sobre un contenedor externo que iOS no concede, falla sin afirmar éxito; no se garantiza una modificación del juego en segundo plano. 
*ACTIVAR* intenta ejecutar solamente la combinación guardada mediante el mecanismo de parches existente, sin abrir la interfaz.
*APAGAR* intenta restaurar solamente las ranuras guardadas si siguen activas, sin abrir la interfaz.
Si iOS no permite acceder al contenedor externo, se muestra un error y NO se declara éxito.
No funciona como una inyección sobre el juego: la ejecución en segundo plano no otorga acceso adicional a archivos de Free Fire. Mantén los tres botones del menú de Atajos; solo la acción ABRIR FREE FIRE abre el juego.

## Bolita flotante AssistiveTouch
Ve a **Ajustes > Accesibilidad > Tocar > AssistiveTouch** y actívalo.
En **Personalizar menú principal**, elige tres posiciones y, si aparecen al final de las acciones disponibles, asigna los atajos **ABRIR FREE FIRE**, **ACTIVAR** y **APAGAR**.
En algunas versiones o configuraciones puede ser necesario asignarlos a *Pulsación única*, *Doble pulsación* o *Pulsación larga*, o usar **Tocar atrás** en Accesibilidad > Tocar.
Estos cambios del sistema se hacen manualmente en el teléfono; la app no puede cambiar el menú de AssistiveTouch por sí misma.

## Seguridad
- No se guardan rutas privadas ni datos del juego: solo los identificadores validados de dos opciones.
- La selección persiste tras cerrar o actualizar la app (no tras desinstalar).
- No se cambia el motor HEAD / NECK / CHEST, ni sus verificaciones de integridad.
- El atajo de ACTIVAR requiere key vigente; APAGAR puede restaurar sin key activa para recuperar el original.
- La implementación no permite evadir el sandbox de iOS.
