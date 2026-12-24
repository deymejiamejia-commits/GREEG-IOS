# Resistencia a manipulación y respuesta a incidentes

**Aplicación:** 3105. **Ámbito:** servicio privado Render, Supabase Storage y compilación protegida.

## Defensas activadas

- Cada descarga y consulta del catálogo sigue requiriendo una key vigente y el identificador de dispositivo, validado por el servidor existente de licencias.
- Un control compartido en PostgreSQL limita solicitudes por origen, licencia, descarga y catálogo; una comprobación firmada pasa por el puente privado de Supabase.
- El rate limiter local sigue activo si el servicio de cuotas no responde, para no dejar inutilizable una key legítima por una caída temporal de telemetría.
- Las firmas Ed25519, nonces y prevención de replay del puente privado no cambian.
- El registro de eventos \`vmstore_security_alerts\` y el resumen \`vmstore_security_incident_summary\` son privados: anon y authenticated no tienen acceso.
- Los eventos de keys rechazadas, incompatibilidad de dispositivo y cuotas excedidas quedan seudonimizados.
- Los dispositivos previamente autorizados se registran de manera seudónima y se genera alerta si una licencia aparece en varios dispositivos en 24 horas.
- Cada compilación protegida inspecciona archivos de paquetes, rutas incrustadas y bibliotecas conocidas de instrumentación. La IPA final genera un manifiesto de integridad SHA-256 para comparación con el artefacto confiable.
- El flujo de distribución actual genera una **IPA sin firma**. Un manifiesto de hash no acredita identidad de Apple ni bloquea por sí mismo una IPA re-firmada.

## Respuesta ante incidentes

1. Consultar en el SQL Editor de Supabase como administrador:
   \`SELECT * FROM public.vmstore_security_incident_summary ORDER BY last_seen DESC;\`
2. Examinar solo los registros necesarios de \`public.vmstore_security_alerts\`: no exportar ni publicar los identificadores seudonimizados.
3. Si una key se comprometió, **revocarla en el sistema de licencias**. Las solicitudes de paquetes se validan de nuevo en cada uso, por lo que el bloqueo surte efecto a partir de la siguiente comprobación.
4. Si existe una extracción masiva, establecer \`VM_SECURITY_LOCKDOWN=1\` en el servicio **específico** de Render y verificar su despliegue. Esto suspende temporalmente los accesos protegidos de esa app; restaurar a \`0\` solo después de remediar.
5. Rotar la firma de Render-Supabase cambiando primero la lista de claves públicas confiables del puente, después los secretos en Render y finalmente retirando las claves antiguas.
6. Conservar los hashes de los artefactos de Codemagic, logs de rechazo saneados y el registro del incidente; nunca compartir los secretos privados.
7. Auditar en el iPhone login, key revocada, descarga, atajos ACTiVAR/APAGAR y restauración de recibos tras cualquier cambio de seguridad.

## Notificaciones externas

El servidor permite configurar \`VM_SECURITY_ALERT_WEBHOOK_URL\` (HTTPS) y \`VM_SECURITY_ALERT_WEBHOOK_TOKEN\` para enviar alertas sin datos sensibles. **Destino configurado:** el webhook privado `https://vm-store-keys.onrender.com/internal/security-alert` remite los avisos al chat `TELEGRAM_OWNER_ID` del bot VM STORE. Los tokens de autenticación están únicamente en las variables de Render, con uno independiente por aplicación. El envío de prueba fue confirmado por el receptor. Las alertas también se registran en Supabase. Si se pierde la configuración, los avisos externos dejarán de llegar, pero conservarán su registro privado.

## Protección y límites

- Las cuotas distribuidas están activas en modo productivo en los servicios configurados. Si Supabase no responde, se conserva el límite local por instancia.
- Los hashes de release deben compararse contra el manifiesto original conservado en Codemagic; ni el hash ni la ofuscación impiden por sí solos la modificación del ejecutable.
- Requiere pruebas de IPA en dispositivo real. La implementación de Apple App Attest sigue pendiente de identidad, certificados y firmado válidos.
- Los archivos que llegan al teléfono siguen siendo accesibles para procesos con control suficiente del dispositivo. La arquitectura reduce la extracción trivial desde una IPA, no garantiza invulnerabilidad.
