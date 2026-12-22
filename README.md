# Nido — app

Cliente Flutter para administrar tu servidor y tu red local desde casa.
Necesita el servicio [`nido-server`](https://github.com/Auralix-Studio/nido-server) corriendo en el servidor.

## Pestañas

- **server**: recursos en tiempo real (CPU, RAM, temperatura, discos, red), reinicio y apagado.
  Desde `TOOLS`: gráficas (1 h a 7 días), horarios, copias de seguridad y sesiones abiertas.
- **services**: servicios systemd y contenedores Docker. Toca uno para iniciar/detener/reiniciar, ver logs o fijarlo (`pin()`); si un servicio fijado se cae, genera una alerta.
- **network**: quién está conectado ahora, quién se ha visto y qué dispositivos son nuevos. Toca uno para ponerle nombre, tipo y marcarlo como conocido.
- **alerts**: historial de eventos (dispositivo nuevo, servicio caído, intentos de acceso).

## Primer uso

1. Conecta el móvil al WiFi de casa.
2. Abre la app: busca el servidor sola. Si no lo encuentra, entra en `configure_network()` y escribe la IP y el puerto (8443).
3. Introduce el PIN que definiste al instalar el servidor.
4. En **network**, pulsa `trust_all()` para marcar como conocidos los dispositivos actuales. A partir de ahí, cualquiera que aparezca saldrá como `NEW`.

## Encender el servidor

Si está apagado, la app muestra `wake_server()` (Wake-on-LAN). Necesita la MAC
del servidor: se guarda sola al conectarse, o escríbela en `SERVER_MAC`. El móvil
debe estar en la WiFi de casa y el servidor tener Wake-on-LAN activado
(`scripts/enable-wol.sh` en `nido-server`).

Desde fuera de casa también funciona si configuras un relé; ver "Encenderlo desde
fuera de casa" en el README de `nido-server`.

## Seguridad

- `APP_LOCK` (en la configuración de red) pide huella, rostro o el bloqueo del móvil al abrir la app y tras un minuto en segundo plano.
- `sessions` lista los dispositivos con acceso y permite cerrar el de un móvil perdido.
- En el primer login se fija el certificado del servidor; si luego cambia, la app se niega a conectar por la red local.
- Al cerrar sesión, el token se anula también en el servidor.

## Compilación

El ID de la aplicación es `dev.auralix.nido`. Para firmar con tu propia clave crea
`android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`);
sin él se usa la firma de depuración.

```bash
flutter pub get
flutter build apk --release
```

El APK queda en `build/app/outputs/flutter-apk/app-release.apk`.
