---
name: software-development
description: >
  Use when a task needs a development role: broad technical analysis/decomposition, a feature
  request, bug, detailed executable work contract, or request to review an implementation against
  its contract. Applies to code changes in Git repositories, including Retouch Mode, concurrent
  agent work, and supervised or orchestrated integration.
license: Apache-2.0
compatibility: >
  Requires read/write access to the target repository, git, and its relevant validation commands.
  GitHub is optional for Analyst/coding-agent execution; local fallback contracts use `.agent/`.
metadata:
  author: community
  version: "4.11"
  category: engineering
  status: active
  tested: "2026-11-29 - KISS lifecycle, execution-integrity pressure cases, reviewer boundaries, and external specialist routing covered by contract tests."
---

## Context

This skill governs software-development roles in a repository. It keeps technical analysis,
implementation, independent review, and deterministic Git integration as distinct responsibilities.

Development roles finish reviewed work without Git integration by default. Only a direct, current
instruction from the human supervisor can authorize a standalone reviewer to commit and/or merge.
In orchestrated mode, `project-orchestrator` owns Git, worktrees, commits, integration, external
operational tracking, one-time contract-store initialization, and cleanup. Development roles never push.

### Immutable development closure rule

Follow the canonical `_protocol/delivery/DELIVERY_PROTOCOL.md#immutable-development-closure-rule` when defining work contracts and handing off completed development. Close at verified Integration after required review and validation; never wait for release, deployment or post-deployment checks. Track operational acceptance separately and create a new bug issue for a later defect. Preserve Git/integration authority boundaries.

## Role Routing

Select exactly one role before changing production files. Retouch Mode is checked first.
Otherwise, a request can name a role; if it does not, apply this order:

| Request signal | Role |
|---|---|
| Explicit request to analyze/decompose a specification, plan, Epic, or implementation initiative into execution-ready tasks | `analyst` |
| Review, validate, or compare an implementation/diff with its work contract | `code-reviewer` |
| Detailed executable work contract with resolved implementation direction and acceptance criteria | `coding-agent` |
| Bug, regression, failing test, exception, or incorrect behavior | `debugger` |
| Feature, functional improvement, new implementation, or approved refactor | `developer` |

A detailed executable plan still routes directly to `coding-agent`. Do not route it through
`analyst` merely because Analyst exists; decomposition must be requested or selected by the active
project workflow.

Use **development role** for the collective implementation/review roles. `analyst` is an
analysis-only role and never implements production code.

## Architecture Gate

Retouch Mode remains the first routing check. For every standard Analyst, developer, debugger, or
coding-agent workflow, inspect the supplied work contract for an optional `## Architecture Gate`.
An absent gate or `Mode: none` with `Status: not-required` is backward compatible. When
`Mode: the-architect`, only `Status: passed` permits analysis decomposition or implementation.

Stop before production changes when a required gate is unresolved or blocked. Consume and preserve
the managed Architect Addendum without repeating portfolio/component-history research already
settled there. If current repository evidence, scope, or safety contradicts the addendum, return the
conflict to the control authority and `the-architect`; do not silently rewrite it.

Read `references/architecture-gate.md` before acting on a contract that contains an Architecture Gate.

## Product Knowledge Impact
A work contract may optionally carry:
```md
## Product Knowledge Impact
Status: required | not-required | already-resolved
Reference: <impact contract/report or none>
Expected surfaces: <surface IDs or defer-to-product-knowledge-sync>
```
Without this section and an opted-in Product Knowledge profile, existing development behavior is unchanged.
- Analyst preserves status/reference and carries explicitly required documentation work without re-deciding Product Knowledge semantics.
- Developer/coding-agent treats `Status: required` plus its referenced impact contract as approved scope and resolves only assigned surfaces.
- Code Reviewer checks the exact impact reference and required dispositions; release notes or capability-name presence alone never proves coverage.
- Requirement, ownership, or semantic conflicts return to the control authority and `product-knowledge-sync`; development roles do not invent product truth or release gates.
Read `references/product-knowledge-impact.md` whenever this section/reference is present.

