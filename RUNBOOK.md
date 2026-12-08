# Runbook

## Propósito
Consolidar los procedimientos mínimos para desarrollar, validar y operar Coferlandia CI Runner. El detalle profundo permanece en `docs/`.

## Entornos
- Desarrollo/validación: checkout con Bash, Docker, Docker Compose y Python 3.
- Operación: VM Coferlandia con filesystem CI bajo `/srv/coferlandia-ci`.
- GitHub Actions: tres heavy runners `coferlandia-ci` y un Gate `coferlandia-ci-gate`.

## Requisitos
- Bash y utilidades requeridas por los scripts.
- Docker Engine + Docker Compose para validación completa.
- Python 3.11+ para tooling vendorizado/Archivist.
- Acceso administrativo sólo para operaciones host-level.

## Configuración
- Partir de `.env.example` para configuración local.
- El monitoreo sensible usa `/etc/coferlandia-ci-watchdog.env` con permisos `0600`.
- No versionar tokens, PAT, claves SSH ni secretos productivos.

## Validación de desarrollo

```bash
./scripts/validate-package.sh
```

Incluye sintaxis Bash, contrato Compose, tests del paquete, integridad del vendoring y catálogo Archivist.

### Entrega LOCAL del paquete

Usar un checkout aislado en Durazno (Linux/WSL o contenedor Linux local autorizado) con Bash, Python, jq, Docker y Compose disponibles. Verificar el engine y `docker compose version` antes de validar: un `SKIP` por falta de Docker no acredita el contrato completo. Seleccionar explícitamente `chat-coder + local-ci + merge` (o sus etapas equivalentes bajo el supervisor). Registrar Development y Qualification separadamente, con SHA exacto, base efectiva, fingerprint del perfil, comandos/resultados y revisión independiente; una falla o evidencia faltante impide readiness.

Para una entrega LOCAL sin ejecución alojada por GitHub, verificar primero las reglas efectivas de rama y permisos. Si permiten la estrategia LOCAL, usar `[skip ci]` en los commits publicados de la PR (incluido el head inicial y cada corrección) y en el commit de integración a `main`. Confirmar ausencia de ejecuciones de los triggers `pull_request` y `push`. Conservar la PR, la revisión y las precondiciones normales de merge. Si un check remoto es obligatorio o las reglas no pueden verificarse, escalar al supervisor y resolver el conflicto antes de publicar/integrar; no deshabilitar checks requeridos ni utilizar bypass administrativo. El workflow existente y su perfil permanecen disponibles para la estrategia GITHUB_NATIVE explícita.

La prueba `bash tests/heavy-runner-postgres-integration.sh` protege el comparador real de PostgreSQL y se ejecuta adicionalmente cuando el Test Impact afecta ese contrato (comparador, ejecución Docker/probes, timeout, cleanup de fixtures o dependencias relevantes). Ejecutarla en un daemon Docker descartable/local autorizado y aislado de producción y de otros probes; verificar Docker disponible y exigir el resultado PASS real, no SKIP. Para cambios ajenos al comparador, registrar en el plan la no aplicabilidad de esta prueba especializada; el perfil LOCAL canónico sigue siendo obligatorio. Las pruebas de infraestructura en el host destino son aceptación operativa separada, no parte del desarrollo rutinario.

## Estado y health checks

```bash
sudo ./scripts/status.sh
docker compose ps
docker compose logs --tail=200 runner-01 runner-02 runner-03 runner-04
sudo ./scripts/verify-installation.sh
sudo bash scripts/compare-heavy-runners.sh
```

El comparador de performance se usa sólo con los heavy runners idle.

## Mantenimiento

```bash
sudo ./scripts/cleanup.sh --dry-run
sudo ./scripts/cleanup.sh
sudo ./scripts/recover-storage.sh --pressure --dry-run
sudo ./scripts/recover-storage.sh --pressure
# --emergency se reserva para filesystem crítico + listener degradado/restarting.
./scripts/update.sh
```

Actualizar imágenes sólo con los cuatro runners idle. `busy` y `unknown` nunca autorizan borrado.

## Actualizar Coferlandia Skills
1. Elegir versión y revisión exacta de `coferlandia/coferlandia-skills`.
2. Re-vendorizar los artefactos seleccionados sin editar su contenido.
3. Regenerar manifest y provenance.
4. Ejecutar `./scripts/validate-package.sh`.
5. Revisar cambios de contrato antes de integrar.

## Deploy
CoferlandiaOne es un host administrado. Su desired state, pin exacto, rollout, rollback y evidencia live pertenecen a `coferlandia/coferlandia_data/docs/CI_RUNBOOK.md` y al controlador host `scripts/cofer-ci-rollout.sh`. En ese host no usar `git pull`, `scripts/update.sh` ni `docker compose up` ad-hoc como mecanismo de deploy.

Para instalaciones administradas directamente desde este checkout, seguir `docs/UPGRADE.md`; para instalaciones limpias, `docs/CLEAN_INSTALL.md`.

## Troubleshooting
- `docs/TROUBLESHOOTING.md`
- `docs/MAINTENANCE.md`
- `docs/MONITORING.md`
- `docs/NETWORKING.md`
- `docs/SECURITY.md`

## Backups
Las credenciales de runner normalmente se regeneran mediante registro. Si se requiere backup temporal, usar el procedimiento de `docs/MAINTENANCE.md`; el archivo contiene secretos.

## Riesgos operativos conocidos
- DinD privilegiado comparte el kernel de la VM.
- Los workflows deben ser confiables.
- Reclaim y probes no deben competir con jobs activos.
- El filesystem sparse requiere `fstrim` verificado para devolver bloques al host.
