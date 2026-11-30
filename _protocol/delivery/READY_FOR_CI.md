# READY_FOR_CI v1

Default durable marker:

```html
<!-- coferlandia-ready-for-ci:v1 -->
```

Required fields:

```text
State: READY_FOR_CI
Schema: 1
Issue: <repository-scoped identity>
PR: <number>
Branch: <branch>
Candidate SHA: <exact PR head>
Base SHA studied: <exact authoritative base studied during development>
Base SHA observed: <exact authoritative development base observed when the candidate was frozen>
Implementation: COMPLETE
Development validation: <fresh evidence for every applicable required development check>
Development evidence: <concise proof containing candidate:<exact PR head SHA>>
Environment change: YES | NO
Environment evidence: <NONE or concise candidate-bound evidence including affected inputs and deployment actions>
Review Critical: 0
Review Important: 0
Next stage: Qualification
```

Validity requires all of the following:

> Compatibility: an existing schema-v1 handoff created by an older controller may contain `Base SHA synchronized` instead of `Base SHA observed`. Qualification may treat that exact SHA as the historical observed base for the unchanged candidate. New Development handoffs write only `Base SHA observed`; the legacy field does not restore routine-currentization semantics.

- the recorded Candidate SHA equals the current PR head;
- when repository policy exposes a controlling PR work item, the `Issue:` field matches that exact current identity; the same controlling work-item identity must be preserved through `READY_FOR_MERGE` and Integration closeout;
- the handoff exists and validates before any repository-declared Qualification activation mutation such as Draft -> Ready; activation never backfills or implies `READY_FOR_CI`;
- `Base SHA observed` identifies the exact authoritative development base seen when Development froze the candidate;
- base advancement by itself does not require Development to mutate the candidate or refresh candidate-bound evidence; any repository policy that explicitly requires pre-Qualification synchronization remains authoritative and must be satisfied before handoff;
- development validation evidence was produced against that exact Candidate SHA;
- `Development evidence` is present, identifies the exact candidate as `candidate:<sha>`, and the handoff's PR number and branch match the current pull request;
- when `Development evidence` references a repository Development run, Qualification verifies the run's current successful attempt and declared gate through GitHub Actions; an exact-head dispatch also exposes its PR number and requested candidate in the workflow run title so a run for another request cannot be reused;
- Development checks may execute directly or through repository-owned Remote Development validation as defined by `DEVELOPMENT_VALIDATION.md`; remote evidence may come from the preferred PR-event path or a contract-declared exact-head dispatch fallback, and in either case it must bind the exact Candidate SHA, current Development contract fingerprint, declared Development gate and an allowed terminal conclusion;
- a remote Development gate is Development evidence only and never substitutes for Qualification, an effective/synthetic merge candidate, or `READY_FOR_MERGE`;
- every applicable repository-owned derived artifact that repository-owned policy explicitly declares to be a versioned contract and that is affected by the candidate is synchronized through the repository-owned generation/synchronization mechanism, and any repository-defined deterministic freshness/idempotence/diff check for that versioned contract is passing without unexpected diff;
- reproducible diagnostic/report outputs that are not repository-declared versioned contracts are not synchronization prerequisites and are not required to be committed or snapshot-fresh;
- every applicable cheap deterministic development check required by repository-owned instructions, scripts, package metadata, Development validation contract, CI profile, or executable workflow is fresh and passing;
- no applicable required development check is failing, skipped, unknown, or represented only by an older candidate's evidence;
- focused iteration tests are not used as a substitute for a broader cheap development suite when the repository defines one for the changed surface;
- `Environment change` is explicitly `YES` or `NO`, never omitted or inferred;
- when `Environment change: YES`, `Environment evidence` identifies every affected environment/configuration input, its kind of change, production requirement, non-secret expected value/default description, secret classification and required deployment/operator action; repository-owned environment templates and deployment/runbook documentation are synchronized when applicable, and any repository-owned deterministic environment/configuration contract check is fresh and passing;
- when `Environment change: NO`, candidate review found no added, removed, renamed, default/requirement change or semantic change affecting environment variables, secrets/deployment credentials, application configuration fields, compose/container inputs, runtime-required values or repository-owned environment templates;
- secret values are never included in the handoff;
- Implementation is COMPLETE and Review Critical / Review Important are both zero.

A new head invalidates this handoff. A changed remote Development fingerprint invalidates remote Development evidence. `Base SHA studied` remains historical evidence of what Development originally analyzed, while `Base SHA observed` records the authoritative base visible when the source candidate was frozen. Later base-only movement does **not** invalidate this Development handoff by itself. Qualification re-resolves the current authoritative base and evaluates the repository-defined effective/synthetic merge candidate. It returns to Development only when an actual conflict/incompatibility, merge-candidate construction failure, or explicit repository policy requires source-branch reconciliation.

`READY_FOR_CI` proves source-candidate development readiness only. It does not prove that an effective or synthetic merge candidate passes Qualification, and it must never be treated as merge authority.
