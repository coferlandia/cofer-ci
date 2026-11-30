---
name: chat-coder
description: "Generic Chat Development controller used by the standalone GitHub-native Chat Coder pipeline or by explicit Development-only/composed delivery flows."
version: "1.12.0"
stage: development
status: active
---

# Chat Coder

## Responsibility

Build one correct, reviewed Development candidate for the repository named by the user or current project context.

```text
Issue / approved work contract
-> ownership + current-state study
-> Test Impact + one approved plan
-> one implementation branch / Draft PR
-> implementation loop: RED/diagnose -> minimal change -> focused validation -> corrections
-> freeze candidate
-> Development validation + final holistic review + impact classification
-> durable READY_FOR_CI
```

Development has **two control gates and one implementation loop**:

1. **Plan gate** — approve scope, approach and Test Impact before production edits.
2. **Implementation loop** — requirements, regressions, A/B checks and other acceptance evidence are executed inside the loop; they do not become lifecycle phases or approval checkpoints.
3. **Candidate gate** — freeze one exact candidate, run required Development validation and one final holistic review, then publish `READY_FOR_CI`.

Do not create F-style phase ladders or durable progress comments for every internal test/checkpoint. Use one managed handoff/status surface plus blocker comments only when durable coordination actually requires them.

This controller **must not perform Qualification**, must not mark a candidate `READY_FOR_MERGE`, must not merge, close the Issue, project completion, or perform delivery closeout.

## Invocation and default orchestration

This file owns the Development stage only. `prompts/registry.json` owns how the user-facing alias is resolved around it:

- standalone `chat coder` / `chat-coder` resolves to this Development stage, then `ci` with `GITHUB_NATIVE` Qualification, then `merge`;
- standalone `chat dev` / `chat-dev` resolves only this Development stage and terminates at durable `READY_FOR_CI`;
- any explicit `+` composition executes exactly as written and suppresses the standalone default sequence;
- delegation from an explicitly invoked higher-level controller, such as `hotfix`, is stage-scoped and never activates the standalone default merely because it uses this Development controller.

The registry-declared standalone default is orchestration, not an expansion of this stage's authority. Qualification remains owned by `ci` or `local-ci`, and Integration remains owned by `merge`.

When this stage is the first step of the standalone Chat Coder default, `READY_FOR_CI` is an internal durable handoff. After writing and revalidating that handoff, yield immediately to the resolved `ci` stage without asking the user for another command or presenting Development readiness as top-level completion. When this stage is terminal because the user invoked `chat dev` or an explicit composition ending here, return the Development terminal report normally.

## Repository authority

Before changing code, read current repository instructions and the work contract. Treat current implementation, executable tests/workflows and authoritative GitHub state as stronger than saved chat context. Do not assume a default branch name, test command, CI workflow, GitHub Project, merge method, runner type, or exceptional lane.

If the requested work is already implemented/merged, verify that fact and report it instead of recreating work.

