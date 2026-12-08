# Decisions

## Active Records

## DECISION-20261208-001 - Capacidad estable y validación proporcional

Status: accepted
Date: 2026-12-08
Area: architecture / validation

Decision:
Coferlandia CI ofrece una capacidad compartida estable, con arquitectura, recursos, aislamiento y límites conocidos. Cada proyecto selecciona pruebas, frecuencia y superficie de ejecución según los invariantes afectados y el riesgo. Las pruebas especializadas o costosas se ejecutan en un entorno existente y autorizado que satisfaga sus requisitos. Cambios de capacidad compartida requieren una necesidad transversal demostrada y aprobación explícita.

Para este paquete, Development y Qualification LOCAL sobre Durazno u otro entorno Linux local autorizado son la ruta preferente. La validación canónica y la evidencia vinculada al candidato siguen siendo obligatorias. El procedimiento de entrega local y el tratamiento de pruebas especializadas están en `RUNBOOK.md`. Los workflows GitHub existentes permanecen disponibles para su estrategia explícita; la entrega habitual no depende de minutos alojados por GitHub.

Sources:
- https://github.com/coferlandia/coferlandia-skills/issues/201
- https://github.com/coferlandia/cofer-ci/issues/53
- `RUNBOOK.md`

## DECISION-20261206-001 - Reserva global y recuperación de storage sin reinterpretar unknown

Status: accepted
Date: 2026-12-06
Area: operations

Context:
Los soft budgets por runner suman más que la capacidad física compartida y un ENOSPC puede impedir que el listener permanezca ejecutable. En ese estado `runner_activity=unknown` protege correctamente el job, pero también impide que el cleanup normal rompa el deadlock.

Decision:
Mantener `idle/busy/unknown` fail-closed para toda limpieza normal y agregar dos controles ortogonales: una reserva global mínima de espacio libre para admitir nuevos jobs pesados y un coordinator de emergencia que sólo se habilita con presión crítica + listener degradado. La excepción de emergencia usa evidencia independiente del listener para descartar `Runner.Worker` y trabajo DinD; si no puede probar seguridad, preserva workspace/cache y limita el reclaim a objetos Docker no referenciados. Un listener pausado sólo se reabre bajo el umbral de recuperación y después de health local exitoso.

Reasons:
- Evita que la suma de soft budgets sea tratada como garantía de capacidad.
- Rompe el deadlock ENOSPC/restart-loop sin convertir `unknown` en `idle`.
- Docker puede reclamar imágenes/build cache no referenciados aun cuando el proceso del listener no sea consultable.
- Los markers y cooldowns separan recuperación insuficiente de restart storms.

Consequences:
- Un nuevo job pesado puede ser rechazado por el pre-job si no existe la reserva global después del reclaim seguro.
- Bajo presión agresiva se sacrifica warm cache reciente antes que el margen final del filesystem.
- La verificación remota posterior depende de `GITHUB_MONITOR_TOKEN`; sin ese token se conserva evidencia local/journald.

Sources:
- `scripts/storage-recovery.sh`
- `scripts/recover-storage.sh`
- `docs/MAINTENANCE.md`
- `docs/MONITORING.md`

## DECISION-20261130-001 - Un daemon Docker CI por runner pesado

Status: accepted
Date: 2026-11-30
Area: architecture

Context:
Los workflows y hooks crean, eliminan y limpian recursos Docker. Un daemon compartido permitiría interferencia entre jobs concurrentes.

Decision:
Mantener tres pares independientes `runner-01..03 -> docker-ci-01..03`, con redes y persistencia separadas. `runner-04` queda reservado al Gate y no recibe DinD.

Alternatives considered:
- Un único daemon compartido.
- Montar el socket Docker productivo del host.

Reasons:
- Docker Engine no ofrece namespaces independientes por cliente.
- El cleanup por job no debe afectar peers ni producción.

Consequences:
- Mayor consumo que un daemon compartido.
- Hasta tres jobs pesados simultáneos y un Gate independiente.

Sources:
- `docs/ARCHITECTURE.md`
- `docs/SECURITY.md`

## DECISION-20261130-002 - Limpieza fail-closed y serializada por leases

Status: accepted
Date: 2026-11-30
Area: operations

Context:
Workspace, caches y DinD requieren reclaim, pero limpiar durante un job puede destruir estado activo.

Decision:
Sólo `idle` autoriza borrados; `busy` y `unknown` bloquean. Host y hooks coordinan con un lease por runner. Los budgets son de reclaim bajo presión, no límites de ejecución.

Reasons:
- Evita carreras entre jobs y cleanup.
- Preserva estado reciente mientras hay capacidad.

Sources:
- `docs/MAINTENANCE.md`

## DECISION-20261130-003 - Qualification declarativa mediante .coferlandia/ci/profile.json

Status: accepted
Date: 2026-11-30
Area: infra

Decision:
Usar `.coferlandia/ci/profile.json` como contrato de Qualification. La validación local canónica es `./scripts/validate-package.sh` y el gate GitHub es `.github/workflows/validate.yml`.

Reasons:
- Separa la política del repositorio de los controladores genéricos.
- Permite fingerprint y detección de drift.

Sources:
- `.coferlandia/ci/profile.json`
- `.github/workflows/validate.yml`

## DECISION-20261130-004 - Vendoring verificable de Coferlandia Skills

Status: accepted
Date: 2026-11-30
Area: docs

Decision:
Vendorizar el subconjunto runtime necesario de Coferlandia Skills 2.26.1, revisión exacta `810d640134041625400ac174f04d2f14304dee2e`, bajo `.agents/` y `_protocol/delivery/`. Mantener manifest SHA-256 y provenance de los artefactos instalados y verificarlos desde `scripts/validate-package.sh`.

Alternatives considered:
- Depender sólo de skills globales.
- Copiar archivos sin revisión ni hashes.

Reasons:
- Proceso reproducible y auditable desde el repo.
- Drift de contenido falla cerrado.

Consequences:
- Las actualizaciones son explícitas y deben refrescar manifest/provenance.
- Un cambio local a un artefacto upstream requiere declararse como overlay o reemplazarse por una extensión local.

Sources:
- `.agents/vendor/coferlandia-vendor-manifest.json`
- `.agents/vendor/coferlandia-vendor-provenance.json`
