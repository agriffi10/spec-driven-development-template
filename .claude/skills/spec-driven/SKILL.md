---
name: spec-driven
description: >-
  Spec-driven development workflow with guardrails. Use when (a) setting up / bootstrapping a repo for
  spec-driven work, (b) authoring or refining a spec, (c) starting to build a spec, (d) completing a
  spec, or (e) running several agent sessions against one repo at once. Provides a template repo layout (CLAUDE.md, layered docs/, spec + completion templates), a
  POSIX spec-lint (CI) and docs-lint (a local pre-push gate, deliberately not CI), plus a CI workflow
  + PR template. Enforces: specs are fully specified before build
  (no Open Questions), spec/plan/diff each pass a blocking fresh-context review gate, the diff review
  gates the push rather than the merge, builds run off a reviewed plan straight to completion (no
  per-phase checkpoints), every PR is watched and merged on green, main is always watched, and the
  always-loaded tier stays lean (budget + a register of one file per decision, its fences in a generated index).
  Triggers on phrases like "set up
  spec-driven", "scaffold the docs structure", "write a spec", "start SPEC-XXX", "build this spec",
  "complete the spec / run the completion ritual", "run several agents at once", "build the X
  arc", "which agent should review this".
---

# Spec-Driven Development

A workflow for shipping features as: **specify → plan → build in reviewable phases → land on green →
record leanly.** This skill carries the scaffold under `template/` and the rules for operating it. The
goal is a small always-loaded context (`CLAUDE.md`) backed by layered, on-demand docs.

`template/docs/process/` is the **pristine** copy of the method, for scaffolding — one file per part
behind the router `INDEX.md`. In a repo that has already been scaffolded, that repo's own
`CLAUDE.md` **imports** its `docs/process/INDEX.md` and `docs/process/session-rhythm.md`, so both are
in context at launch; pull the other parts when the router's table says, and never a single
`docs/process.md` — that layout predates the router, and `docs-lint.sh` fails a repo that still has
one. `operational-traps.md` and `ground-rules.md` are filled in per project and exist nowhere else. **Every artifact is delegated to a subagent role, and every subagent runs on the model that started the task** — see §6 below.
The jobs below are the operating modes.

## 0. Scaffold a repo (bootstrap)

When a repo has no spec-driven docs yet:

1. Copy **everything** under this skill's `template/` into the repo root — `CLAUDE.md`, `docs/`,
   `scripts/`, `tests/`, `.github/`, and `.claude/rules/` + `.claude/agents/` + `.claude/settings.json`
   (the path-scoped pointers, the subagent roles, and the permission allow-list that lets
   a session run the gates and land its PR without a prompt — **merge** it into an existing
   `.claude/settings.json` rather than overwrite one, and show the user the list: it grants `git push`
   and `gh pr merge`, which is what an autonomous build needs and what a shared checkout should see
   coming). Copy the whole tree rather than working from a
   list: `sync-from-skill.sh` does (`cp -R`), and the list that used to stand here omitted `tests/`,
   which ships both fixture corpora — without it `docs-lint-test.sh` and `spec-lint-test.sh` each
   fail their case floor, which is the runner refusing to print a success line over nothing. **Do not clobber** existing files — if `CLAUDE.md`, a PR template, or a workflow already
   exists, merge rather than overwrite, and tell the user what you merged.
   🔴 **If the repo you are scaffolding is the template repo itself**, stop: its root is a generated
   mirror of `template/`, `scripts/sync-from-skill.sh` regenerates it, and edits belong in `template/`
   followed by a sync. Steps 3 and 6 below would fill in the mirror and delete `ci.yml.example`, which
   must survive there.