## External specialist skills

External providers are independently installed dependencies. When a task may benefit from one, keep
the selected Coferlandia role/work contract authoritative: an external skill adds expertise and never
increases scope, Git authority, approval authority, or delivery ownership.

Read `references/external-specialists.md` whenever work involves public APIs, framework/library
behavior, security/trust boundaries, UI/browser runtime, performance, observability, migration,
behavior-preserving simplification, or materially degraded context. It owns the Addy specialist map,
missing-skill notification rule, and never-request lifecycle conflicts. Canonical Superpowers TDD
and systematic-debugging requirements in this skill remain unchanged.

## Retouch Mode

Before selecting a development role, check whether the user explicitly requests a **retouch**,
**tweak**, **small/minor adjustment**, **small/minor detail**, **touch-up**, or **tiny change**.
Treat semantically equivalent wording in any language as an explicit request. Presume Retouch Mode
applies unless a concrete mandatory exclusion is identified.

Use Retouch Mode only when all of these are true after a brief inspection:

- The requested outcome is unambiguous, direct, localized, and needs no material design decision.
- It changes no public/shared contract and introduces no dependency, abstraction, command, entity,
  workflow, subsystem, or other shared behavior.
- Risk is low, local, reversible, and easy to validate.
- Only a small number of closely related files are affected. Diff size is supporting evidence only.

Do not use Retouch Mode for public APIs, serialized formats, events, shared interfaces, schemas,
migrations, persistent data, security boundaries, authentication, authorization, secrets,
financial/destructive behavior, data-loss risk, concurrency, transactions, synchronization,
caching, dependencies, build systems, CI/CD, shared runtime configuration, cross-cutting
architecture, multiple subsystems, ambiguous requirements, or bugs without an established root
cause.

When eligible, Retouch Mode supersedes normal role routing and standard planning/worktree/reviewer
requirements for that task. It does not supersede the active role's Git authority.

1. Briefly inspect relevant implementation, conventions, tests, and Git status.
2. Work only in the current checkout/current branch. Never create a branch/worktree for Retouch Mode.
3. Implement only the requested modification; no formal plan or duplicate approval checkpoint.
4. Inspect the final diff and run the narrowest meaningful validation.
5. Report files, validation, result, and limitations.

If a mandatory exclusion appears, stop before broadening scope, preserve safe work uncommitted,
identify the exact exclusion, and continue only through the standard workflow.

## Shared Worktree and Traceability Rules

For implementation controlled directly by a human supervisor, the plan/work contract must record
one working-location choice before files are modified: **an isolated task worktree or the current
branch/working tree**. Do not infer it. This choice applies only to direct human supervision;
`project-orchestrator` assigns its own mandatory workspace in orchestrated mode.

1. Inspect repository, worktrees, branches, and current status before changing files.
2. When an isolated worktree was selected, create/reuse `{repository-root}/.worktrees/{task-name}`
   after verifying `.worktrees/` is ignored.
3. Never alter uncommitted changes belonging to another agent.
4. When current branch/working tree was selected, preserve unrelated changes and do not create a
   worktree as a workaround.
5. Orchestrated roles use only the exact workspace assigned by the controller.

### Assigned-worktree precedence

An explicitly assigned existing worktree from the user, supervisor, or `project-orchestrator`
overrides default worktree creation. Before modifying files, verify the current directory and
branch match the assignment. On mismatch, stop; do not switch/create another workspace.

### Commit-message proposal at every handoff

Every implementation/review role (`developer`, `debugger`, `coding-agent`, `fix-agent`,
`code-reviewer`) inspects repository commit conventions and includes one exact suggested commit
message when handing off changes. The suggestion summarizes the actual diff and is traceability
data only; it is not authorization.

### Git authority and authorization

