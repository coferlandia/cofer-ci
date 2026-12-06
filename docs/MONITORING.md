# Monitoreo

## Watchdog

El timer ejecuta cada cinco minutos:

```bash
sudo systemctl status coferlandia-ci-watchdog.timer --no-pager
```

Comprueba:

- Docker del host;
- `runner-01`, `runner-02`, `runner-03` y `runner-04` (Gate);
- `docker-ci-01`, `docker-ci-02` y `docker-ci-03`;
- healthchecks y reinicios;
- respuesta de los tres Docker CI;
- filesystem raíz;
- filesystem CI;
- asignación física de la imagen sparse de CI en los logs de storage telemetry;
- estado remoto opcional de los cuatro runners.

La salud local y la disponibilidad remota son controles distintos. Un contenedor puede estar `healthy` porque `Runner.Listener` está vivo y, al mismo tiempo, GitHub puede reportar ese runner como `offline`. El watchdog usa el estado remoto para detectar ese caso.

## Configuración

```bash
sudo nano /etc/coferlandia-ci-watchdog.env
sudo chmod 600 /etc/coferlandia-ci-watchdog.env
```

Telegram:

```env
TELEGRAM_BOT_TOKEN=
TELEGRAM_CHAT_ID=
```

GitHub:

```env
GITHUB_MONITOR_TOKEN=
GITHUB_SCOPE_TYPE=org
GITHUB_OWNER=coferlandia
GITHUB_REPOSITORY=
```

Los nombres remotos se toman de `.env`.

Para que el watchdog pueda detectar y recuperar un runner remotamente `offline`, `GITHUB_MONITOR_TOKEN` debe permitir consultar los self-hosted runners del scope configurado.

El watchdog utiliza el valor completo como token Bearer, sin asumir longitud ni formato. Los tokens de instalación de GitHub Apps emitidos desde octubre de 2026 pueden superar los 500 caracteres. El archivo de monitoreo debe conservar permisos `0600`; si se utiliza un token de instalación de una hora, su renovación debe resolverse fuera de este script.

## Self-healing de listeners

Valores por defecto:

```env
RUNNER_OFFLINE_CHECKS_BEFORE_RESTART=2
RUNNER_RESTART_COOLDOWN_SECONDS=1800
```

La política es deliberadamente conservadora:

1. un primer chequeo `offline` sólo incrementa el contador del runner;
2. al alcanzar la cantidad configurada de chequeos consecutivos, el watchdog verifica que el contenedor esté `running`, `healthy` y sin `Runner.Worker` activo;
3. si cumple esas condiciones, reinicia únicamente el listener afectado (`runner-01` a `runner-04`);
4. nunca reinicia los `docker-ci-01` a `docker-ci-03` por un problema exclusivamente remoto del listener;
5. después de un reinicio automático queda una recuperación pendiente; mientras el runner siga `offline` no se realizan reinicios repetidos;
6. cuando GitHub vuelve a reportarlo `online`, se limpia el incidente y queda habilitada una futura recuperación, respetando el cooldown.

El estado por runner se persiste bajo `/var/lib/coferlandia-ci-watchdog/`, por lo que un nuevo ciclo del timer conserva contadores, cooldown y recuperaciones pendientes.

## Recuperación coordinada de almacenamiento

Además del self-healing remoto, el watchdog evalúa headroom del filesystem CI antes de registrar el resto de la salud:

```env
STORAGE_RECOVERY_COOLDOWN_SECONDS=900
```

- si se alcanza presión agresiva o se compromete `CI_STORAGE_MIN_FREE_GIB`, solicita un único `recover-storage.sh --pressure` por ciclo;
- si el uso está en emergencia y hay listeners localmente degradados/restarting, eleva el intento a `--emergency`;
- el coordinator toma el lock global y los leases existentes; el watchdog no ejecuta prunes directamente;
- un resultado insuficiente queda persistido y no genera reinicios repetidos durante el cooldown;
- si un listener conserva su marker de pausa, el self-healing remoto no lo reinicia;
- después de una recuperación local exitosa, cuando `GITHUB_MONITOR_TOKEN` está configurado, el mismo ciclo comprueba que los runners afectados vuelvan a `online`; si siguen offline quedan en estado de verificación pendiente, no en un nuevo restart automático.

La recuperación de emergencia exitosa y la insuficiente/fallida generan mensajes diferenciados. El journal del coordinator conserva snapshots before/after de uso, bytes libres/reserva, tamaño físico de la imagen sparse y `docker system df` de cada DinD.

## Telemetría de almacenamiento

Cada ejecución del watchdog registra una línea sin secretos con:

```text
Storage telemetry: host=<porcentaje> ci=<porcentaje> image_physical=<tamaño>
```

`image_physical` es la asignación real del archivo sparse y debe interpretarse junto con `df` del filesystem CI. El cleanup diario de trim registra además bytes físicos antes/después; el volumen que `fstrim` declara descartado no equivale por sí solo a bytes recuperados en el host.

Consulte:

```bash
sudo journalctl -u coferlandia-ci-watchdog.service -n 100 --no-pager
sudo journalctl -u coferlandia-ci-cleanup.service -n 100 --no-pager
sudo ./scripts/status.sh
```

## Paridad de los runners pesados

La salud del watchdog sigue siendo un control de disponibilidad y seguridad, no un benchmark. Para investigar falsos RED de latencia o antes de una campaña sensible a performance, ejecute manualmente:

```bash
sudo bash scripts/compare-heavy-runners.sh
```

El comparador sólo corre con los tres heavy runners idle y bajo sus leases, y devuelve evidencia relativa de configuración, cgroups, storage y PostgreSQL. No se ejecuta desde el timer del watchdog para no introducir carga periódica ni competir con jobs reales. Consulte [TROUBLESHOOTING.md](TROUBLESHOOTING.md) para interpretar `OK`, `SLOW` y comparaciones incompletas.

## Pruebas

```bash
sudo ./scripts/test-telegram.sh
sudo systemctl start coferlandia-ci-watchdog.service
sudo systemctl status coferlandia-ci-watchdog.service --no-pager
sudo journalctl -u coferlandia-ci-watchdog.service -n 100 --no-pager
```

## Estado interactivo

Para incluir el archivo de monitoreo protegido con `chmod 600`, ejecute:

```bash
sudo ./scripts/status.sh
```

Muestra los siete contenedores, recursos, filesystem CI, tamaño físico/aparente de la imagen sparse, almacenamiento interno de cada daemon y, si `GITHUB_MONITOR_TOKEN` está configurado, el estado remoto de los cuatro runners.