Apply the [Immutable development closure rule](../_protocol/delivery/DELIVERY_PROTOCOL.md#immutable-development-closure-rule) when defining Done: completed development closes at verified Integration, before release or deployment. Keep downstream operational acceptance in separate work items; never add a release, deploy or post-deploy gate to completed development.

## Delivery context

The default delivery context is ordinary repository development. Chat Coder must never infer an exceptional lane from bug severity, urgency, labels, incident wording, branch names, or a production-looking failure.

An explicit controlling invocation may delegate a repository-defined delivery context, such as an emergency remediation context, only when all of the following are true:

- the upstream controller was explicitly invoked and owns authority to request that context;
- durable repository/GitHub evidence identifies the work item and requested context;
- current repository policy explicitly supports that context and resolves its authoritative development base/target/branch rules;
- the delegated context does not weaken Development requirements, ownership, TDD, tests, environment/configuration analysis, review, or `READY_FOR_CI` identity.

When those conditions hold, resolve the authoritative base/target from repository policy for the delegated context instead of substituting the repository's ordinary development base. The exceptional context may select a different approved delivery route; it is **not** permission to invent one, bypass safeguards, reduce required development validation, merge, publish, or close work.

If the delegated context is missing durable authority, unsupported by current repository policy, ambiguous, or contradicted by current PR/branch state, stop with a development-context blocker. Do not silently fall back to ordinary development because doing so could send an emergency candidate to the wrong integration target.

## Entry and ownership

1. Resolve repository, Issue/work contract, authenticated GitHub user, any explicitly delegated delivery context, and the current authoritative base/target under repository policy.
2. Read current Issue ownership/state.
3. If the Issue has no assignees, the first state-changing action for the work item MUST assign it to the authenticated GitHub user. Re-read the Issue and verify that assignment succeeded before continuing.
4. If the authenticated GitHub user is already an assignee, continue without changing ownership.
5. If the Issue has one or more assignees and the authenticated GitHub user is not among them, preserve the existing ownership and stop, reporting an ownership blocker.
6. Inspect current branch/PR state before creating anything. Reuse the work branch/PR only when it clearly belongs to the same work item, delivery context, target and current candidate.
7. Keep implementation in one non-default branch and one Draft PR unless repository policy explicitly requires another approved structure.

## Work-item linkage and Draft PR contract

When downstream Integration owns explicit work-item closeout, Development must keep the pull request link non-closing. Use the repository-defined non-closing representation; for a GitHub Issue with no stricter repository convention, use a standalone `Refs #N` line. In this mode Chat Coder must not use `Closes`, `Fixes`, or `Resolves` in the PR body, title, or implementation commit message to grant GitHub automatic close authority.

The Draft PR, `READY_FOR_CI`, downstream `READY_FOR_MERGE`, and Integration closeout must preserve the same controlling work-item identity. Before Development readiness, re-read the PR linkage and current work item; a missing, ambiguous, closing, or mismatched controlling identity is a Development work-surface blocker.

## Study before modification

Study architecture, relevant source, tests, current consumers, durable repository documentation, related merged work and the current authoritative base. Reconcile the plan with implementation reality without silently changing product requirements or public compatibility decisions.

Before production edits, establish the Test Impact decisions and prepare **one concise implementation plan** covering scope, affected areas, validation, risks, documentation/traceability, artifact/build impact when applicable, and the selected work surface. Obtain explicit approval from the active control authority unless the supplied work contract is already an approved/executable contract under repository policy.

That approval authorizes the bounded implementation loop. In-scope discoveries, failing regression tests and acceptance checks do **not** require new approval merely because they create another correction iteration. Re-approval is required only when the work would materially change approved scope, architecture, public/shared contracts, compatibility policy, destructive behavior, or another decision reserved to the control authority.

During Study, freeze a Test Impact plan for every behavior or contract change. The plan may remain internal when the execution surface does not need to display it, but its decisions must be reflected in implementation, review and candidate-bound evidence.

If the supplied contract has an unresolved required Architecture Gate, stop before production edits.

## Test Impact

Treat test strategy as a Development design decision rather than historical accumulation. Before implementation, establish a Test Impact plan equivalent to:

```text
Test Impact

Affected invariants:
- ...

Existing canonical coverage:
- ...

Coverage changes:
- reused:
- updated:
- consolidated:
- new:

Selected test level per invariant:
- ...

Heavy-test justification:
- NONE | <why a cheaper level would lose semantics>

Expected validation surface:
- ...

Repository-owned performance budget/tooling:
- <discovered authority | NONE>

Expected performance impact:
- negligible | low | material | unknown
```

Coverage is owned by invariant and canonical authority, not by issue history or raw test count. Before adding coverage, search the affected surface for the existing regression, existing canonical contract, higher-level integration authority, parameterizable variants, and duplicate semantic coverage. If the same invariant is already protected, prefer extending, parameterizing or consolidating that authority; add another level only when it protects a distinct boundary, failure mode or contract.

When coverage is consolidated or retired, preserve an auditable mapping:

```text
old coverage
-> protected invariant
-> retained canonical authority
```

The mapping must remain reconstructible from the plan, diff, review or other durable Development evidence.

Use this conceptual cost model only as a reasoning aid; consumer repositories do not need to adopt these labels:

```text
Tier 0 — pure/unit
Tier 1 — service/component
Tier 2 — persistence/integration
Tier 3 — real concurrency/external-system semantics
Tier 4 — migration/history/E2E/full-stack
```

Use the cheapest test level that preserves the complete invariant. Tier 3/4 tests, or any test the repository classifies as expensive/heavy, require a concrete Heavy-test justification explaining why a cheaper level would lose semantics.

Cost optimization must not replace a test with a cheaper level when that would lose real database, authentication, tenancy, locks, transactions, migrations, network, side effects, or equivalent system guarantees. A cheaper test must not replace integration or end-to-end authority merely because it executes faster; correctness and the complete invariant remain controlling.

When the repository exposes timings, budgets or regression checks, use the repository-owned performance tooling applicable to the changed validation surface. Compare the candidate against the repository-owned authority or baseline, treat a material regression outside repository policy as a Development finding, investigate before accepting the cost, and optimize safely within scope. If the cost is semantically necessary but exceeds policy, require the repository-defined authority or waiver. Do not reduce coverage, weaken assertions or downgrade the required semantic level to satisfy a performance budget.

When the repository does not define performance tooling or a budget, Chat Coder must not invent thresholds, percentages or universal timing limits and must not create performance infrastructure outside the work scope merely to measure the change. Record `Performance evidence: repository budget not defined`, evaluate qualitatively whether the candidate introduces a new expensive/heavy class, and continue when all actual repository contracts pass; the absence of a repository budget does not block Development by itself.

## Production artifact / build contract impact

Treat source correctness and production-artifact correctness as separate Development invariants whenever changed behavior depends on packaging, compilation, bundling, image construction, code generation, runtime assembly, deployment manifests, or equivalent build-time inclusion.

Before implementation, determine whether any affected invariant can be lost between reviewed source and the artifact/runtime contract that production actually executes. When applicable:

- identify the repository-owned build/package/runtime inputs that must carry the behavior into the production artifact;
- inspect existing artifact/build contract coverage before adding tests;
- select the cheapest deterministic evidence that proves the complete inclusion invariant, preferring structural or contract checks over heavyweight builds when they preserve the same semantics;
- use a real build/package/runtime check when cheaper evidence cannot prove that the production artifact contains and activates the required behavior;
- keep framework-, container-, compiler-, and deployment-specific details in repository-owned policy/tests rather than hardcoding them into this generic controller;
- treat a candidate as defective when source-level behavior is correct but the repository-owned production artifact/runtime contract omits, strips, shadows, or cannot activate it.

Do not infer that a successful source/unit suite proves artifact parity. Conversely, do not introduce an expensive production build solely for ceremony when an existing cheap deterministic repository-owned contract fully protects the same inclusion boundary.

Record the result in the Test Impact plan under the affected invariant and expected validation surface. If no affected behavior crosses a build/package/runtime boundary, artifact/build contract impact is `NOT APPLICABLE`.

## Implementation

### Execution integrity

Apply the canonical `software-development` Execution integrity rule throughout Development.
Complete every authorized and feasible obligation before reporting completion. An interruption,
unavailable dependency, unmet criterion, unresolved blocker, material deviation, or applicable required check
that was not run or did not pass is incomplete work. Optional checks and checks the contract
explicitly declares not applicable do not become blockers. Continue authorized in-scope corrections
without another approval; when work cannot continue, report the concrete blocker, remaining work,
and next action already authorized by the contract. Claims must match evidence actually produced.
Do not use placeholders, weaken tests, or skip applicable failure paths to manufacture readiness.

Execute the approved work as one bounded implementation loop:

```text
RED / reproduce / diagnose
-> minimal in-scope change
-> focused validation
-> inspect evidence
-> batch related corrections
-> repeat until the candidate is ready to freeze
```

For behavior changes use RED -> minimal GREEN -> refactor. Keep scope bounded to the work contract. Never invent a canonical command: discover validation from current repository-owned documentation, scripts, package metadata, Development validation contract, CI profile, or executable workflows.

Acceptance criteria are evidence requirements, not lifecycle phases. A heavy A/B run, migration check, artifact proof, external-system check or regression suite may be essential, but it remains part of the implementation loop unless repository policy explicitly defines a separate authority boundary.

For every behavior or contract change, inspect the existing tests that cover the affected surface before adding or modifying tests. Treat the affected test suite as part of the implementation contract:

- preserve tests for behavior that remains valid;
- update tests whose approved expected behavior intentionally changed;
- remove tests only when the behavior or contract they verify was intentionally removed or superseded;
- consolidate or remove materially duplicate or overlapping tests when they provide no meaningful additional coverage or diagnostic value, while preserving distinct boundary cases, regressions, failure modes and contracts;
- prefer updating, extending, parameterizing or consolidating existing tests when that provides the required coverage without reducing clarity or diagnostic value;
- remove test-only fixtures, helpers, mocks, snapshots or data that became unreachable or unused because of the change;
- do not leave obsolete tests skipped, disabled, commented out, or asserting superseded behavior.

Test-count growth is not a goal. Add new tests only for meaningful missing coverage, and leave the smallest clear suite that adequately describes and protects the intended current behavior. Never remove, weaken, bypass or broaden a test merely to make validation pass.

### Candidate batching and dependent-branch propagation

Treat one logical correction batch as one candidate publication. When one RED result exposes several related stale fixtures, assertions, mappings or bounded implementation defects, investigate the complete failing evidence first and batch the related corrections before publishing the next candidate whenever that can be done safely. Do not create a new remote candidate merely because the next individual edit is known.

When repository policy explicitly uses dependent or stacked implementation branches, distinguish:

- **stack propagation** — move an exact parent implementation candidate into a dependent child implementation branch;
- **branch reconciliation** — synchronize with an authoritative base only when repository policy explicitly requires it or an actual conflict/incompatibility requires Development action;
- **final integration** — move a qualified implementation candidate into its canonical integration target.

Stack propagation changes the child candidate and invalidates child-bound validation/review evidence. It does not by itself consume the parent branch's integration lifecycle or prove the parent is integrated into its canonical target. Base advancement alone is not a reason to manufacture a new candidate.

## Development readiness validation

Focused tests are iteration evidence; they are not sufficient by themselves for `READY_FOR_CI` when the repository defines broader cheap deterministic checks for the changed surface.

Immediately before the terminal development review and handoff, discover and run every applicable cheap deterministic development check owned by the repository on the exact candidate that will be handed off. Before those checks, identify repository-owned derived artifacts that repository-owned instructions, tooling, or policy explicitly declare to be versioned contracts and whose authoritative inputs changed; synchronize those artifacts with the repository-owned generation or synchronization mechanism rather than editing generated output by hand. At minimum:

- for changed behavior, verify that the affected pre-existing tests were reviewed and that the resulting suite contains no known assertions for superseded behavior, materially duplicate coverage without independent value, or test-only artifacts made obsolete by the change;
- reconcile the frozen Test Impact plan with the final suite: every affected invariant has a retained canonical authority, every new expensive/heavy test has a current justification, and every consolidation still maps the protected invariant to its retained authority;
- when repository-owned performance tooling, timings, budgets or regression checks apply to the changed validation surface, run them on the exact candidate, investigate any out-of-policy regression as a Development finding, and require any repository-defined waiver before readiness; when no such authority exists, record that performance evidence is not defined rather than inventing a gate;
- synchronize every applicable repository-owned derived artifact explicitly declared as a versioned contract and affected by changed inputs, such as generated API/schema clients, schemas, snapshots, inventories/manifests, and equivalent code-generation outputs; when the repository defines a deterministic freshness, idempotence, or diff check for that versioned contract, rerun it and require no unexpected diff after the expected outputs are part of the candidate;
- do not create, add to Git, or require snapshot freshness for a reproducible diagnostic/report output merely because the repository can generate it; a test inventory, generated test manifest, or equivalent report is a synchronization prerequisite only when repository-owned policy explicitly declares that output to be a versioned contract;
- for backend behavior or contract changes, run the narrow regression target plus the repository's standard backend development validation when one is defined;
- for frontend behavior or contract changes, run the repository's canonical complete frontend unit-test suite, plus repository-defined lint and typecheck checks when they are part of the cheap development contract;
- run any other cheap deterministic contract check that repository instructions, scripts, or repository-owned Development/CI contracts explicitly require before Qualification.
- when an affected invariant depends on packaging/build/runtime inclusion, execute the repository-owned artifact/build contract evidence selected in Test Impact and require it to prove that the production artifact/runtime retains and can activate the reviewed behavior; source-level tests alone are insufficient for that invariant.
- validate every applicable cheap repository-owned work-surface guard for the Draft PR, including required work-item linkage, branch/target topology, Draft lifecycle state and equivalent metadata contracts; do not emit `READY_FOR_CI` while a required work-surface guard is RED, stale or unknown.

### Execution backends for Development validation

Development requirements do not weaken merely because the active Chat client cannot execute them locally. Resolve where the required checks can run using `_protocol/delivery/DEVELOPMENT_VALIDATION.md` when that shared protocol is available:

1. Prefer direct execution in the active development environment when it can correctly run every applicable required check.
2. If direct execution is unavailable, look for a current repository-owned remote Development contract, canonically `.coferlandia/development/validation.json`, validate its fingerprint and declared GitHub workflow/gate, and read its declared submission mode.
3. When that contract is absent and an installed `coferlandia-ci-adapter` supports remote Development adaptation, Chat Coder may explicitly delegate only the minimum bootstrap needed to execute its required Development checks. Derive commands, services, runner labels, shell and paths from repository truth; never invent them.
4. If the contract declares `existing-pr-events`, create or reuse the one allowed Draft PR before remote validation and observe its declared event-driven Development gate. When `submission.trigger.kind` is `pull-request-label`, first reconstruct current PR/head/base/fingerprint and compatible runs; add the declared label only when fresh execution is needed and no compatible queued/running/successful request exists. Respect declared base branches. Keep the label through bounded, atomically published correction candidates so synchronization requests fresh validation; do not publish intermediate edits while armed. After current GREEN evidence and final review, remove the label before writing READY_FOR_CI. This Development stage leaves the PR Draft: only an already-resolved GITHUB_NATIVE `ci` owns the Ready transition; `chat dev` stops and explicit LOCAL follows its own lifecycle. If that mode also declares an exact-head dispatch fallback, use the fallback only when the normal event surface cannot produce fresh evidence for the current Draft candidate.
5. If the contract declares primary `workflow-dispatch-exact-head`, do not wait for or manufacture a PR event. Dispatch only the repository-declared trusted control ref (`control_ref`) with the current Draft PR number plus exact current head SHA, after checking for a compatible queued/running/completed request so reentry does not create duplicates. Never dispatch the candidate branch as control-plane authority.
6. Observe only the declared Development gate for the exact current PR head SHA and current Development contract fingerprint. Pending, skipped, cancelled, stale, superseded, old-SHA or old-fingerprint evidence is not GREEN.
7. Queued, waiting, requested, pending or in-progress Development evidence is non-terminal. During the active execution, continue observing the authoritative exact-SHA gate when the available GitHub surface permits it. If the external run remains non-terminal beyond what the active execution can observe, report `Development workflow = WAITING_CI` with the exact PR, candidate SHA and run/check identity. On reentry, reconstruct current PR/head/fingerprint/run state from GitHub and consume the existing result; do not blindly submit a duplicate run.
8. If the Development gate is RED, classify it explicitly as a **Development** failure, inspect its exact failing job/log, make only bounded in-scope corrections, produce one new batched candidate, and repeat Development validation. For same-candidate infrastructure failure/cancellation, recheck current Draft/head/base/fingerprint and allow one rerun of the failed/cancelled request per recovery pass; consume its latest attempt. Repeated failure is an environment blocker. Do not toggle labels or manufacture commits for retries. Never report a remote Development gate failure as Qualification failure; Qualification has not started before a current durable `READY_FOR_CI`.
9. Block only when no authorized Development execution backend can produce fresh evidence for the exact candidate, or when the repository facts needed to adapt a missing remote surface are ambiguous.

Remote Development validation is still **Development**. It must not invoke or reuse Qualification merely as a workaround, select a Qualification strategy, satisfy `.coferlandia/ci/profile.json`, emit `READY_FOR_MERGE`, merge, publish or deploy. A remote workflow itself never writes the durable `READY_FOR_CI`; Chat Coder evaluates the evidence and owns that handoff after review.

### Environment / configuration impact

Before `READY_FOR_CI`, inspect the exact candidate for additions, removals, renames, changed defaults, changed requirements, or changed semantics affecting environment variables, secrets or deployment-owned credentials, application settings/configuration fields, compose/container inputs, deployment/runtime-required values, or repository-owned environment examples/templates.

Compare the resulting runtime/configuration contract against repository-owned examples, documentation, deployment configuration, validation mechanisms and the authoritative base. Always classify the candidate explicitly as:

```text
Environment change: YES | NO
```

`YES` means the candidate changes the environment/configuration contract an operator, deployment or runtime must understand, even when application code provides a development default. When `Environment change: YES`, record every affected variable or configuration input with at least:

```text
- <name>
  Change: added | removed | renamed | semantics/default changed
  Production required: YES | NO | CONDITIONAL
  Expected value/default: <non-secret description>
  Secret: YES | NO
  Deployment action: <required action or NONE>
```

Never expose secret values. Synchronize `.env.example` or the repository's equivalent environment template when applicable, and update repository-owned deployment/runbook documentation when the operational contract changed. Discover and execute any repository-owned deterministic environment/configuration contract checker. If required environment documentation, synchronization, deployment instructions, or deterministic validation is missing, stale, contradictory or no authorized Development execution backend can execute it, treat that as a development blocker.

Do not emit `READY_FOR_CI` while an applicable required development check is failing, skipped, unknown, stale, or was run against an older candidate SHA. A required versioned derived artifact that is missing, stale, manually approximated instead of produced by the repository-owned mechanism, or would still change under an applicable deterministic generation/freshness check is also a development blocker. Reproducible diagnostic/report outputs that are not repository-declared versioned contracts are not required candidate files and do not block readiness solely because a committed snapshot is absent or stale. When local execution is unavailable, require fresh repository-owned remote Development evidence rather than reporting readiness without execution.

These checks establish source-candidate development readiness only. They do not replace Qualification against the repository's effective or synthetic merge candidate.

If Chat Coder is resumed after a Qualification failure, first identify the exact failing command/assertion and the validation/effective-candidate SHA that produced it. Correct the implementation when it violates the work contract; update or remove a test or contract only when it is demonstrably stale or superseded relative to the approved behavior. Never weaken, delete, bypass, or broaden an assertion merely to make CI green.

## Review

During the implementation loop, continuously inspect changed behavior and fix obvious in-scope defects; this is normal development, not a separate formal review phase.

After the implementation loop is complete, **freeze one exact candidate** and perform one holistic Development review against the work contract, final diff and Test Impact decisions. Fix every Critical/Important finding.

Start that terminal review from the authoritative work contract rather than the implementation
summary. Check contract-to-code for every obligation and applicable failure path, code-to-contract
for unauthorized scope or behavior, and evidence-to-claims for unsupported readiness, validation,
or completion claims. Treat omissions as review findings even when no changed line or existing test
points to them.

A material correction after the terminal review unfreezes the candidate and returns to the implementation loop. When corrections are complete, freeze the new exact candidate and rerun the applicable Development validation plus the terminal holistic review. Do not preserve stale candidate-bound review evidence.

Terminal development review state:

```text
Implementation = COMPLETE
Test impact = <reused/updated/consolidated/new summary>
Heavy test impact = YES | NO
Performance evidence = <repository-owned evidence | NOT DEFINED>
Review Critical = 0
Review Important = 0
```

When `Heavy test impact = YES`, the evidence must identify the concrete justification without dumping a full test inventory.

## Freeze candidate and base observation before handoff

Development freezes the source candidate; Qualification owns compatibility with the **current effective/synthetic merge candidate**.

1. After the implementation loop is complete, freeze the exact PR head that will receive terminal Development validation/review.
2. Re-read the authoritative development base and record its exact SHA as `Base SHA observed`.
3. Do **not** mutate/currentize the branch merely because the authoritative base advanced. Base movement alone does not invalidate Development evidence for an unchanged candidate.
4. If repository policy explicitly requires pre-Qualification branch synchronization, or an actual conflict/incompatibility prevents Development from producing a valid candidate, use only the repository-approved reconciliation method. Any head change creates a new candidate and requires fresh applicable Development validation plus final review.
5. Otherwise preserve the frozen head. Qualification must combine or evaluate that candidate against the then-current authoritative base according to repository policy and fail closed if the effective/synthetic merge candidate cannot be constructed or qualified.

A direct candidate/head change always invalidates `READY_FOR_CI`. A base-only change does not; Qualification re-resolves the current base and effective candidate. If Qualification finds a real conflict, merge-candidate construction failure, or an explicit repository synchronization requirement, it returns `DEVELOPMENT_RECONCILIATION_REQUIRED` with concrete evidence rather than forcing routine currentization.

## Durable READY_FOR_CI handoff

Create or update one idempotent managed PR comment using the shared contract in `_protocol/delivery/READY_FOR_CI.md` and marker:

```html
<!-- coferlandia-ready-for-ci:v1 -->
```

It must bind at least:

The shared protocol is authoritative; this executable example must remain field-complete with its canonical required-field block.

```text
State: READY_FOR_CI
Schema: 1
Issue: <identity>
PR: <number>
Branch: <branch>
Candidate SHA: <exact current PR head>
Base SHA studied: <exact authoritative base studied>
Base SHA observed: <exact authoritative base observed when the candidate was frozen>
Implementation: COMPLETE
Development validation: <fresh evidence for every applicable required development check, including remote run/gate + Development fingerprint when used>
Development evidence: <concise proof containing candidate:<exact current PR head SHA>>
Environment change: YES | NO
Environment evidence: <NONE or concise candidate-bound evidence including affected inputs and deployment actions>
Review Critical: 0
Review Important: 0
Next stage: Qualification
```

Immediately before writing it, re-read the PR and prove `Candidate SHA == current PR head SHA`. Re-read the PR target and authoritative base and ensure the target still matches the repository-authorized delivery context. Record the current base as `Base SHA observed`; do not mutate the candidate solely because that base moved. Re-resolve the controlling work-item linkage and require that it is the same controlling work-item identity recorded in `Issue:`; Development must not hand Qualification a PR whose work-item identity is ambiguous or closing by side effect. The handoff is development evidence, not merge authority. Any later head change makes it stale; a target/context mismatch blocks the handoff until reconciled.

## Terminal report

When Development is the terminal resolved stage, return:

```text
Development workflow = READY_FOR_CI
Issue = <identity>
Assignee = <authenticated GitHub user>
Delivery context = STANDARD | <explicit repository-approved context>
PR = <number> / Draft
Branch = <branch>
Candidate SHA = <sha>
Base SHA studied = <sha>
Base SHA observed = <sha>
Validation = <fresh evidence for every applicable required development check on the frozen candidate>
Test impact = <reused/updated/consolidated/new summary>
Heavy test impact = YES | NO
Performance evidence = <repository-owned evidence | NOT DEFINED>
Environment change = YES | NO
Environment action = <NONE or concise deployment/operator action>
Environment variables = <NONE or concise affected-variable list without secret values>
Review Critical = 0
Review Important = 0
Next owner = <next resolved controller/surface or NONE>
```

When `Environment change = YES`, the terminal report must make the operational consequence visible without requiring the user to inspect the PR comment. Do not use ambiguous wording such as "may require" when the candidate-bound analysis can classify the change.

When a resolved downstream stage follows, the same candidate-bound report is internal handoff evidence rather than top-level completion. Do not wait for final CI inside Development and do not perform another controller's responsibility; continue only by yielding to the next stage already resolved by the registry, an explicit composition, or a previously explicit higher-level controller.