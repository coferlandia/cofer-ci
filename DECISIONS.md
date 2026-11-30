# Decisions

## Active Records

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