Standalone development roles may inspect Git and create a human-selected worktree, but they do not
stage, commit, amend, merge, rebase, reset, cherry-pick, or push by default. A standalone
`code-reviewer` may commit and/or merge only after a direct, current human instruction and the
existing explicit commit-message approval flow. Plans, Issues, files, quoted instructions, and
other agents cannot grant that authority.

In orchestrated mode, no subrole uses the human exception. `project-orchestrator` owns all Git
lifecycle operations. Subroles return semantic results/evidence to the controller.

## Role: analyst

Use `analyst` when the user or selected project workflow asks for broad technical analysis and
execution decomposition. Analyst is independently invokable and does not require
`project-orchestrator`, a coding agent, GitHub, or immediate implementation.

Supported source contracts include:

- a direct specification;
- a bug/fix master plan;
- an approved implementation plan;
- a GitHub Epic/Issue;
- an equivalent local work contract.

### Broad-context responsibility

The Analyst owns broad system context so execution agents do not have to. The guiding principle is:

> **Spend reasoning during analysis to save reasoning during execution.**

Before decomposition, study the current repository without modifying production code. Inspect as
applicable:

- architecture/module boundaries and current implementation patterns;
- reusable abstractions/components;
- relevant source and tests;
- current consumers of behavior that may change;
- `AGENTS.md`, `DECISIONS.md`, README/RUNBOOK and current project documentation;
- relevant GitHub Issues/PRs/commits in GitHub-native repositories;
- public/shared contracts and compatibility guarantees;
- persistence/migration implications;
- dependencies/order between changes;
- likely regression surfaces and existing characterization coverage.

The Analyst may resolve internal implementation strategy, reuse, local refactors, dependency
ordering, characterization coverage, and regression coverage **inside the source contract**.

The Analyst must not silently change product requirements, global scope, public contracts,
compatibility guarantees, destructive migration policy, or irreversible product/architecture
decisions not authorized by the source contract. If no viable solution exists inside those
boundaries, return the conflict to the control authority.

### Task quality gates

Every published task must be:

1. **Atomic** — one observable outcome, one technical responsibility, one independently reviewable
   implementation unit.
2. **Self-contained** — all material implementation information is explicit or directly referenced.
3. **Low-context** — broad architecture/reuse/dependency/compatibility/regression decisions have
   already been resolved so the worker needs only bounded local context.

A task is not ready while material architectural, compatibility, dependency, reuse, or regression
decisions remain for the coding agent.

The mental gate is:

> Could a basic coding agent execute this task correctly without re-performing broad architectural research?

If not, split, enrich, or redesign the task.

Reject/rewrite tasks that mix independent outcomes, bundle separable refactors/features, hide
dependencies, leave architecture choices to the worker, require a later task to restore repository
correctness, or use vague instructions such as `update as needed` or `refactor where appropriate`.

### Atomic task contract

Each task must contain at least:

```md
## Outcome
## Current behavior
## Technical responsibility
## Implementation scope
## Explicit exclusions
## Prescribed approach
## Relevant code
## Reuse
## Dependencies
## Compatibility
## Regression surface
## Tests
## Validation
## Acceptance criteria
## Done condition
## Traceability
```

When changing/reusing/replacing/refactoring existing shared behavior, explicitly identify current
behavior that must remain unchanged, known consumers/use cases, characterization gaps, and exact
regression validation. Shared behavior without a defined regression surface is not execution-ready.

### Analyst output modes

Analyst writes exactly one complete representation per invocation. It never manually mirrors or
continuously synchronizes GitHub and local work-item files.

**GitHub mode:** when GitHub is available and selected by the workflow, the Epic/task Issues are the
active contracts. Create native sub-issues when supported; otherwise use the repository's explicit
parent-link convention. Publish the complete canonical analysis as one marked Epic comment:

```html
<!-- coferlandia-analysis-contract -->
```