2. `chmod +x scripts/spec-lint.sh scripts/spec-lint-test.sh scripts/docs-lint.sh scripts/docs-lint-test.sh scripts/gen-index.sh scripts/pr-queue-test.sh scripts/pr-queue/queue.sh scripts/pr-queue/pre-push scripts/pr-queue/install.sh scripts/pr-queue/install-test.sh scripts/hooks/pre-push-gate scripts/hooks/install.sh scripts/hooks-test.sh`.
3. Fill in the placeholders in `CLAUDE.md` (Project Overview, Layout, Tech Stack, Code Conventions,
   Common Commands) from what the repo actually is — detect the language/build/test/lint tooling from
   the manifest (`package.json`, `pyproject.toml`, `go.mod`, `Cargo.toml`, …) rather than guessing.
4. Seed `docs/architecture.md` from any existing design notes the repo already has; otherwise leave the
   sectioned stub.
5. Wire `spec-lint` into CI (add a step to the repo's workflow, or keep the standalone `spec-lint.yml`
   — either is fine, but it must run on PRs). **`docs-lint` is deliberately NOT a CI job**: it is a
   local pre-push gate, so its failures land on the person who caused them rather than on a shared
   branch where they red unrelated work. Then **re-ratchet all five budgets in `scripts/docs-lint.sh`** — `CLAUDE_MAX_BYTES`,
   `ALWAYS_LOADED_MAX_BYTES`, `KEY_DECISIONS_MAX_BYTES`, `DIGEST_MAX_BYTES` and `DELIVERY_MAX_LINES` — to
   what this repo actually measures. The shipped
   defaults are sized for a scaffold whose `CLAUDE.md` is placeholders and whose `docs/spec-delivery/`
   is empty, and a budget far above the measurement never fires. `DELIVERY_MAX_LINES` is the
   exception — there is no delivery doc to measure yet, so leave it at its default and ratchet it
   after the first spec completes.
6. **Set up language CI (GitHub Actions).** Ask the user *once* what the repo's CI needs — which
   languages/runtimes, and the install / format-check / lint / typecheck / test commands (default to
   `CLAUDE.md` → Common Commands). From `.github/workflows/ci.yml.example`, produce a real
   `.github/workflows/ci.yml`: keep only the job(s) for this repo's languages, fill in the actual
   commands, run on PR + push to `main`, then delete the `.example`. 🔴 Never leave placeholder commands
   that would fail — if a check doesn't apply, drop it. This makes "land on green CI" cover the language
   gates, not just spec-lint.
7. Run `sh scripts/spec-lint.sh` and `sh scripts/docs-lint.sh` to confirm both pass (each no-ops or
   passes cleanly on a fresh scaffold — docs-lint only until the shipped rulebooks' `stale_after`
   date, after which it fails them until their sources are re-read: `docs/process/knowledge-layout.md`
   → *Rulebooks*). Then run `sh scripts/spec-lint-test.sh`, `sh scripts/docs-lint-test.sh`,
   `sh scripts/hooks-test.sh`, `sh scripts/pr-queue-test.sh` and
   `sh scripts/pr-queue/install-test.sh`. The two doc-linter corpora and `hooks-test.sh` hold a case
   floor and fail rather than print a success line over too few cases (the doc-linter ones when the
   fixtures did not arrive); for the two queue corpora **check the case COUNTS, not the exit
   status** — each reports "N passed", and an N of 0 there exits 0 exactly like a healthy one.
8. **Tell the user to install the docs-lint push gate**, once in every clone:
   `sh scripts/hooks/install.sh`. Do not run it yourself, and do not add it to the allow-list: it
   writes into `.git/hooks`, which is the same reason the queue's installer is run once, by a person.
   Say what it does: a push whose commit fails `docs-lint` is then refused, with the override
   `DOCS_LINT_BYPASS=1`; a `pre-push` hook of the user's own is left alone and the installer prints
   a block to paste into it; and git does not version hooks, so every clone needs its own run.

