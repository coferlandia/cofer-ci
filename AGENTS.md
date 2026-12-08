# AGENTS.md

## Critical Instructions for Agents

- Leé este archivo antes de modificar el repositorio.
- Empezá cada tarea revisando `.agents/skills/using-project-skills/SKILL.md`; para desarrollo o debugging aplicá `software-development`.
- Para ejecución Chat de Development/Qualification/Integration, cargá `.agents/prompts/BOOTSTRAP.md`; `.agents/prompts/registry.json` define alias y composición.
- `.coferlandia/ci/profile.json` es el contrato de Qualification. La validación canónica es `./scripts/validate-package.sh`.
- Aplicá la capacidad estable y validación proporcional de `DECISIONS.md`: preferí Development y Qualification LOCAL en un entorno autorizado siguiendo `RUNBOOK.md`. Las pruebas especializadas conservan sus invariantes y evidencia cuando corresponden; cambios de infraestructura compartida requieren necesidad transversal y aprobación explícita.
- No debilites aislamiento, límites, leases, limpieza fail-closed, TLS interno ni la separación entre Docker CI y Docker productivo para hacer pasar un test.
- Los jobs pesados usan `[self-hosted, coferlandia-ci]`; el Gate liviano usa `[self-hosted, coferlandia-ci-gate]`.
- No publiques puertos nuevos ni montes `/var/run/docker.sock` del host en runners o workflows.
- No persistas PAT, tokens, claves SSH personales ni secretos productivos.
- CoferlandiaOne es un host administrado: su desired state, rollout y rollback pertenecen a `coferlandia/coferlandia_data` (`docs/CI_RUNBOOK.md`); no usar `git pull`, `scripts/update.sh` ni `docker compose up` ad-hoc para desplegar allí.
- El desarrollo se cierra al quedar integrado y verificado según el protocolo de delivery; release, deploy y post-deploy no son condición para cerrar un Issue de desarrollo.
- Trabajo pendiente o preguntas materiales van a GitHub Issues; no crear `TODO.md` ni `HISTORY.md` como backlog paralelo.

## Project Essentials

### Architecture
- Tres runners pesados concurrentes, cada uno con Docker-in-Docker exclusivo, más un runner Gate sin DinD.
- Cada par pesado tiene red, daemon, workdir, cache y credenciales separados.
- El filesystem CI vive bajo `/srv/coferlandia-ci` y usa políticas de presión, leases, cleanup y trim.
- Watchdog y cleanup corren fuera de los runners mediante systemd.
- DinD privilegiado comparte el kernel: el stack es para repositorios y workflows confiables.

### Main Conventions
- `compose.yml`: topología runtime.
- `scripts/`: instalación, estado, mantenimiento, watchdog, cleanup y verificación.
- `hooks/`: controles pre/post-job.
- `tests/*.sh`: checks determinísticos del paquete.
- `.coferlandia/ci/profile.json`: Qualification local y GitHub-native.
- `.agents/` y `_protocol/delivery/`: runtime vendorizado de Coferlandia Skills.

### Sensitive Areas
- Aislamiento Docker y redes.
- Credenciales de GitHub Actions.
- Filesystem y cleanup bajo presión.
- Watchdog/self-healing y leases.
- Cambios en `.github/workflows`, `compose.yml`, `runner/`, `hooks/` o scripts host-level.

### Validation Commands
- `./scripts/validate-package.sh`
- `sudo ./scripts/status.sh`
- `sudo ./scripts/verify-installation.sh`
- `sudo bash scripts/compare-heavy-runners.sh`
- `python3 .agents/vendor/vendor_manifest.py check --root . --manifest .agents/vendor/coferlandia-vendor-manifest.json --provenance .agents/vendor/coferlandia-vendor-provenance.json`
- `python3 .agents/skills/project-documentation-archivist/scripts/validate_catalog.py --project-root . --require-github-native`

## Documentation Index

### Start Here
- `README.md`: estado actual y mapa documental.
- `AGENTS.md`: restricciones operativas para agentes.
- `PROJECT_MANIFEST.md`: mapa compacto del runtime y persistencia.

### Durable Knowledge
- `DECISIONS.md`: decisiones y trade-offs durables.
- `RUNBOOK.md`: procedimientos operativos.
- `docs/ARCHITECTURE.md`, `docs/SECURITY.md`, `docs/MAINTENANCE.md`, `docs/TROUBLESHOOTING.md`.
- `docs/CLEAN_INSTALL.md` y `docs/UPGRADE.md`.

### Work Tracking
- GitHub Issues: trabajo planificado, activo, bloqueado y completado.
- Pull requests y Git: implementación, revisión e integración.

### Archivist Traceability
- `.agent/catalog/SOURCE_INDEX.md`: fuentes procesadas.
- `.agent/catalog/PROCESSING_RUNS.md`: ejecuciones Archivist.

## Maintenance Notes

- Mantener este archivo breve y operacional; mover detalle a README, DECISIONS, RUNBOOK o `docs/`.
- Preservar significado al reorganizar.
- Actualizar vendoring desde una revisión exacta de `coferlandia/coferlandia-skills`; no editar silenciosamente artefactos upstream.
- Toda actualización refresca manifest/provenance y debe pasar `scripts/validate-package.sh`.