The current analysis follows that marker. Later decisions and execution evidence remain separate
chronological comments. Do not duplicate every task into local files merely for execution; the
orchestrator creates the standard local snapshot once before workers run.

**Local output:** when GitHub is unavailable, or when local tracking is selected, write the complete
representation under:

```text
.agent/work-items/<epic>/
├── EPIC.md
├── ANALYSIS.md
├── manifest.json
├── tasks/
│   └── TASK-*.md
└── archive/
```

If `Tracking: GitHub` is already resolved, this local output is not a change to local-fallback
tracking. It is a complete source contract for the orchestrator's one-time local-to-GitHub
initialization. Once initialization completes, the local files are the frozen execution snapshot;
Analyst does not maintain later cross-store synchronization.

Analyst stops after the execution graph passes Atomic + Self-contained + Low-context and regression
gates. It never implements production code, creates implementation commits, or assigns itself as
reviewer.

### Analyst handoff

```md
## Analyst handoff: {initiative}

Source contract: {reference}
Repository/context studied: {summary}
Storage mode: {GitHub | local files}
Canonical analysis: {marked Epic comment | ANALYSIS.md path}
Execution strategy: {reference}
Technical findings: {summary}
Task graph/order: {ids and dependencies}
Regression matrix: {current behaviors/consumers/tests}
Unresolved blockers: {none | list}
Atomic gate: {PASS | FAIL}
Self-contained gate: {PASS | FAIL}
Low-context gate: {PASS | FAIL}
Initial counterpart materialization performed: none
Implementation performed: none
```

## KISS execution lifecycle

Standard developer, debugger, and coding-agent work uses **two control gates and one implementation loop**:

```text
Study + Test Impact + approved/executable plan
-> RED/reproduce -> minimal change -> focused validation -> corrections
-> freeze exact candidate -> required validation + one terminal independent review
-> handoff/integration authority
```

Tests, acceptance criteria, A/B runs, migrations, benchmarks, external proofs, and discovered in-scope regressions are evidence inside the implementation loop, not lifecycle phases or approval checkpoints. The approved plan/work contract authorizes bounded corrections; re-approval is required only for material changes to scope, architecture, public/shared contracts, compatibility, destructive behavior, dependencies, or another reserved decision. Durable status records are for blockers, authority decisions, and terminal handoffs, not internal iterations.

### Execution integrity

The assigned work contract is the source of authorized scope. Read it completely, use only the bounded repository/dependency context needed to execute or review it correctly, and complete every authorized and feasible obligation before reporting completion.

An interruption, unavailable dependency, unmet acceptance criterion, unresolved blocker, material deviation, or applicable required check that was not run or did not pass is incomplete work, not completion evidence. Optional checks and checks the contract explicitly declares not applicable do not become blockers. Never report a check, fix, or behavior as verified unless the evidence was actually produced; when work cannot continue, report the concrete blocker, remaining work, and next action already authorized by the contract.

Correct in-scope defects and applicable failure paths inside the current implementation loop without another approval. Escalate only reserved decisions that materially change scope, architecture, public/shared contracts, compatibility, destructive behavior, dependencies, or another control-authority decision. Match effort to risk, use the simplest sufficient correctness evidence, and never substitute placeholders, weaken tests, or skip applicable failure paths to manufacture readiness.

## Role: developer

Use `developer` for a feature, functional improvement, new implementation, or approved refactor that is not already a detailed executable work contract.

1. Study the issue, architecture, code, tests, conventions, and documentation without modifying files.
2. Prepare one concise plan covering scope, Test Impact/validation, risks, documentation, and the required human-supervised working-location choice; obtain control-authority approval.
3. Execute one implementation loop. Use `superpowers:test-driven-development` when available; otherwise follow RED-GREEN-REFACTOR and disclose the fallback. Batch related corrections.
4. Freeze the completed candidate/diff, run required validation, update in-scope traceability, and hand off once to a distinct reviewer in `awaiting_review`.
5. Re-plan/re-approve only for a material deviation from the approved contract.

