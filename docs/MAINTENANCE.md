# Mantenimiento y limpieza

## Estado

```bash
./scripts/status.sh
docker compose ps
docker compose logs --tail=200 runner-01 runner-02 runner-03 runner-04
```

`status.sh` informa el uso del filesystem CI y el tamaño físico/aparente de `CI_STORAGE_IMAGE`. En una imagen sparse, el tamaño aparente puede seguir siendo 80 GiB aunque el consumo físico sea mucho menor.

## Contrato de seguridad

La limpieza normal distingue tres estados de runner: `idle`, `busy` y `unknown`. Sólo `idle` autoriza borrados. Un error al consultar Docker, un contenedor ausente o cualquier estado ambiguo se trata como `unknown` y el ciclo se omite.

La recuperación de emergencia no cambia esa semántica ni convierte `unknown` en `idle`. Cuando el filesystem verificado ya está en `DISK_EMERGENCY_PERCENT` y un listener está localmente `restarting`/unhealthy, usa evidencia independiente: estado del contenedor, `docker top` para descartar `Runner.Worker`, contenedores activos del DinD aislado y, cuando `GITHUB_MONITOR_TOKEN` está configurado, el campo remoto `busy` del runner. Si no puede probar `job_state=safe`, sólo puede podar imágenes/build cache que Docker confirme no referenciados; workspace, caches del runner y listener quedan intactos. Cuando prueba `safe`, pausa el listener, vuelve a validar DinD ya sin carrera de asignación y recién entonces habilita reclaim destructivo de datos regenerables.

El host y los hooks pre/post-job comparten un lock por runner en `cache-XX/.cleanup.lock`. El cleanup del host toma el lease sin esperar; el pre-job puede esperar hasta `RUNNER_CLEANUP_LEASE_WAIT_SECONDS` (120 s por defecto). Esto evita que GitHub inicie un checkout mientras el host está eliminando datos regenerables.

Nunca se borran automáticamente `runner-XX`, `.runner`, `.credentials*`, certificados TLS ni el storage completo.

### Lease host-wide para trusted build

Los heavy runners comparten `/srv/coferlandia-ci/coordination/heavy-jobs.lock`, precreado por el host y montado read-only dentro de cada listener pesado.
Los jobs ordinarios mantienen un lock compartido durante toda su ejecución; el workflow
confiable cuya identidad exacta está versionada en `hooks/job-capacity-lease.sh` mantiene
un lock exclusivo. La autoridad no puede redefinirse desde el environment de un job.
Los listeners siguen online. La espera ocurre en el hook `Set up runner`, con
`RUNNER_CAPACITY_LEASE_WAIT_SECONDS` como límite fail-closed.

El estado del holder se guarda únicamente como PID en `/cache/.capacity-lease.pid`.
Un PID obsoleto se descarta al iniciar el próximo job. El Gate no monta el directorio
de coordinación y no participa de esta exclusión.

### Perfil de capacidad de trusted build

Con los tres heavy runners idle, capturar evidencia de capacidad antes de una
calificación o de cambiar límites:

```bash
sudo bash scripts/profile-trusted-build-capacity.sh
sudo bash scripts/profile-trusted-build-capacity.sh --runner runner-01
```

El perfil es de sólo lectura. Registra arquitectura/CPU/RAM/swap del host, límites
efectivos y cgroups del listener/DinD, `memory.peak`, `memory.events`,
`cpu.stat`, filesystem CI, `docker system df`, workers Buildx y uso de cache.
No ejecuta pulls, builds, prunes, recreates, stops ni restarts.

Para rollback del mecanismo, volver al pin de producto anterior mediante el
controlador administrado de `coferlandia_data`. No hace falta desregistrar ni
cuarentenar runners y el storage persistente no se elimina.

## Previsualización

Antes de una intervención manual:

```bash
sudo ./scripts/cleanup.sh --dry-run
```

El modo dry-run conserva todas las verificaciones y reporta los candidatos, pero no borra archivos, no ejecuta prunes destructivos, no pausa/reinicia listeners y no ejecuta `fstrim`.

## Limpieza por job

Los cuatro runners usan `TMPDIR`, `TMP` y `TEMP` en `/cache/tmp`, que pertenece al filesystem acotado de CI y no a la capa escribible del contenedor. El pre-job elimina temporales abandonados y el post-job elimina los temporales del job terminado.

Cada runner pesado ejecuta hooks sobre su Docker-in-Docker exclusivo:

- elimina contenedores residuales;
- elimina redes no usadas;
- elimina volúmenes no usados;
- conserva imágenes y build cache salvo reclaim por presión/presupuesto.

El Gate no ejecuta Docker-in-Docker.

## Limpieza periódica

```bash
sudo ./scripts/cleanup.sh
```

El timer ejecuta el script aproximadamente una vez por hora. Cada runner idle se procesa independientemente; un runner busy/unknown o con lease ocupado se salta sin afectar a los demás.

En operación normal (filesystem CI por debajo de `DISK_WARN_PERCENT`) no se aplican presupuestos por tamaño. Se conservan las imágenes DinD, incluso si su fecha de creación es antigua; la limpieza normal de contenedores/redes/volúmenes no elimina imágenes. La retención por antigüedad continúa para workspaces y caches de paquetes. En el Docker del host, el prune existente sigue limitado a imágenes CI no referenciadas con label `io.coferlandia.ci=true` y edad de creación superior a `IMAGE_RETENTION_HOURS` (72 h por defecto).

Cuando el filesystem CI alcanza el umbral de advertencia, los siguientes valores pasan a ser **soft budgets de reclaim para runners idle**, no límites de ejecución:

