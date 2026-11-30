# Coferlandia CI Runner

Servidor self-hosted de GitHub Actions para ejecutar hasta **tres jobs pesados concurrentes** y un Gate liviano independiente en una VM compartida, sin exponer el Docker productivo del host.

Versión del código: **0.4.5**

## Arquitectura

```text
GitHub Actions
        │ HTTPS saliente
        ▼
VM Coferlandia
├── stack productivo existente
└── Coferlandia CI
    ├── runner-01 ──TLS── docker-ci-01
    ├── runner-02 ──TLS── docker-ci-02
    ├── runner-03 ──TLS── docker-ci-03
    ├── runner-04 (Gate liviano, sin DinD)
    ├── filesystem limitado /srv/coferlandia-ci
    └── systemd
        ├── watchdog cada 5 minutos
        └── cleanup horario
```

Cada listener acepta un job. Los runners 01–03 ejecutan hasta tres jobs pesados simultáneos, cada uno con su propio Docker-in-Docker. `runner-04` está reservado a jobs livianos de agregación/Gate y no tiene Docker daemon.

La separación de los daemons es deliberada. Los hooks pueden eliminar contenedores, redes y volúmenes al terminar un job sin afectar los jobs concurrentes de los otros runners.

## Controles principales

- Ningún workflow recibe `/var/run/docker.sock` del host.
- No se publica ningún puerto nuevo.
- Los tres Docker CI se comunican únicamente por TLS dentro de sus redes privadas.
- CPU, memoria, PIDs, logs y almacenamiento tienen límites.
- El filesystem de CI tiene tamaño máximo configurable.
- Watchdog y limpieza corren fuera de los runners.
- La limpieza usa leases por runner, estado fail-closed (`idle/busy/unknown`) y presupuestos para workspace, caches y DinD.
- Los temporales de jobs viven en `/cache/tmp` dentro del filesystem CI, no en la capa escribible del listener.
- El loopback sparse devuelve bloques al host mediante `fstrim` periódico sólo con mount verificado y runners idle.
- El stack puede seguir funcionando mientras quede al menos un runner disponible.
- El watchdog puede distinguir un listener localmente sano de un runner remotamente `offline` y aplicar self-healing seguro cuando el monitoreo GitHub está configurado.

## Instalación y actualización

La instalación limpia está documentada en [docs/CLEAN_INSTALL.md](docs/CLEAN_INSTALL.md) y la actualización genérica de una instalación existente en [docs/UPGRADE.md](docs/UPGRADE.md).

> **CoferlandiaOne es un host administrado.** Este repositorio define el producto,
> pero la revisión exacta desplegable, la política host, el rollout y el rollback
> de la VM CoferlandiaOne pertenecen a
> [`coferlandia/coferlandia_data`](https://github.com/coferlandia/coferlandia_data/blob/main/docs/CI_RUNBOOK.md).
> En ese host no use `git pull`, checkout manual, `scripts/update.sh` ni un
> `docker compose up` ad-hoc como mecanismo de deploy. Siga el runbook host y
> su controlador `scripts/cofer-ci-rollout.sh`.

Antes de habilitar tres jobs pesados simultáneos en una VM compartida, validar capacidad real del host. Con los límites predeterminados, los máximos agregados alcanzan aproximadamente 3,75 CPU y 27 GiB de memoria; son límites, no reservas.

## Operación habitual

```bash
sudo ./scripts/status.sh
sudo bash scripts/compare-heavy-runners.sh
./scripts/start.sh
./scripts/stop.sh
./scripts/restart.sh
docker compose logs --tail=200 -f
sudo ./scripts/cleanup.sh --dry-run
sudo ./scripts/cleanup.sh
```

## Concurrencia

Los workflows no necesitan elegir un runner específico:

```yaml
runs-on: [self-hosted, coferlandia-ci]
```

Cuando tres jobs pesados están en cola, GitHub puede asignarlos a `coferlandia-ci-01`, `coferlandia-ci-02` y `coferlandia-ci-03`. Los jobs que usan `coferlandia-ci-gate` corren en `runner-04` sin competir por esos tres slots.

## Documentación

- [Instalación limpia](docs/CLEAN_INSTALL.md)
- [Actualización segura](docs/UPGRADE.md)
- [Arquitectura y concurrencia](docs/ARCHITECTURE.md)
- [Instalación de referencia](docs/INSTALLATION.md)
- [Conexión y transferencia desde Windows/Git Bash](docs/VM_DEPLOYMENT.md)
- [Configuración de GitHub](docs/GITHUB_CONFIGURATION.md)
- [Uso en workflows](docs/WORKFLOW_USAGE.md)
- [Mantenimiento y limpieza](docs/MAINTENANCE.md)
- [Monitoreo y Telegram](docs/MONITORING.md)
- [Redes y puertos](docs/NETWORKING.md)
- [Seguridad](docs/SECURITY.md)
- [Relevamientos de la VM](docs/HOST_SURVEY.md)
- [Resolución de problemas](docs/TROUBLESHOOTING.md)
- [Desinstalación completa](docs/UNINSTALLATION.md)

## Desarrollo asistido por agentes

El repositorio incluye un subconjunto runtime vendorizado y verificable de Coferlandia Skills para desarrollo, revisión, Qualification, release y documentación. La fuente está fijada a Coferlandia Skills **2.26.1**, revisión `810d640134041625400ac174f04d2f14304dee2e`.

- [AGENTS.md](AGENTS.md): entrada operativa para agentes.
- [DECISIONS.md](DECISIONS.md): decisiones técnicas durables.
- [RUNBOOK.md](RUNBOOK.md): procedimientos operativos consolidados.
- [Skills instalados](.agents/skills/INDEX.md): catálogo local.
- [Prompt bootstrap](.agents/prompts/BOOTSTRAP.md): controladores Chat vendorizados.

La integridad del vendoring y el catálogo Archivist forman parte de `scripts/validate-package.sh`.

## Alcance de confianza

Un workflow puede ejecutar código arbitrario. El aislamiento evita que los jobs controlen el Docker productivo, pero los tres Docker-in-Docker siguen compartiendo el kernel de la VM. Utilice este servidor únicamente con repositorios y workflows confiables.