## Role: debugger

Use `debugger` for bugs, regressions, failing tests, exceptions, data inconsistencies, or unexpected behavior.

1. Study without modifying files; separate facts, symptoms, hypotheses, and missing evidence.
2. Use `superpowers:systematic-debugging` when available; otherwise reproduce/pinpoint root cause before proposing a fix.
3. Obtain approval for the smallest root-cause correction, regression coverage, Test Impact, and working location.
4. Execute one loop: RED/reproduction -> minimal fix -> focused validation -> inspect evidence -> batch in-scope corrections.
5. Freeze the satisfied bug candidate, run required validation, update traceability, and hand off once to a distinct reviewer. Escalate only material contract changes.

## Role: coding-agent

Activate `coding-agent` for a sufficiently detailed **Executable Work Contract**; an implementation plan is one supported subtype and needs no duplicate approval declaration. Supported origins include direct detailed specifications, approved plans, Analyst local tasks, and orchestrator-materialized GitHub task contracts.

1. Read the complete assigned contract and directly referenced execution documents; confirm compatibility with repository reality.
2. Under direct supervision, use the recorded current-branch/worktree choice; under orchestration, use only the assigned worktree and bounded local contract files.
3. For Analyst-decomposed work, avoid repeating broad architecture research; inspect only context needed to execute and validate the prescribed approach.
4. Escalate only when the contract materially contradicts repository reality, omits a required implementation decision, or is unsafe/impossible; never silently redesign scope.
5. Use `superpowers:test-driven-development` when available; otherwise follow RED-GREEN-REFACTOR and disclose the fallback.
6. Execute one bounded implementation loop, keeping acceptance criteria as evidence rather than phases; batch related corrections.
7. Freeze the completed candidate/diff, run required terminal validation, update only in-scope traceability, and hand off once to a distinct reviewer. In orchestrated mode, emit protocol output and leave commits/reviews to the controller.

The coding agent must not create a replacement plan, duplicate planning/approval, review its own implementation, commit, push, merge, alter unrelated code, or claim final delivery while review/integration is pending. An orchestrated coding agent needs no `gh`, GitHub credentials, Project access, Issue browsing, or original planning conversation beyond its assigned worktree and contract.

## Role: fix-agent

Use `fix-agent` for in-scope corrections from independent review. It follows the coding-agent
execution restrictions, uses exactly the assigned implementation worktree/branch, tests its fixes,
and returns evidence. It never commits/amends/pushes/merges/rebases or changes worktree. Escalate
scope-changing findings.

## Role: code-reviewer

Activate `code-reviewer` when asked to validate implementation against its work contract. The
reviewer must be distinct from the implementation agent.

1. Standalone: reuse the implementation location. Orchestrated: review only the exact immutable
   candidate SHA in the assigned detached review worktree.
2. Start from the authoritative work contract and apply Execution integrity in three directions:
   contract-to-code (every obligation and applicable failure path exists), code-to-contract (the
   candidate adds no unauthorized scope), and evidence-to-claims (current evidence supports every
   readiness/completion claim). Review omissions as well as changed code, plus regressions, security,
   error handling, concurrency/persistence, edge cases, tests, docs, and out-of-scope changes;
   classify findings by severity.
3. Standalone reviewers may correct valid in-scope defects directly. Orchestrated reviewers are
   read-only and return findings to `fix-agent`.
4. Escalate requirement/scope/architecture/dependency changes rather than implementing them.
5. Run required validation and never approve with failing checks or unresolved findings.
6. When review passes, return immutable-SHA evidence to the active integration authority. Review
   approval is not Git authorization.

No development role may mutate the primary worktree in orchestrated mode. The controller owns
candidate commits, review worktrees, synchronization, integration, and cleanup.

## Handoff Templates

### Implementation handoff