```env
PACKAGE_CACHE_RETENTION_DAYS=7
PACKAGE_CACHE_MAX_GIB_PER_RUNNER=4
TOOLCACHE_MAX_GIB_PER_RUNNER=8
WORKSPACE_IDLE_RETENTION_HOURS=168
WORKSPACE_MAX_GIB_PER_RUNNER=12
DIND_MAX_GIB_PER_RUNNER=12
BUILDKIT_CACHE_KEEP=6GB
```

- un workflow activo puede superar cualquiera de estos tamaños; nunca se interrumpe ni se limpia por presupuesto;
- npm/pip/nuget vencidos se depuran por edad aun sin presión;
- workspaces vencidos se eliminan por antigüedad aun sin presión, pero un workspace reciente grande se conserva mientras haya capacidad;
- desde 75% se usan los soft budgets para reclamar estado regenerable de runners idle;
- desde 82% o con reserva global comprometida se aplica reclaim agresivo de imágenes DinD no referenciadas y build cache; desde 90% se mantiene la protección de emergencia;
- no se manipulan packs Git individualmente: cuando corresponde reclaim se elimina el checkout regenerable completo.

Los valores son objetivos de mantenimiento bajo presión, no capacidad máxima de un workflow.

## Reserva global y admisión

```env
CI_STORAGE_MIN_FREE_GIB=16
```

La reserva es un invariante global, no la suma de los budgets individuales. El pre-job de los runners pesados limpia residuos, puede reclamar imágenes/build cache no referenciados y, si todavía hay menos de 16 GiB libres, falla antes de iniciar los pasos del workflow. El watchdog ejecuta el mismo reclaim host-side con serialización global. El Gate no aplica este bloqueo de admisión porque no inicia workloads DinD pesados.

## Umbrales de presión

```env
DISK_WARN_PERCENT=75
DISK_AGGRESSIVE_PERCENT=82
DISK_EMERGENCY_PERCENT=90
DISK_RECOVERY_PERCENT=70
RUNNER_CACHE_PRESSURE_PERCENT=78
RUNNER_CACHE_EMERGENCY_PERCENT=88
```

- 75%: advertencia y activación de soft budgets para runners idle.
- 82% o reserva global comprometida: reclaim agresivo de estado regenerable de runners idle; imágenes no referenciadas y build cache reciente dejan de preservarse como warm cache.
- 90%: después de reclaim, un listener pesado idle puede pausarse para proteger la VM.
- 70%: recuperación automática de listeners pausados por disco.
- 78%: hooks pre/post-job pueden purgar npm/pip/nuget.
- 88%: hooks pueden purgar también `toolcache`.

Un job activo no se interrumpe automáticamente.

## Coordinator de recuperación

El watchdog puede invocar:

```bash
sudo ./scripts/recover-storage.sh --pressure
sudo ./scripts/recover-storage.sh --emergency
```

`--pressure` conserva el contrato normal `idle/busy/unknown` y recupera headroom global. `--emergency` sólo se habilita con presión >= `DISK_EMERGENCY_PERCENT` y listeners degradados; aplica la prueba independiente descrita arriba. Ambos modos toman `.cleanup.lock` y luego los leases por runner.

Un listener pausado por emergencia conserva un marker `.<runner>-paused-disk`. Sólo se vuelve a habilitar cuando el uso baja a `DISK_RECOVERY_PERCENT` o menos, la reserva global vuelve a cumplirse y el contenedor alcanza health `healthy`. Si el reclaim es insuficiente, el coordinator devuelve un estado distinto y deja el marker en lugar de entrar en un restart loop.

## Recuperación física del loopback

El filesystem CI vive en una imagen ext4 sparse. Borrar archivos libera espacio dentro de ext4; `fstrim` permite devolver bloques libres al filesystem host.

```env
CI_TRIM_INTERVAL_HOURS=24
```

El cleanup ejecuta trim sólo cuando:

1. `CI_STORAGE_ROOT` está montado desde el loop asociado exactamente a `CI_STORAGE_IMAGE`;
2. todos los runners están `idle`;
3. venció el intervalo;
4. `fstrim` está disponible.

El log registra bytes físicos de la imagen antes/después. El número reportado por `fstrim` no se interpreta como espacio físico recuperado.

## Actualización de imágenes

Ejecutar sólo cuando los cuatro runners estén idle:

```bash
./scripts/update.sh
```

Después de cambios en la imagen del runner, usar `docker compose up -d --build` y verificar los siete servicios. Consulte [UPGRADE.md](UPGRADE.md).

## Backup de credenciales

Normalmente es más simple volver a registrar los runners. Si una intervención requiere respaldar credenciales:

```bash
files=()
for index in 01 02 03 04; do
  for filename in .runner .credentials .credentials_rsaparams; do
    files+=("/srv/coferlandia-ci/runner-${index}/${filename}")
  done
done
sudo install -m 0600 /dev/null /root/coferlandia-ci-runner-credentials.tgz
sudo tar czf /root/coferlandia-ci-runner-credentials.tgz "${files[@]}"
sudo chmod 0600 /root/coferlandia-ci-runner-credentials.tgz
```

Este archivo contiene secretos. Protéjalo como root y elimínelo después de la intervención.

## Ampliar el filesystem

La topología de tres runners pesados + Gate usa 80 GiB como baseline de instalación limpia. Para instalaciones históricas consulte [UPGRADE.md](UPGRADE.md). Nunca reduzca un filesystem ext4 mediante `truncate`.