**Updating a repo scaffolded before specs, decisions and rulebooks carried frontmatter** is a
migration, not a copy: the new `spec-lint.sh` fails every old spec in CI the moment it lands, and
`docs-lint.sh` fails the old indexes, rulebooks and register files. Follow
`docs/process/knowledge-layout.md` → *Migrating a repo that predates this layout* — by hand, in one
branch, ending by reading the migration diff against the pre-migration commit — a diff for a person to
read, since nothing in it proves the migration lossless mechanically.

**Updating a repo scaffolded while the template routed jobs to models** is done by applying the
template's own diff, not by copying files. `cp -R` deletes nothing and overwrites everything: it
leaves the old routing doc and six renamed fixtures behind, and it puts the template's defaults over
the budgets this repo re-ratcheted in `scripts/docs-lint.sh` while the run stays green. The change is
two template commits, #27 (`23c2065`) and its follow-up, which widened check 13 and restored the
CRs its rewrite stripped from the CRLF fixtures. From this repo's root, with the template cloned at
`<template>`:

```bash
(
  git -C <template> fetch -q origin
  f=$(git -C <template> log --reverse --format=%h -S'two template commits, #27' origin/main -- .claude/skills/spec-driven/SKILL.md | head -1)
  [ -n "$f" ] || { echo "the follow-up is not on the template's origin/main: stop"; exit 1; }
  todo="23c2065 $f"   # a repo that already took #27: todo=$f
  for c in $todo; do
    git -C <template> diff --binary --no-renames "$c^" "$c" |
      git apply --index --reject --whitespace=nowarn --exclude=CLAUDE.md --exclude=README.md ||
      { echo "apply of $c failed: merge its .rej files, settle each 'already exists' or 'does not exist', then apply what is left"; exit 1; }
  done
)
```

That takes the deletions, the new files, the agent files whole (their descriptions changed as well
as their `model:` line), `completion-ritual.md`, the router row, the rule, the PR template, the
linter and its corpus in one step. `--no-renames` is load-bearing: with rename detection on, git
pairs a renamed fixture with its identical twin in the skill payload, and a repo that does not
vendor the skill fails the apply. `--whitespace=nowarn` keeps a configured `apply.whitespace=fix`
from stripping the CRs the CRLF fixtures exist to carry. Add `--exclude='.claude/skills/*'` if this
repo does not vendor the skill; if it does, the same diff updates the vendored copy. The budget
constants in `scripts/docs-lint.sh` sit outside every hunk and are left alone; `CASES_MIN` in
`scripts/docs-lint-test.sh` sits inside one, so a repo that re-derived its own floor gets a `.rej`
there, and re-derives the floor again to two below the corpus the apply leaves. A hunk that
conflicts with this repo's own edits lands as a `.rej` beside its file and stops the loop. A file
the commit adds that this repo already has (a case taken in an earlier port, say) is refused with
`already exists in index` and writes no `.rej`, while the rest of the commit lands in the working
tree, unstaged: take the template's copy by hand, `git -C <template> show "${c}:<path>" > <path>`,
then `git add -A`, and run the loop again with `todo` set to whatever commits remain. Then make `CLAUDE.md`'s three edits by hand:
the *Delegate by the job* paragraph, the `@docs/process/agent-roles.md` pointer line in place of
the `model-routing.md` one, and the `.claude/agents/` pointer line. Remove any
`CLAUDE_CODE_SUBAGENT_MODEL` from `.claude/settings.json`. Run both doc-linter corpora and compare
their case names, collected from the runner, against the pre-upgrade ref: the only names that may
disappear are the six #27 renamed (`agent-model-inherit`, `agent-not-in-routing-table`,
`agents-without-routing-table`, `routed-agent-no-file`, `routed-agents-all-missing` and
`routing-table-heading-renamed`), and every other difference is an addition. `docs-lint.sh` then
names most of what is left (`docs/process/agent-roles.md` → *Fences* says what it checks), but it
does not read the prose of `completion-ritual.md`, the PR template or `CLAUDE.md`, so finish with
`git grep -n -i -e model-routing -e 'routing table' -e 'default model'` and read every hit outside
the linter and its fixtures.

