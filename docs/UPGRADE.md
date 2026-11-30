# Actualización de una instalación existente

Este procedimiento cubre la actualización genérica desde 0.2.x/0.3.x hasta la topología 0.4.x de tres runners pesados y un Gate liviano independiente. Las referencias a topologías anteriores se mantienen sólo para identificar y migrar instalaciones existentes.

## Aplicabilidad

Este documento describe el procedimiento del **producto** para instalaciones que
se administran directamente desde este checkout.

La VM **CoferlandiaOne no se actualiza con este procedimiento**. Su autoridad de
desired state, pin exacto, rollout, rollback y evidencia live reside en
[`coferlandia/coferlandia_data/docs/CI_RUNBOOK.md`](https://github.com/coferlandia/coferlandia_data/blob/main/docs/CI_RUNBOOK.md).

En CoferlandiaOne:

- no ejecute `git pull` ni checkout manual en
  `/home/ubuntu/docker-projects/coferlandia-ci-runner` para desplegar;
- no use `scripts/update.sh` como mecanismo de rollout;
- no reconcilie el stack con un `docker compose up` ad-hoc;
- use exclusivamente la revisión aprobada en `coferlandia_data/ci/cofer-ci.env`
  y el controlador host `scripts/cofer-ci-rollout.sh`.

## Objetivo

Actualizar el paquete operativo sin perder:

- `/srv/coferlandia-ci`;
- registros y credenciales existentes cuando la topología persistente sea compatible;
- workspaces y cachés persistentes;
- almacenamiento Docker CI reutilizable cuando corresponda.

No vuelva a registrar runners que ya aparecen correctamente en GitHub salvo que la migración de topología lo requiera o exista evidencia explícita de corrupción de credenciales.

## 1. Confirmar que no haya jobs en ejecución

Antes de reemplazar archivos:

```bash
gh api /orgs/coferlandia/actions/runners \
  --jq '.runners[] | select(.name | startswith("coferlandia-ci")) | "\(.name) status=\(.status) busy=\(.busy)"'
```

Los runners existentes deben estar `busy=false`.

También puede comprobar workers locales de la topología 0.3.x:

```bash
docker exec coferlandia-ci-runner-01 pgrep -af 'Runner.Worker' || true
docker exec coferlandia-ci-runner-02 pgrep -af 'Runner.Worker' || true
docker exec coferlandia-ci-runner-03 pgrep -af 'Runner.Worker' || true
docker exec coferlandia-ci-runner-04 pgrep -af 'Runner.Worker' || true
```

## 2. Diagnosticar el estado instalado antes de usar Compose

Desde el directorio operativo actual:

```bash
cd ~/docker-projects/coferlandia-ci-runner

cat VERSION 2>/dev/null || true
docker compose config --services

docker ps --format 'table {{.Names}}\t{{.Status}}'
```

Si existen los contenedores 0.3.x, compruebe además sus labels Compose:

```bash
docker inspect -f '{{.Name}} -> {{index .Config.Labels "com.docker.compose.service"}}' \
  coferlandia-ci-runner-01 \
  coferlandia-ci-runner-02 2>/dev/null || true
```

Clasifique la instalación antes de seguir:

- **0.3.x coherente**: el Compose y los contenedores describen `runner-01`, `runner-02`, `docker-ci-01`, `docker-ci-02`.
- **Estado mixto**: el Compose local muestra sólo `runner` y `docker-ci`, pero los contenedores activos pertenecen a `runner-01`, `runner-02`, `docker-ci-01`, `docker-ci-02`.
- **0.2.x pura**: tanto archivos como contenedores pertenecen a la topología antigua de un runner y un Docker CI.

En un estado mixto, **no ejecute `docker compose up`, `down`, `start`, `stop` ni `restart` desde el directorio antiguo**.

En una 0.2.x pura tampoco asuma que las credenciales del único runner pueden reutilizarse directamente como `runner-01`/`runner-02`: la migración cambia la topología persistente. Conserve `/srv/coferlandia-ci` como backup, pero registre la topología 0.3.x mediante el procedimiento normal si no existen ya los directorios y registros independientes `runner-01` y `runner-02`.

## 3. Respaldar sólo los archivos operativos

El almacenamiento persistente no se mueve ni se borra.

```bash
cd ~/docker-projects
mv coferlandia-ci-runner \
   "coferlandia-ci-runner.backup-$(date +%Y%m%d-%H%M%S)"
```

Conserve la ruta del backup para recuperar `.env` y facilitar rollback.

Para una instalación 0.2.x pura, haga también un inventario de `/srv/coferlandia-ci` antes de crear la topología nueva:

```bash
sudo find /srv/coferlandia-ci -maxdepth 2 -mindepth 1 -printf '%M %u:%g %p\n' | sort
```

## 4. Instalar el paquete nuevo

Con Git:

```bash
cd ~/docker-projects
gh repo clone coferlandia/cofer-ci coferlandia-ci-runner
cd coferlandia-ci-runner
```

O extraiga el ZIP de la versión publicada en ese mismo directorio.

Antes de ejecutar Compose:

```bash
cat VERSION
docker compose config --services
```

La topología esperada es:

```text
docker-ci-01
runner-01
docker-ci-02
runner-02
docker-ci-03
runner-03
runner-04
```

## 5. Recuperar y revisar `.env`

Copie el `.env` del backup:

```bash
cp ../coferlandia-ci-runner.backup-YYYYMMDD-HHMMSS/.env .env
```

Revise que existan o queden correctamente resueltos:

```env
RUNNER_URL=https://github.com/coferlandia
RUNNER_01_NAME=coferlandia-ci-01
RUNNER_02_NAME=coferlandia-ci-02
RUNNER_03_NAME=coferlandia-ci-03
RUNNER_04_NAME=coferlandia-ci-gate
RUNNER_04_LABELS=coferlandia-ci-gate
RUNNER_LABELS=coferlandia-ci,docker
RUNNER_GROUP=Default
CI_STORAGE_ROOT=/srv/coferlandia-ci
CI_STORAGE_SIZE=80G
DIND_CPUS=0.75
```

No copie tokens de registro temporales a `.env`.

Valide:

```bash
./scripts/check-prerequisites.sh
docker compose config >/tmp/coferlandia-ci-compose.yml
```

### Política preventiva de almacenamiento

Las revisiones con storage hygiene agregan defaults opcionales. Una instalación existente funciona con los defaults embebidos aunque todavía no los tenga en `.env`, pero se recomienda declararlos explícitamente para que la política operativa sea visible:

```env
RUNNER_CLEANUP_LEASE_WAIT_SECONDS=120
HOST_CLEANUP_LEASE_WAIT_SECONDS=0
CI_TRIM_INTERVAL_HOURS=24
PACKAGE_CACHE_RETENTION_DAYS=7
PACKAGE_CACHE_MAX_GIB_PER_RUNNER=2
TOOLCACHE_MAX_GIB_PER_RUNNER=4
WORKSPACE_IDLE_RETENTION_HOURS=24
WORKSPACE_MAX_GIB_PER_RUNNER=4
DIND_MAX_GIB_PER_RUNNER=6
```

El cambio también mueve `TMPDIR/TMP/TEMP` de cada listener a `/cache/tmp` y añade `flock` a la imagen del runner. Con los cuatro runners idle, después de actualizar el checkout:

```bash
sudo ./scripts/install-host.sh
sudo ./scripts/install-systemd.sh
sudo ./scripts/cleanup.sh --dry-run
docker compose up -d --build
sudo ./scripts/verify-installation.sh
```

`install-host.sh` crea los directorios `cache-XX/tmp` sin tocar registros ni credenciales. La reconstrucción del runner es necesaria para garantizar `flock`; no use `docker compose down -v`.

## 5.1 Ampliar almacenamiento histórico de 45 GiB

Las instalaciones creadas antes de este ajuste pueden conservar un loopback de 45 GiB aunque el archivo `.env` nuevo declare 80 GiB. `install-host.sh` no agranda automáticamente un filesystem existente.

Con todos los runners idle y suficiente espacio libre en el host:

```bash
sudo systemctl stop coferlandia-ci-watchdog.timer coferlandia-ci-cleanup.timer
docker compose stop
sudo umount /srv/coferlandia-ci
sudo truncate -s 80G /var/lib/coferlandia-ci.img
sudo e2fsck -f /var/lib/coferlandia-ci.img
sudo resize2fs /var/lib/coferlandia-ci.img
sudo mount /srv/coferlandia-ci
docker compose up -d
sudo systemctl start coferlandia-ci-watchdog.timer coferlandia-ci-cleanup.timer
df -h /srv/coferlandia-ci
```

No reduzca el archivo con `truncate`. Antes de ampliar, compruebe que el filesystem que contiene `/var/lib/coferlandia-ci.img` pueda absorber el crecimiento dejando margen operativo al host.

## 6. Reconciliar los contenedores con el Compose nuevo

### 6.1 Estado mixto o 0.3.x existente

Compruebe primero qué contenedores existen:

```bash
docker compose ps -a
```

Si la instalación existente tiene 01/02 registrados, primero amplíe el filesystem CI si corresponde, ejecute `sudo ./scripts/install-host.sh` para crear las estructuras 03 y 04 y registre sólo los runners faltantes con `./scripts/register-runners.sh`. Después reconcilie el stack sin borrar almacenamiento:

```bash
docker compose up -d --build
```

### 6.2 Instalación 0.2.x pura

Si no existen los directorios persistentes independientes de 0.3.x, no fuerce la reutilización del registro único antiguo. Prepare la estructura nueva y registre los cuatro runners con los scripts actuales:

```bash
sudo ./scripts/install-host.sh
./scripts/register-runners.sh
```

Mantenga el almacenamiento 0.2.x respaldado hasta completar la validación. La migración de caches o workspaces antiguos es opcional y no debe incluir archivos de credenciales del runner entre topologías distintas.

En todos los casos, **no ejecute `docker compose down -v`**. Los directorios bajo `/srv/coferlandia-ci` son persistentes y deben conservarse hasta cerrar la migración.

## 7. Reinstalar systemd desde el directorio nuevo

Las unidades contienen la ruta absoluta del proyecto, por lo que deben regenerarse después de reemplazar el directorio operativo:

```bash
sudo ./scripts/install-systemd.sh
```

Verifique:

```bash
systemctl list-timers 'coferlandia-ci-*' --all
systemctl is-enabled coferlandia-ci-watchdog.timer
systemctl is-enabled coferlandia-ci-cleanup.timer
```

## 8. Configurar monitoreo remoto y self-healing

Revise:

```bash
sudo nano /etc/coferlandia-ci-watchdog.env
sudo chmod 600 /etc/coferlandia-ci-watchdog.env
```

Configuración recomendada:

```env
GITHUB_MONITOR_TOKEN=
GITHUB_SCOPE_TYPE=org
GITHUB_OWNER=coferlandia
RUNNER_OFFLINE_CHECKS_BEFORE_RESTART=2
RUNNER_RESTART_COOLDOWN_SECONDS=1800
```

El token debe permitir leer los runners del scope configurado. Sin ese token, el watchdog conserva controles locales pero no puede detectar el caso `Runner.Listener` vivo + runner remoto `offline`.

## 9. Validación posterior

Ejecute con `sudo` para que pueda leer `/etc/coferlandia-ci-watchdog.env`:

```bash
sudo ./scripts/status.sh
sudo ./scripts/verify-installation.sh
```

Confirme también directamente:

```bash
gh api /orgs/coferlandia/actions/runners \
  --jq '.runners[] | select(.name | startswith("coferlandia-ci")) | "\(.name) status=\(.status) busy=\(.busy) labels=\([.labels[].name] | join(","))"'
```

Los cuatro runners deben aparecer `online` y, sin jobs activos, `busy=false`.

## 10. Prueba de reboot

Una vez validados los controles anteriores:

```bash
sudo reboot
```

Después del arranque:

```bash
cd ~/docker-projects/coferlandia-ci-runner
sudo ./scripts/status.sh
sudo ./scripts/verify-installation.sh
```

Los cuatro runners deben regresar `online/Idle` sin re-registro manual.

## 11. Rollback

Si el paquete nuevo presenta un problema antes de borrar o transformar almacenamiento persistente:

1. detenga únicamente los contenedores creados por la versión nueva;
2. renombre el directorio nuevo;
3. restaure el backup del directorio operativo;
4. reinstale las unidades systemd desde el directorio restaurado sólo si esa versión es compatible con la topología activa.

No restaure una versión cuyo `compose.yml` describa `runner`/`docker-ci` únicos sobre una topología activa `runner-01`/`runner-02`. En ese caso use el backup sólo para recuperar configuración y diagnosticar; no ejecute Compose desde él.

## Criterio de éxito

La actualización queda cerrada cuando:

- el directorio operativo y `VERSION` corresponden a la misma versión;
- `docker compose config --services` muestra los siete servicios;
- los siete contenedores están healthy;
- los cuatro runners están `online` en GitHub;
- watchdog y cleanup están habilitados;
- el watchdog tiene monitoreo remoto configurado;
- un reboot completo recupera los cuatro runners sin intervención manual.


## Comprobación específica del runner Gate

La topología vigente incluye `runner-04` como listener liviano exclusivo para jobs de agregación/Gate. No tiene Docker-in-Docker y usa la etiqueta `coferlandia-ci-gate`.

Si el Gate aún no está registrado en una instalación parcialmente migrada, complete únicamente el registro faltante:

```bash
sudo ./scripts/install-host.sh
./scripts/register-runners.sh
docker compose up -d runner-04
sudo ./scripts/verify-installation.sh
```

En GitHub deben quedar visibles tres runners pesados con `coferlandia-ci,docker` y un cuarto runner con `coferlandia-ci-gate`. Los workflows de Gate sólo deben usar esta última etiqueta.
