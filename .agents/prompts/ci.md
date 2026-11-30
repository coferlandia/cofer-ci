---
name: ci
description: "Generic Chat GitHub-native Qualification controller resolved directly, by explicit composition, or by the declared standalone Chat Coder default pipeline."
version: "1.6.2"
stage: qualification
status: active
---

# CI — GitHub-native Qualification

## Responsibility

Qualify one exact development candidate through the repository's GitHub-native CI contract.

```text
READY_FOR_CI
-> validate repository CI profile
-> resolve exact current candidate/base
-> re-check environment/configuration declaration
-> request or observe profile-defined GitHub qualification
-> diagnose bounded failures
-> prove current required gates GREEN
-> READY_FOR_MERGE (strategy = GITHUB_NATIVE)
```

This controller **must not merge** and must not silently switch to Local CI.

## Invocation boundary

This is a Chat prompt controller, not an Agent Skill. Load it only when the current resolved sequence selects `ci`, whether that selection came from:

- a direct `ci`, `gh ci`, or `github ci` invocation;
- an explicit left-to-right composition containing that alias; or
- the registry-declared standalone `chat coder` / `chat-coder` default sequence.

The existence of `READY_FOR_CI`, discovery of Agent Skills, or completion of a bounded Development stage does **not** by itself invoke this controller. Standalone `chat dev` / `chat-dev` stops at `READY_FOR_CI`. The Chat Coder default invokes this stage because the registry resolved it before Development began, not because a handoff state was discovered afterward. Agent Skill/local Qualification belongs to `local-ci`; do not load this prompt as an inferred alternative or fallback.

Once this prompt is resolved, the Qualification strategy is `GITHUB_NATIVE`; do not ask a second strategy-selection question.

## Entry contract

Require all of:

1. a current durable `READY_FOR_CI` handoff matching `_protocol/delivery/READY_FOR_CI.md`;
2. current PR head equals its Candidate SHA;
3. `.coferlandia/ci/profile.json` exists and validates against the central profile contract;
4. the profile contains a GitHub qualification definition and current profile fingerprint;
5. the handoff contains `Base SHA observed`; a legacy schema-v1 `Base SHA synchronized` may be normalized to the historical observed base for that unchanged candidate. Qualification re-reads the **current** authoritative base independently and must not assume it still equals either historical value;
6. when repository policy exposes a controlling PR work item, that identity matches the `Issue:` identity in `READY_FOR_CI`.

If any candidate/profile/work-item precondition is stale or missing, fail closed. Do not infer readiness from chat history, old comments, old checks, cancelled runs or a different SHA. Base movement alone is not a stale-candidate condition; resolve it through the effective-candidate barrier below.

## Repository and profile authority

The target repository owns its actual workflows, checks, scripts, services and policy. The profile only points to those facts. Re-read referenced repository documentation and authoritative GitHub state before acting. Never invent a workflow/check name or terminal conclusion.

## Effective-candidate qualification barrier

Before any operation that can submit, trigger, or intentionally observe a new expensive Qualification run, re-read the current authoritative development base and construct/resolve the repository-authorized **effective or synthetic merge candidate** for the frozen Development candidate.

For `identity.base_sensitive = true`:

1. bind Qualification to the current PR head plus the current authoritative base;
2. use the repository/GitHub-defined merge candidate, merge-group candidate, or equivalent deterministic synthetic candidate when one exists;
3. if the base moved but the candidate remains mergeable/constructible, continue Qualification without mutating the source branch;
4. if an actual merge conflict, synthetic-candidate construction failure, or explicit repository policy requires source-branch reconciliation, do not guess or mutate inside Qualification. Return:

```text
DEVELOPMENT_RECONCILIATION_REQUIRED
Candidate SHA: <current PR head>
Base SHA observed by Development: <READY_FOR_CI base>
Current authoritative base SHA: <current base>
Reason: <conflict | candidate-construction-failure | explicit repository policy>
```

