# Changelog

## Unreleased

- Agregada una reserva global de almacenamiento y recuperación coordinada para romper el deadlock ENOSPC/restart-loop sin relajar el fail-closed normal: los jobs pesados validan headroom antes de iniciar, DinD puede liberar imágenes/build cache no referenciados bajo presión y el watchdog dispone de un modo de emergencia serializado con prueba independiente de ausencia de trabajo, markers, health-check y cooldown.

- Corregido el setup SQL del microprobe PostgreSQL para ejecutar `psql` con `docker exec -i`; el heredoc de creación de las 100k filas llega ahora realmente al proceso dentro del contenedor.

- La validación de `cofer-ci` ejecuta ahora el `postgres_probe_ms` real dos veces contra `pgvector/pgvector:pg16` en Docker dentro de GitHub Actions, verificando init completo, readiness final, workload de 100k filas, timing numérico y cleanup antes de permitir un release.

- El comparador espera ahora el fin explícito de la inicialización del entrypoint oficial de PostgreSQL y dos éxitos consecutivos de `pg_isready` antes de iniciar el workload, evitando confundir el servidor temporal de init con el servidor final.

- Separadas las fases del microprobe PostgreSQL: arranque, readiness y workload medido tienen límites independientes; el timeout de 20 s ya no se consume esperando que PostgreSQL arranque y el contenedor descartable se limpia explícitamente en todos los caminos.

- Endurecidos los probes del comparador de heavy runners: se ejecutan explícitamente con Bash, usan identificadores temporales válidos y la suite ahora ejecuta realmente los cuerpos de storage/PostgreSQL con un harness simulado para detectar fallas antes del despliegue.

- Corregidos los probe bodies del comparador de heavy runners para usar opciones POSIX compatibles bajo `sh -s`; los probes de storage y PostgreSQL ya no fallan por `pipefail` antes de medir.

- Corregido el comparador de heavy runners para aplicar los timeouts sobre el ejecutable real `docker compose` en lugar de intentar ejecutar la función Bash `compose`; los probes de DinD, cgroups, storage e imagen/PostgreSQL vuelven a ser ejecutables bajo los leases.

- Corregido el modo versionado de `scripts/compare-heavy-runners.sh` para que `install-host.sh` no ensucie el checkout operativo; la validación de paquete ahora exige explícitamente que el comparador sea ejecutable.

- Agregado un comparador on-demand de paridad para `runner-01` a `runner-03`: falla cerrado si hay jobs activos, reutiliza los leases existentes, detecta deriva de límites y compara latencia relativa de storage y de un PostgreSQL `pgvector/pgvector:pg16` de 100k filas, registrando además contexto de host y cgroups sin modificar thresholds de las aplicaciones.

- Corregido el runner Gate para montar los hooks administrativos que ya tenía configurados; la validación de paquete y `verify-installation.sh` ahora prueban explícitamente que los hooks pre/post-job existen y son ejecutables dentro de todos los runners.

- Los presupuestos de workspace/cache/DinD pasan a ser soft budgets activados sólo desde 75% de uso del filesystem CI; por debajo de ese umbral los workflows pesados conservan estado reciente aunque exceda esos tamaños. Se relajan además los defaults de reclaim para reducir churn entre ejecuciones pesadas.

- Agregados leases compartidos entre cleanup del host y hooks de jobs, con estado `idle/busy/unknown` fail-closed para impedir carreras destructivas.
- Los temporales de los listeners pasan a `/cache/tmp`; pre/post-job eliminan residuos regenerables sin inflar las capas de escritura de los contenedores.
- Workspaces/checkouts, package caches, toolcache y Docker-in-Docker tienen presupuestos por runner además de los umbrales globales de presión.
- El cleanup incorpora `--dry-run`, trim periódico verificado del loopback sparse y telemetría física/aparente de la imagen CI.

- Endurecida la política de almacenamiento para la topología actual de tres runners pesados + Gate: baseline de instalación limpia de 80 GiB, retención de paquetes más corta y menor presupuesto de BuildKit.
- Los hooks pre/post-job ahora purgan caches regenerables bajo presión de disco y reservan la purga de toolcache para emergencia.
- El cleanup pasa de diario a horario y la limpieza agresiva deja de depender de la antigüedad de archivos cuando el filesystem compartido está cerca de ENOSPC.
- Aumentado el límite predeterminado de cada runner de 3 GiB a 5 GiB después de confirmar un OOM de cgroup durante una validación completa de SecretarIA: los 2270 tests backend habían terminado correctamente, pero `pytest` fue finalizado con `SIGKILL`/exit 137 antes de cerrar el proceso.
- Alineada la configuración predeterminada de los Docker-in-Docker con la instalación operativa validada: 4 GiB de memoria, 1024 PIDs y 512 MiB de `shm` por daemon.
- Actualizada la documentación de dimensionamiento, instalación y diagnóstico de OOM para que una instalación limpia reproduzca la línea base operativa actual.

## 0.3.1 - 2026-09-08

- Self-healing seguro para runners que permanezcan `offline` en GitHub mientras el listener local siga activo.
- Debounce configurable antes del restart y cooldown por runner para evitar ciclos de reinicio.
- Un único intento automático por incidente hasta que GitHub vuelva a reportar el runner `online`.
- Persistencia de estado por runner bajo `/var/lib/coferlandia-ci-watchdog`.
- Verificación integral ampliada con estado remoto de GitHub, broker de Actions y timers systemd.
- Documentación de upgrade desde 0.2.x, 0.3.0 y estados mixtos, preservando `/srv/coferlandia-ci`.
- Documentación de la diferencia entre health local del contenedor y disponibilidad remota del runner.

## 0.3.0 - 2026-08-04

- Capacidad para dos jobs concurrentes mediante dos runners independientes.
- Dos Docker-in-Docker aislados para impedir interferencia entre jobs simultáneos.
- Credenciales, workspaces, cachés, certificados y almacenamiento Docker separados.
- Registro y desregistro reanudables de ambos runners.
- Watchdog, status, verificación y limpieza adaptados a cuatro servicios.
- Limpieza granular: un runner idle puede limpiarse aunque el otro esté ocupado.
- Pausa y recuperación por presión de disco por runner.
- Smoke test paralelo con matriz de dos jobs.
- Manual completo de instalación limpia.
- Documentación de arquitectura, concurrencia, seguridad, operación y desinstalación.

## 0.2.0 - 2026-08-02

- Guía completa para conexión SSH desde Windows/Git Bash.
- Transferencia del ZIP y checksum mediante `scp`.
- Convención de carpetas independientes bajo `~/docker-projects`.
- Relevamiento automatizado de la VM antes, durante y después de instalar CI.
- Informes humanos y métricas comparables de CPU, memoria, discos, Docker, procesos y puertos.

## 0.1.0 - 2026-08-02

- Primera versión instalable con un runner y un Docker CI aislado.
- Límites de CPU, RAM, PIDs, logs y filesystem.
- Limpieza, watchdog, Telegram y documentación operativa.