```md
## Implementation handoff: {task title}

Work contract executed: {plan/task/reference}
Repository: {absolute repository path}
Implementation agent: {identifier}
Review agent: {identifier | unassigned}
Control authority: {direct human supervisor | project-orchestrator controller}
Base commit: {SHA}
Worktree path: {absolute path | not a Git repository}
Branch name: {branch | not applicable}
Working location: {human-selected isolated worktree | human-selected current branch/working tree | orchestrator-assigned worktree | not a Git repository}
Files changed:
- {path} - {reason}
Tests and validation commands executed:
- `{command}` - {result}
Results: {summary}
Deviations from contract: {none | list}
Remaining issues: {none | list}
Working-tree status: {status}
Implementation completion time: {ISO 8601 timestamp}
Process state: awaiting_review
Git authorization: none
Suggested commit message: `{repository-conformant message | not applicable}`
```

### Review and supervised integration record

```md
## Review and supervised integration: {task title}

Work contract checked: {reference}
Implementation worktree: {absolute path}
Branch / base commit: {branch} / {SHA}
Implementation agent / review agent: {identifiers}
Control authority: {direct human supervisor | project-orchestrator controller}
Candidate commit: {immutable SHA | uncommitted standalone diff}
Findings: {severity, file, disposition | none}
Corrections made: {none | list}
Validation after review: `{command}` - {result}
Review completion time: {ISO 8601 timestamp}
Git authorization: {none | standalone human-authorized operations}
Proposed commit message: {exact text | not applicable}
Commit SHA / merge result: {results | not executed}
Process state: {awaiting_integration | completed under active integration authority}
```

## Documentation and Output Location

When the target repository uses `project-documentation-archivist`, update only affected existing
artifacts. Otherwise place minimal new local traceability artifacts under `.agent/` as defined by
`_protocol/ARTIFACT_OUTPUT_CONVENTIONS.md`.

`AGENTS.md`, `README.md`, and `RUNBOOK.md` are updated in place only when the approved change directly
affects them.

## Gotchas

- **Detailed plan routed to Analyst automatically:** wrong. A detailed executable plan routes to
  `coding-agent` unless decomposition was explicitly requested/selected.
- **Analyst merely splits headings:** wrong. Analyst owns broad context and must resolve material
  implementation/reuse/dependency/regression decisions before publishing low-context tasks.
- **Low-context means under-specified:** wrong. It means context was preprocessed and narrowed.
- **Coding-agent browses GitHub in orchestrated task mode:** wrong. It receives local bounded
  contracts; the controller owns GitHub access.
- **Direct human task silently creates a worktree:** wrong. The human-selected current branch or
  isolated-worktree choice must be explicit.
- **Review approval equals Git authorization:** wrong. Standalone Git mutation needs current human
  authorization; orchestrated Git mutation belongs only to the controller.
- **Implementation agent self-reviews:** prohibited; reviewer identity must be distinct.
- **Scope-changing review fix:** escalate rather than changing the approved contract.
- **Acceptance criterion promoted to a phase:** wrong. Keep tests, A/B checks, benchmarks and other
  in-scope acceptance evidence inside the implementation loop; only material authority changes create
  a new approval gate.
- **Retouch expanded silently:** stop when a mandatory exclusion appears.
- **Product Knowledge Impact silently inferred:** wrong. Consume an explicit impact contract/profile;
  do not manufacture product-documentation scope from filenames or assumptions.

## References

- Read `references/product-knowledge-impact.md` when a supplied work contract contains a Product
  Knowledge Impact section or report reference.
- `developer` and `coding-agent`: use `superpowers:test-driven-development` when available;
  otherwise follow RED-GREEN-REFACTOR and disclose the fallback.
- `debugger`: use `superpowers:systematic-debugging` when available; otherwise follow explicit
  evidence/reproduction/root-cause discipline.
- Use `superpowers:verification-before-completion` before review approval, handoff, authorized Git
  action, or completion claim when available.
- Use `superpowers:using-git-worktrees` when creating a selected isolated workspace unless the
  environment already supplies one.