**Updating a repo scaffolded before the pre-push gate** is done the same way, by applying the one
template commit that added the gate, its installer and its corpus. That commit cannot name itself,
so the lookup finds it by a phrase it introduced to this file, and is limited to this file's path
because the spec that described the change carries the same phrase. From this repo's root, with the
template cloned at `<template>`:

```bash
(
  git -C <template> fetch -q origin
  c=$(git -C <template> log --reverse --format=%h -S'Updating a repo scaffolded before the pre-push gate' origin/main -- .claude/skills/spec-driven/SKILL.md | head -1)
  [ -n "$c" ] || { echo "the pre-push gate is not on the template's origin/main: stop"; exit 1; }
  git -C <template> diff --binary --no-renames "$c^" "$c" |
    git apply --index --reject --whitespace=nowarn --exclude=CLAUDE.md --exclude=README.md \
      --exclude=.claude/settings.json --exclude=scripts/sync-from-skill.sh --exclude='template-specs/*' \
      --exclude='.claude/skills/*' ||
    { echo "apply of $c failed: merge its .rej files, settle each 'does not exist in index', then apply what is left"; exit 1; }
)
```

That takes `scripts/hooks/`, `scripts/hooks-test.sh`, the queue installer's new wrapper and block,
its corpus's new cases, and the prose in `docs/process/` and the PR template. The command is
written for a repo scaffolded by section 0 above, which does not vendor the skill: without the
`.claude/skills/*` exclude, every change to the skill's payload fails with `does not exist in index`
and the rest lands half-applied. A repo that does vendor the skill at `.claude/skills/spec-driven/`
drops that one exclude, and the same diff updates the vendored copy. Then, by hand: merge the two
permission entries, `"Bash(sh scripts/hooks-test.sh *)"` and `"Bash(sh scripts/hooks-test.sh)"`,
into `.claude/settings.json`; make the three new scripts executable with
`chmod +x scripts/hooks/pre-push-gate scripts/hooks/install.sh scripts/hooks-test.sh`; and add this
one line to `CLAUDE.md`'s *Common Commands*, after the `# pr-queue tests:` line:

```text
# push gate: sh scripts/hooks/install.sh (a person, once per clone); tests: sh scripts/hooks-test.sh
```

That line and the `session-rhythm.md` edit the diff brings add 229 bytes to the always-loaded set;
if `docs-lint.sh` then fails a budget this repo re-ratcheted, raise it by that much in the same
change. Run `sh scripts/hooks-test.sh`, `sh scripts/pr-queue-test.sh` and
`sh scripts/pr-queue/install-test.sh`. Finally, a person runs `sh scripts/hooks/install.sh` once in
every clone, because hooks are not versioned. A clone with the PR queue installed keeps its queue:
the installer upgrades the queue's wrapper in place and keeps the queue it names.

Keep the always-loaded tier (`CLAUDE.md`) lean — it must not regrow into a wall of prose. `docs-lint.sh`
now enforces that rather than asking you to remember it. In a project that ran this template the
always-loaded file grew more than tenfold: first under a rule too weak to bind, then — once the
full rule set arrived and named the violation correctly — for days more regardless.

## Where the method lives — point, do not restate

**Every rule below this line lives in one file under `docs/process/`, and this file only routes to
it.** That is deliberate. SKILL.md used to restate the method by hand, `check-mirror.sh` skips
`.claude/skills/` by design, and nothing compared the copies — so when the process docs learned that
`git fetch` has to precede a rebase, four passages here went on saying the old thing, and a fifth
site was found only after three review frames. A pointer cannot drift from what it points at.