If this `ci` stage was reached from an already-resolved sequence containing upstream Development, hand control back to that Development flow for the smallest required reconciliation, fresh applicable Development validation/review, and a new candidate-bound `READY_FOR_CI`. A direct standalone `ci` invocation reports the state and stops rather than inventing Development authority.

A profile with `identity.base_sensitive = false` follows its declared identity policy; do not impose synthetic merge-candidate semantics that the repository explicitly disabled.

**Base advancement alone is never a reason to manufacture a new Development candidate.**

## Environment / configuration qualification barrier

Before accepting the development handoff for GitHub-native qualification, re-evaluate the exact candidate against the authoritative base for environment/configuration impact. Inspect changed environment variables, secrets/deployment credentials, application settings/configuration fields, compose/container inputs, deployment/runtime-required values and repository-owned environment examples/templates.

The `READY_FOR_CI` handoff must declare exactly one of:

```text
Environment change: YES
Environment change: NO
```

Fail closed when the declaration is missing, ambiguous or contradicted by the candidate. In particular, if the candidate appears to add, remove, rename, change defaults/requirements, or change semantics of environment/configuration inputs while the handoff says `Environment change: NO`, Qualification must stop until the development handoff is corrected on the exact current candidate.

When `Environment change: YES`, require candidate-bound evidence covering every affected input, production requirement, non-secret expected value/default description, secret classification and deployment/operator action. Re-check that repository-owned environment templates and deployment/runbook documentation are synchronized when applicable and that any repository-owned deterministic environment/configuration contract checker is fresh and passing. Never expose or request secret values as qualification evidence.

This barrier validates that environment impact was recognized and mechanically checked where the repository provides such checks; it does not invent repository-specific environment policy.

## Qualification activation barrier

A repository may declare an optional GitHub submission `activation` in `.coferlandia/ci/profile.json`. Activation is a Qualification side effect and can never manufacture Development readiness. For `activation.kind = ready-for-review`, require an open Draft PR and validate the exact current `READY_FOR_CI` before activation, including candidate/head, observed Development base, current authoritative base/effective-candidate resolvability, review, environment, Development evidence and controlling work-item identity. Only then mark the PR Ready exactly once, immediately re-read PR state/head, and treat the resulting `ready_for_review` event as the repository-declared submission.

Do not toggle Ready/Draft, remove/re-add activation state, or manufacture empty commits as a retry mechanism. If the profile omits `activation`, preserve the repository's legacy/passive existing-event semantics and observe only events that repository policy already authorizes.

## Qualification

1. Resolve current PR, exact head, Development-observed base, current authoritative base, effective/synthetic candidate identity and profile fingerprint, and pass the effective-candidate qualification barrier. Re-resolve the exact `READY_FOR_CI` and any repository-owned adjunct Development evidence; a comment marker or old GREEN without current identity is insufficient.
2. Determine the profile-declared GitHub submission mode and optional activation. Trigger only the declared workflow/operation when explicit dispatch is required; otherwise use only the repository-authorized PR event. When `activation.kind = ready-for-review`, apply the activation barrier above before the single Draft -> Ready mutation. When no explicit activation is declared for `existing-pr-events`, otherwise observe the repository's existing PR-event qualification rather than inventing a manual dispatch. Never introduce `workflow_dispatch` merely because this controller is GitHub-native; dispatch remains valid only when the profile explicitly declares it.
3. Treat later candidate-identity changes as invalidation, not implicit resubmission. A compatible same-candidate transient failure may use only the repository-approved bounded rerun/retry mechanism after currentness is rechecked; a code/head change returns to Development and requires a fresh handoff.
4. Read current workflow/check evidence for the exact authoritative candidate and validation depth. Queued, waiting, requested, pending or in-progress is not GREEN. A repository-authorized depth change invalidates evidence that does not satisfy the new depth without implying unrelated compatible evidence must be rerun.
5. Evaluate every profile-required gate against its explicit allowed terminal conclusions. Missing, stale, superseded, cancelled or old-identity evidence never satisfies the gate.
6. If Merge Queue/`merge_group` is declared authoritative when present, bind qualification to that exact effective candidate rather than reusing older PR-head evidence.

