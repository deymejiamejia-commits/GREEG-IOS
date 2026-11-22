# VM STORE — imágenes y personalización

La marca de la aplicación visible en iOS es **VM STORE**.
El selector principal incorpora:
- Logo/título dorado VM STORE.
- Selector de 7 fondos con modo manual y rotación automática de 10 segundos.
- Inicio visual con manzanita y barra de carga.
- Holograma → Aim → Textura → Aplicar y Desactivar todo.

## Para integrar el icono exacto y los siete fondos

Sube el archivo **VM_STORE_icono_y_7_fondos.zip** a la **raíz de esta rama** de GitHub, sin descomprimirlo ni renombrarlo.

Codemagic extrae el ZIP antes de compilar y coloca las imágenes en
`Assets.xcassets`, incluido `AppIcon.appiconset/AppIcon-1024.png`.
El ZIP contiene las siete carpetas `VMStoreFondo1.imageset` hasta
`VMStoreFondo7.imageset`, además del logo.
El fondo 7 ya está recortado para no incluir el rótulo de Pinterest.
Si el ZIP falta, Codemagic avisa y compila con el icono anterior.

La app recuerda la selección manual. En el modo automático cambia cada 10 segundos.
La pantalla nueva del login todavía queda pendiente del video/imagen de referencia.

## Bot
El menú del generador de keys fue renombrado a VM STORE en
`DRT-IOS-KEYS/key_bot.py`, sin cambiar las keys ya emitidas ni el token.
Para usar **otra cuenta de bot de Telegram**, se necesita configurar su nuevo
`BOT_TOKEN` de forma privada en el servicio del bot; no ponerlo en código
ni compartirlo en chats o capturas.