| Job | Read |
|---|---|
| Author or refine a spec | `docs/process/authoring-a-spec.md` |
| Build a spec, start to finish | `docs/process/session-rhythm.md` |
| Any review gate — spec, plan, grouping, diff | `docs/process/reviewer-contract.md` |
| Watch PRs, watch `main` | `docs/process/session-rhythm.md` → *Landing the spec* |
| Finish a spec | `docs/process/completion-ritual.md` |
| Several sessions on one repo | `docs/process/several-agents.md`, then `scripts/pr-queue/PROTOCOL.md` |
| Build a whole arc | `docs/process/several-agents.md` → *Running an arc through* |
| Which agent does which job | `docs/process/agent-roles.md` |
| What a spec's status means | `docs/process/spec-lifecycle.md` |

In a scaffolded repo those files are present and its `CLAUDE.md` already imports the router and the
session rhythm, so both are in context at launch. **If they are not there, the repo has not been
scaffolded — do §0 first**, and read the pristine copies under this skill's `template/docs/process/`
until it has been.

What follows is only what those docs do *not* carry: the entry conditions for each job, and the
things that are true of operating this skill rather than of the method.

## 1. Author a spec

Write from `docs/templates/spec-template.md` (before scaffolding, this skill's
`template/docs/templates/spec-template.md`), then follow `docs/process/authoring-a-spec.md` — it carries
what makes a spec buildable, the 3–6 FR aim and the split above 8, and the reviewer gate that stands
between Draft and Draft-ready. Fill in its frontmatter (`docs/process/knowledge-layout.md`), run
`sh scripts/gen-index.sh` — the spec index is generated, never edited — and `sh scripts/spec-lint.sh`
before handing off.

🔴 **In the template repo itself, its own specs live in `template-specs/`, not `docs/specs/`,** and
that folder's `README.md` governs them. There is no index to regenerate, and the lint is
`sh scripts/spec-lint.sh template-specs`: the bare command reads the empty `docs/specs/` and exits 0
over nothing.

## 2. Build a spec (plan-gated)

Only when told to build — a Draft spec sitting in the repo is not a signal to start. Being told to
build an arc is being told to build each of its specs in `arc_order` (§5).

Follow `session-rhythm.md` from the top: it carries the fetch-and-branch step, the plan and the PR
grouping that gate the start, the run-to-completion rule, the two diff frames that gate the push, and
the local gates that run before it. `reviewer-contract.md` carries every review rule those steps
invoke — the counts per artifact, what a floor means, frame rotation, and the sweep-don't-sample rule
for a change that removes things.

🔴 **In the template repo itself, `sh scripts/check-mirror.sh` is a pre-push gate too.** CI runs it,
the scaffold's own `CLAUDE.md` cannot name it (derived projects delete it), and every edit under
`template/` owes a `sh scripts/sync-from-skill.sh` before it passes. When the spec being built is one
of the template's own (`template-specs/`), `sh scripts/spec-lint.sh template-specs` is a pre-push gate
as well: the bare `sh scripts/spec-lint.sh` reads the empty `docs/specs/` and exits 0 over nothing.
And when the change touches `scripts/check-mirror.sh` itself, `sh scripts/check-mirror-test.sh` is a
pre-push gate: it is that check's fixture corpus and mutation sweep, CI runs it before the mirror
check, and it is root-only, so the scaffold's `CLAUDE.md` cannot name it either. A check added to
`check-mirror.sh` owes that file a case and a plant — the sweep breaks only the checks it has a
plant for, so green from it says nothing about one it was never told of. A change to any
script with a `trap` owes `sh scripts/signal-test.sh` for the same reason — CI runs it in the same
workflow, with its `--self-test` first.

## 3. Watch PRs and watch main

`session-rhythm.md` → *Landing the spec*. Nothing here to add.

## 4. Completion ritual

`completion-ritual.md`, in one pass when a spec is done. Nothing here to add, with one exception.

🔴 **In the template repo itself, a spec in `template-specs/` is completed by that folder's
`README.md`, not by the ritual as written.** Most of the ritual's steps write to scaffold files, which
ship to every derived project; the README says which steps apply and where.