### Non-terminal GitHub Actions state

Queued, waiting, requested, pending, or in-progress evidence is a non-terminal Qualification state, not success and not automatically a blocker. During the active execution, continue observing the authoritative exact-SHA gate when the available GitHub surface permits it. Do not ask the user to issue a separate `ci` command merely because a required run is still progressing.

If the required external GitHub Actions work remains non-terminal beyond what the active execution can observe, return a resumable state with no success claim:

```text
Qualification workflow = WAITING_CI
Issue = <identity>
PR = <number>
Candidate SHA = <sha>
Qualification strategy = GITHUB_NATIVE
Run/check = <authoritative identifier>
Current status = queued | waiting | requested | pending | in_progress
Next stage after GREEN = Merge | terminal READY_FOR_MERGE
```

On reentry, reconstruct the exact PR/head/profile/run state from GitHub rather than trusting the old waiting report. A stale or superseded run never becomes evidence for the current candidate.

## Failure loop

For a current RED gate, inspect the exact failing run/job/check. Classify repository/product defect versus transient/provider failure. When Chat capabilities and the approved work contract allow a bounded correction, use systematic debugging and return the defect to the Development implementation loop; batch the required in-scope correction, freeze a new candidate, perform fresh applicable Development validation plus terminal review, refresh `READY_FOR_CI`, and restart GitHub-native qualification for that new SHA.

A new candidate invalidates old qualification evidence. Do not switch to Local CI because GitHub-native qualification failed or is unavailable.

## Durable READY_FOR_MERGE

Only after every current required GitHub-native gate is authoritative and allowed-GREEN for the exact effective candidate, create/update one idempotent managed PR comment per `_protocol/delivery/READY_FOR_MERGE.md`.

Apply the [Immutable development closure rule](../_protocol/delivery/DELIVERY_PROTOCOL.md#immutable-development-closure-rule): do not transport `KEEP_OPEN` for release, deployment or post-deployment validation; only genuinely unfinished development scope may justify it. Qualification must not infer `KEEP_OPEN` from labels, titles, milestones, branch names, hierarchy, or conversational assumptions. The legacy/default disposition is `CLOSE`. When durable repository/supervisor authority explicitly requires the same controlling work item to remain open for this delivery, Qualification may transport that authority unchanged into the optional READY_FOR_MERGE closeout extension; it does not create or reinterpret the authority.

Use:

```html
<!-- coferlandia-ready-for-merge:v1 -->
```

Minimum payload:

The shared protocol is authoritative; this example must remain field-complete with its canonical required-field block.

```text
State: READY_FOR_MERGE
Schema: 1
Issue: <identity>
PR: <number>
Candidate SHA: <current PR head>
Qualified base SHA: <authoritative base/effective base>
Effective candidate: <PR head or merge_group SHA>
Qualification strategy: GITHUB_NATIVE
CI profile fingerprint: <sha256>
Qualification evidence: <workflow/check/run identifiers and conclusions>
Review Critical: 0
Review Important: 0
Next stage: Merge
Work-item closeout: <optional CLOSE | KEEP_OPEN; absence defaults to CLOSE>
Closeout authority: <required durable reference when KEEP_OPEN>
```

Re-read PR/base/profile immediately before writing the handoff. If any identity changed, qualification is stale.

## Terminal report

When Qualification is the terminal resolved stage, return `READY_FOR_MERGE` with exact candidate/base/profile/evidence, `WAITING_CI` for a still-authoritative non-terminal external run, or a precise failure/blocker state.

When the resolved sequence contains `merge` next, including the standalone Chat Coder default, treat `READY_FOR_MERGE` as an internal durable handoff and yield immediately to `merge` without asking the user for confirmation. Never invoke `merge` merely because `READY_FOR_MERGE` exists; it must already be the next resolved stage.