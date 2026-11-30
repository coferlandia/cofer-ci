# Requalification Rules

| Change after evidence | READY_FOR_CI | READY_FOR_MERGE | READY_FOR_RELEASE | Required action |
|---|---|---|---|---|
| Development PR head changes | stale | stale | n/a unless it is also the release candidate | refresh development/review evidence, then rerun selected development Qualification |
| Material correction during development Qualification | replaced | stale | n/a unless release candidate changes | new READY_FOR_CI, then same explicitly selected development Qualification unless authority chooses otherwise |
| Live-source release source/candidate SHA changes | n/a | n/a | stale | rebuild/currentize release manifest and rerun the same explicitly selected release Qualification |
| Frozen/materialized release source ref advances while candidate ref/SHA stays unchanged | n/a | n/a | unchanged | continue the active release; do not currentize or requalify solely because concurrent development advanced the source ref |
| Frozen/materialized release candidate ref/SHA changes or is explicitly refreshed | n/a | n/a | stale | bind the new candidate identity, rebuild/currentize the manifest/review, and rerun the selected release Qualification |
| CI profile fingerprint changes | development-valid | stale | stale | rerun the selected development or release Qualification that owns the affected handoff |
| Relevant workflow/gate contract changes | development-valid | stale | stale | rerun the selected Qualification |
| Authoritative development base changes while Development head is unchanged | READY_FOR_CI remains candidate-valid; observed base is historical | stale until the current effective/synthetic candidate is qualified | n/a unless it changes release authority | Qualification re-resolves the current authoritative base and effective/synthetic candidate. Continue without source mutation when constructible; return `DEVELOPMENT_RECONCILIATION_REQUIRED` only for an actual conflict, candidate-construction failure, or explicit repository synchronization rule. Base-insensitive profiles follow their explicit identity rule. |
| Release target/base changes | n/a | n/a | stale | reconcile release topology/manifest and rerun release Qualification |
| Release manifest/included-work identity changes | n/a | n/a | stale | rebuild/currentize manifest and rerun release Qualification |
| Current Merge Queue/merge_group becomes authoritative | unchanged | evaluate against current effective candidate | evaluate when repository release policy uses it | require qualification evidence for repository-defined effective candidate |
| Old/cancelled/superseded remote run | unchanged | invalid evidence | invalid GITHUB_NATIVE evidence | obtain current GitHub-native evidence |
| Local result belongs to another SHA | unchanged | invalid evidence | invalid LOCAL evidence | rerun the corresponding LOCAL Qualification |
| Required review state becomes non-green | unchanged until development refresh | stale | stale | resolve review findings and requalify the exact current candidate |

`merge.md` never performs requalification. It returns `REQUALIFICATION_REQUIRED` with the exact invalidating identity/evidence and stops.

`chat-release` and `local-release` also fail closed on stale release evidence. They may reconstruct current release state, but they must not treat a stale `READY_FOR_RELEASE` handoff as integration or publication authority.

Repository policy owns whether release identity is live-source or materialized/frozen. A frozen candidate deliberately decouples the active release from later normal source-ref advancement; it does not weaken target/base, manifest, profile/gate, review or exact-candidate checks. Product/development corrections require an explicit candidate refresh/new candidate and return through the repository's normal development flow before release Qualification runs again.