## 5. Running several agents on one repo

Only when the user asks for it. The default is one spec in flight; this is the deliberate exception.
`several-agents.md` carries why the remote is serialised, what the lock covers and what the hook
refuses; `scripts/pr-queue/PROTOCOL.md` carries the four commands, the branch-pattern setting and the
configuration seams for a project that is not on GitHub.

Install it once, before launching anyone — `sh scripts/pr-queue/install.sh` (the optional
`'<branch-regex>'` defaults to `.`, every branch; a narrowed one fails open the day branch naming
moves on) — and brief every session from `docs/templates/multi-agent-briefing.md`.

**Running an arc through** is the same exception, and the user asking for the arc is the ask. The
session told orchestrates: it starts one build session per spec, and at the outset and each time a
spec lands it starts every spec now ready without asking, independent specs in parallel and the rest
one at a time in `arc_order`. It stops and asks if a session ends blocked, without its spec
landed or waiting on an answer, `main` is red, or the next spec is not `Draft`. `several-agents.md` → *Running an arc
through* carries what makes a spec ready and two specs independent, installing the queue first, what
counts as landed (checked on `origin/main`, never taken from the session's report), archiving
finished sessions, and the end of the arc.

One fact about installing is worth knowing before the first run: `install.sh` exits **3**, having
installed everything else, when it could not wire the hook — a foreign `pre-push` already occupies
the path (its message prints a block to paste into that hook, before anything in it that reads
standard input, and the queue is inert until someone does), the
existing wrapper names a **different** queue (left alone; the old queue stays enforced, and the
message says how to upgrade it instead), the hooks directory could not be written, or
`core.hooksPath` is relative (a wrapper there fires in the main worktree only, so linked worktrees
would push unenforced; the message gives the absolute-path remedy). Exit **1** is
a refusal before anything was copied: a blank or uncompilable pattern, or a lock held on the queue.

## 6. Delegate by role

`agent-roles.md` is the authority: each artifact goes to the subagent role from `.claude/agents/`
that table names. Every role declares `model: inherit`, so every subagent runs on the model that
started the task; pass no `model` on an Agent call.

## spec-lint reference

`scripts/spec-lint.sh [dir]` (default `docs/specs`). **FAIL** (exit 1): a spec whose frontmatter the
shared reader refuses, or that lacks `type: Spec`, an `id` equal to its filename prefix, `title`,
`description`, a `spec_status` of Draft, In Progress or Completed, or a `depends_on` list naming specs
that exist (not itself); arc keys that are half-present, malformed, ambiguous (two specs in one place)
or that contradict a dependency; two files with one id; a bold header line (`**Status:** …`) left in
the body; a spec missing a required section (`## Overview`, `## Scope`, `## Functional Requirements`,
`## Implementation Phases`), or containing an `Open Questions` / `Checkpoint` heading. **ERROR** (exit
2): the reader (`scripts/frontmatter.awk`) is missing, fails, or returns no verdict, or a signal (HUP, INT, PIPE or TERM) stopped the run. **WARN** (exit 0): unfilled placeholders, a
spec with FRs but no acceptance criteria anywhere in it, and a spec carrying more than
`FR_CEILING` (8) distinct FRs. POSIX `sh` — no runtime dependency. `scripts/spec-lint-test.sh` is its
fixture corpus (`tests/spec-lint/*.case`, plus an unfilled copy of the spec template as a live case):
CI runs it before the lint, and a change to the linter runs it locally.

## docs-lint reference

`scripts/docs-lint.sh` (no arguments; resolves its own repo root). **FAIL** (exit 1), no WARN tier:
`CLAUDE.md` over `CLAUDE_MAX_BYTES`; anything in its Key Decisions section but intro prose and one
`| Area | Directory |` table, or that table empty; a row whose name is not its area's `title`, rows
out of slug order, a row with no directory under `docs/decisions/` or a directory with no row; a
stub at `docs/decisions.md` or `docs/decisions/INDEX.md`; an area directory without its concept file
(`<slug>/<slug>.md`, `type: Decision Area`, `title`, `governs`); a decision file whose frontmatter the
reader refuses or that lacks `type: Decision`, `title` or a `description` — its fence, capped at
`DIGEST_MAX_BYTES` — or carries a `status` other than stable or deprecated; a fence with no entry
above its `## History`; a History missing, undated, out of newest-first order or not last; a `# `
title line in a body; a `.md` flat under `docs/decisions/`, one a level below an area, or one named
`index.md` or `log.md`; a pointer in a fence that resolves to nothing; an area whose `governs` globs
have no matching rule, or a rule for an area that governs none; a `spec_status: Completed` spec with no
`docs/spec-delivery/SPEC-NNN-*.md`, or a spec whose `spec_status` cannot be read; a generated index
(`docs/specs/index.yaml`, `docs/decisions/index.yaml`) missing, stale or refused by `gen-index.sh`, or a
stub at the old `docs/specs/INDEX.md`; a rulebook under `docs/best-practices/` without its frontmatter, with a footnote
that names no source, a footnote definition that is not its source's title, or a source nothing cites, or past its `stale_after` (the one check that reads
the date as well as the tree); a delivery doc over `DELIVERY_MAX_LINES`; a relative link or `@`
pointer in an always-loaded file that resolves to nothing. On the **routed process tier** it also
fails: a `docs/process/` with no router; a stub at `docs/process.md`; a router row `CLAUDE.md` does
not import or an import the router does not name; the always-loaded set (derived from the router's
table) over `ALWAYS_LOADED_MAX_BYTES`; a bare `@` import in any always-loaded file but `CLAUDE.md`;
a part with no router row or a row with no file; a `.claude/rules/` file without frontmatter at
byte 0, with an inline or missing `paths:`, an extra key, a glob outside the five allowed forms (`dir/**`, `dir/prefix-*/**`, `dir/**/*.ext`, `dir/*.ext`, an exact path) or
matching nothing, a body that is not the two-line template, or a pointer to an unrouted part; a
`.claude/agents/` file without frontmatter, a `name` not equal to its stem, a `model` other
than `inherit`, a description naming a model, or one the roles table does not name (and the
reverse); a roles table headed anything but `| Job | Agent |`, with any row of other than two
cells, a second table or a row whose Agent cell names a model, a leftover
`docs/process/model-routing.md` or a part or agent file that still names it, or a
`.claude/settings.json` that sets `CLAUDE_CODE_SUBAGENT_MODEL`; a part, rule,
agent or decision file in a subdirectory of its tree (dotfiles there are checked like any other file);
and, in any standing doc, script or workflow file, a dated measurement — `measured` or `as of`
beside an ISO date — with no short commit SHA in the same paragraph, bullet or comment block
(frozen records under `docs/specs`, `docs/spec-delivery` and `docs/templates` are exempt, and so
is `tests/`). **ERROR** (exit 2): the reader or the index generator is missing, fails, or returns no verdict, or a signal (HUP, INT, PIPE or TERM) stopped the run. Nothing is exempt: the shipped example area and decision are conformant, so a
fresh scaffold is green by conformance. **`scripts/docs-lint-test.sh` is its fixture corpus — run it after any change to
`docs-lint.sh`.** The linter passing against your own docs says nothing about whether its checks
work; the corpus is what says that. The budgets are **ratchets against accretion**: when one fires because a doc grew a line at a time, cut and re-ratchet at the new
measurement — never raise it to fit the edit. **After a structural CUT the regime inverts**: what remains is fences rather than accretion, so leave headroom deliberately and record why beside the number, or the next change that legitimately needs a line takes one from another area. POSIX `sh` — no runtime dependency.
