# spec-driven-development-template

A **GitHub template repository** for building software with Claude as the implementer and you as the
person deciding what gets built and whether it's good.

It gives you two things: a set of documents that hold your project's rules and decisions in a shape
Claude can read cheaply, and a **skill** — a written procedure Claude follows — that turns "add a
feature" into a repeatable sequence: *write the spec, plan it, review the plan, build it, review the
diff, land it on green CI, record what shipped.*

You do not need prior experience with coding agents to use this. The sections below explain each
concept before it's used.

> **Built for Claude specifically.** It relies on conventions that are Claude's, not generic AI
> features: a `CLAUDE.md` file that Claude loads automatically at the start of every session, `@docs/…`
> references — two of them imports that load with it, the rest pointers Claude opens only when a
> task needs them — path-scoped rules in `.claude/rules/`, subagent roles in `.claude/agents/`, and a
> `.claude/skills/` folder that Claude Code discovers on its own. Read with a different assistant, the Markdown still makes
> sense, but none of the automatic behavior fires.

---

## Contents

- [What problem this solves](#what-problem-this-solves)
- [Concepts, in plain terms](#concepts-in-plain-terms)
- [The workflow](#the-workflow)
- [Quick start](#quick-start)
- [Your first feature, end to end](#your-first-feature-end-to-end)
- [Running several agents at once](#running-several-agents-at-once)
- [What to say to Claude](#what-to-say-to-claude)
- [What every file does](#what-every-file-does)
- [Why the scaffold exists in two places](#why-the-scaffold-exists-in-two-places)
- [Where each guardrail is enforced](#where-each-guardrail-is-enforced)
- [Maintaining and extending](#maintaining-and-extending)
- [Troubleshooting](#troubleshooting)

---

## What problem this solves

Asking an agent to "build a login page" produces something. Whether it produces the *right* thing
depends on decisions nobody wrote down: what happens on a failed attempt, whether sessions persist,
what's explicitly not included. The agent will make those decisions silently, and you'll find out
what it chose by reading the code afterwards.

This template moves those decisions earlier, into a **spec** you approve before any code exists, and
adds checks at the points where things usually go wrong:

- **Decisions are made before building, not during.** A spec with unresolved questions isn't ready to
  build, and a script enforces that mechanically.
- **The plan is reviewed before the code is written.** A wrong plan is more expensive than wrong
  code, because the code will faithfully implement it.
- **Nothing reviews its own work.** Every review runs in a *fresh context* — a Claude session that
  hasn't seen the work being reviewed. The finished diff gets **two** such reviews, from deliberately
  different angles, because one angle only finds what that angle can see.
- **Review happens before the branch is pushed, not before it's merged.** By the time work reaches
  GitHub it has already been through review, rather than collecting fixes in public.
- **The documents stay small.** Claude reads a short always-loaded file and pulls deeper documents
  only when a task needs them, so sessions start cheap and stay focused.

The cost is real: you write a spec before you get code. The return is that you review a document
while it's cheap to change, instead of reviewing a pull request after the work is done.

## Concepts, in plain terms

If you already work with agents daily, skim this. If you don't, it's the vocabulary the rest of the
README uses.

**Agent.** Claude with the ability to read and write files in your repository and run commands, not
just answer questions in a chat window. Two products run this template:

- **Claude Code** — the command-line tool you run inside a project directory.
- **Cowork** — the desktop application.

Both are installed separately from this repository; see Anthropic's Claude Code documentation at
<https://docs.claude.com/en/docs/claude-code> to get set up. Everything below assumes you have one of
them running in your project directory.

**Session.** One continuous conversation with an agent. It starts fresh with no memory of previous
sessions, which is why the important rules live in files rather than in your chat history.

**Worktree.** A second working directory for the same repository, checked out on its own branch
(`git worktree add`). Two sessions in one directory fight over the files; two sessions in two
worktrees of the same repository do not. It is how several agents work at once without colliding.

**Context.** Everything the agent currently has in front of it — your instructions, the files it has
opened, the output of commands it ran. It is finite, and a session that has read fifteen documents
reasons less well about the one that mattered. Hence the layered documents: one short file is always
loaded, everything else is fetched on demand.

**`CLAUDE.md`.** The always-loaded file. Claude reads it automatically at the start of every session
in that repository. It holds your project overview, tech stack, code conventions, the areas your settled decisions
are grouped into (the decisions themselves live one file per decision, in a directory per area), and the session workflow. It is deliberately short — when it grows, the detail moves
into `docs/` behind a pointer.

**`@docs/…` reference.** A line in `CLAUDE.md` like `` `@docs/architecture.md` `` — in backticks — is a
pointer, not an inclusion. Claude opens that file when a task calls for it and otherwise leaves it
closed. Written bare, outside backticks, the same syntax is an **import** that loads with `CLAUDE.md`
at launch; this template uses that for exactly two files, the process router and the session rhythm,
so what every session needs is loaded by mechanism and everything else stays a pointer. This is the
mechanism that keeps context cheap.

**Skill.** A folder containing a `SKILL.md` file: a written procedure Claude follows when a matching
request comes in. Claude Code discovers skills committed at `.claude/skills/<name>/SKILL.md`
automatically, with nothing to install. This repository's skill is `spec-driven`, and the repository
also publishes it as a Claude Code **plugin**, so you can install it once and keep it current across
every project instead of copying it.

If the scaffold is the set of forms and the filing cabinet, the skill is the assistant who knows how
to fill them in and where they go.

**Spec.** A document describing one feature completely enough to build from without further
questions: what it's for, what's in scope and explicitly out of scope, numbered functional
requirements each with pass/fail acceptance criteria, data shapes, and the phases of work. Specs live
at `docs/specs/SPEC-XXX-<name>.md` and are the unit of work here.

A spec is one coherent slice of behavior, not a feature's entire surface. Aim for three to six
functional requirements; past eight, the repair is a second spec beside it, recorded as an *arc*
(defined below), not a longer first one. Requirement IDs are spec-local, so the second spec restarts at FR-001 and
dependencies are cited as "SPEC-003 FR-002" rather than by a bare number.

**Fresh-context review.** Handing an artifact to a Claude session that has not seen it being made,
and asking it to find problems. This matters because an agent reviewing its own work treats its own
output as intended and rubber-stamps it. In practice the reviewer is either a new session or a
**subagent** — a helper session the main one spawns, with its own blank context.

**Agent roles.** The main session is an *orchestrator*: it hands each artifact to a subagent in the
role the job calls for — `spec-author` writes specs and docs, `reviewer` reviews, `implementer` plans
and builds, `scout` enumerates — from a table in `docs/process/agent-roles.md`. Every role declares
`model: inherit`, so every subagent runs on the model that started the task.

**Frame.** The angle a reviewer is asked to look from. A reviewer finds what its frame can see, so
"the reviewer found nothing" only ever means "nothing within the frame I gave it." That is why the
finished diff gets two reviewers with *different* frames rather than the same reviewer twice: running
one frame again buys wording changes, while changing the frame finds a new class of problem.

**Arc.** Two or more related specs with an explicit build order, recorded in each spec's frontmatter
(`arc` and `arc_order`) and listed in the generated `docs/specs/index.yaml`.
Arcs are how a feature too big for one spec gets built: a second spec beside the first, not a longer
first one.

**PR grouping.** The decision about how one spec's phases get split across pull requests. A phase is
a unit of work, not automatically a unit of PR, so the aim is as few pull requests as the
dependencies allow — the useful boundaries are things like either side of a switchover, or
infrastructure that has to land before what depends on it. It gets its own narrow review, which asks
only whether the split is the fewest possible and whether any boundary would leave `main` half-built.

**Frontmatter.** The block of `key: value` lines between two `---` lines at the top of a spec, a
decision or a rulebook. It is the one home of what it states — a spec's id, title, status and
dependencies — in the shape of the Open Knowledge Format, and the indexes are generated from it by
`scripts/gen-index.sh`, never written by hand. One reader (`scripts/frontmatter.awk`) reads it for
every script, and a line it cannot classify fails rather than being skipped.
`docs/process/knowledge-layout.md` has the rules.

**spec-lint.** A small shell script (`scripts/spec-lint.sh`) that checks specs mechanically. It
**fails** a spec whose frontmatter is malformed or inconsistent (an id that does not match its
filename, a status outside Draft / In Progress / Completed, a dependency on a spec that does not
exist, an ambiguous arc order), a spec missing a required section, or one carrying an "Open
Questions"/"Checkpoint" heading, and
**warns** on unfilled template placeholders, on a spec with requirements but no acceptance criteria
anywhere in it, and on a spec carrying more than eight requirements. The size ceiling warns rather
than fails because a genuinely indivisible spec can legitimately sit above it — that judgment belongs
to a reviewer, not a script. spec-lint catches structure, not meaning; the fresh-context review is
the half that reads for meaning.

**Owed criterion.** An acceptance criterion that cannot be settled until CI has run — anything
phrased as "passes on a green run." It can't be ticked honestly while the branch is still local, so
it's named under **Owed** in the pull request instead. Owed items block the merge, not the push.

**CI (continuous integration).** GitHub Actions runs checks automatically on every pull request. This
template ships spec-lint and a mirror check — `docs-lint` is deliberately a local pre-push gate, not
a CI job — and includes a template for your language's
formatter, linter, type-checker, and tests.

## The workflow

```
specify → plan → review the plan → build → review the diff → push → land on green → record
```

Read as who does what:

| Stage | You | Claude |
|---|---|---|
| **Specify** | Say what you want. Answer the questions the spec surfaces. Approve the result. | Drafts the spec, sends it to **one** fresh-context reviewer, runs spec-lint, adds it to the index. |
| **Plan** | Nothing, usually. | Turns the spec's phases into an implementation plan, checks it covers every requirement, sends it to **one** fresh-context reviewer. Sends the pull-request grouping through a narrower pass of its own. |
| **Build** | Answer escalations. Otherwise let it run. | Branches from `main`, works the plan's phases straight through, deciding reversible details itself and stopping only for choices that would change the product. |
| **Review** | Nothing. | Commits locally, runs your formatter, linter, type-checker and tests, then sends the diff to **two** fresh-context reviewers in **different frames**, fixing or explicitly rejecting every finding. |
| **Land** | Nothing. | Pushes, opens the PR, watches it to green, merges, then confirms `main` is still green. |
| **Record** | Nothing. | Marks the spec complete, updates the index, writes a short delivery note, adds any reusable component to the inventory. |

Four points are worth stating outright, because they're what make this different from asking an agent
to just build something:

**One spec in flight at a time.** You finish and merge before starting the next. Parallel specs
produce conflicting assumptions about the same code.

**Two gates on starting, two reviews before pushing — and in between, it runs.** The plan is reviewed
before the first line of code, and the PR grouping and the diff are both reviewed before the first
push. Between those bookends the build runs straight through rather than stopping after every phase
to re-ask a question you already answered. On a twelve-phase spec, per-phase check-ins ask it twelve
times.

**How many reviews, and why those numbers.** The spec gets **one**, when it is written. Then **four**
more stand between that spec starting and its pull request merging: one on the implementation plan,
one on the PR grouping, and **two** on the diff — all four before the first push. The diff gets two
because it is the widest artifact and the last one before the branch becomes public: a spec is a
single document one reader can hold whole, while a diff spans code, tests and config *and* the
criteria they are meant to satisfy. These counts are floors rather than caps, and the two floors
behave differently. On a **diff**, a clean first review does not close the gate — the second frame
still runs. On a **spec or plan**, one clean review does close it; what makes that a floor is that a
*revised* artifact is a new artifact and goes back through the gate.

**Emergent issues are triaged by kind, not parked.** Something reversible and technical — a name, a
file layout, which helper to reuse — Claude decides in-session and updates the spec if scope moved.
Something that changes behavior you'd notice, or has no clearly-right answer, stops the build and
comes to you with options and a recommendation.

The full method, with the reasoning behind each rule, is in [`docs/process/`](docs/process/INDEX.md),
one file per part. The router and the session rhythm load with `CLAUDE.md`; the rest is pulled when
the router's table says.

## Quick start

### A) Starting a new project

1. On GitHub, click **Use this template** to create your repository. (This copies the files, not the
   repository settings or history — you'll set protections up in step 7.)
2. Fill in the placeholders in **`CLAUDE.md`**: Project Overview, Layout, Tech Stack, Code
   Conventions, Common Commands. Describe your actual project and keep it short — this file is loaded
   in full on every session.
3. Seed **`docs/architecture.md`** with your design, if you have one. Leave the rest of `docs/` as it
   is; the templates fill themselves in as you work.
4. **Set up language CI.** Copy `.github/workflows/ci.yml.example` to `.github/workflows/ci.yml`,
   keep only the job for your language, replace the placeholder commands with your real ones, then
   delete the `.example` file. GitHub Actions only runs workflow files ending in `.yml` or `.yaml`,
   which is why the shipped copy is inert. Until you do this, "green CI" in your project means only
   that spec-lint passed — and spec-lint knows nothing about your code. (`docs-lint` runs locally
   before a push, not in CI.)
5. **Delete the mirror machinery and the template's own specs.** Remove `scripts/check-mirror.sh`,
   `scripts/check-mirror-test.sh`, `scripts/sync-from-skill.sh`,
   `.github/workflows/check-mirror.yml`, `scripts/signal-test.sh`, `.claude-plugin/` and
   `template-specs/`. The first four keep *this* template's two copies of the scaffold in step: the
   mirror check, the test of that check, the script that copies one over the other, and the workflow
   that runs them. In your project the check will fail, because it compares the root files against
   the copy inside the skill, so it goes red the moment you customize `CLAUDE.md` in step 2.
   `scripts/signal-test.sh` is the odd one out, because it would still pass in your project: the
   shell scripts it checks stay with you. It goes because the workflow you are deleting is the only
   thing that runs it, and its job is to check this template's own scripts, which reach you already
   checked.
   `.claude-plugin/` publishes this template's skill, which your project does not do.
   `template-specs/` holds the specs for changes to the template itself; your project's specs go in
   `docs/specs/`. If you use the plugin (see *Making the skill available*), delete
   `.claude/skills/spec-driven/` too, so the project does not carry a second copy that goes stale;
   otherwise keep it — that's the skill Claude uses.
6. Trim `docs/best-practices/` to the domains you actually use — a Python library doesn't need the
   React rulebook — and update `docs/best-practices/INDEX.md` to match.
7. **Protect `main`.** In Settings → Rules, require pull requests (no direct pushes) and add
   `spec-lint` and your `ci` jobs as required status checks. Nothing in the files can enforce this;
   it's a repository setting. If you do require `spec-lint`, remove the `paths:` filter from the
   `pull_request` trigger in `.github/workflows/spec-lint.yml` — a workflow skipped by path
   filtering leaves its check Pending and blocks the merge.
8. Fill in the two per-project parts of the process, `docs/process/operational-traps.md` and
   `docs/process/ground-rules.md`. They start as examples and exist nowhere else — the first time a
   trap bites you, one line there stops it biting the next session.
9. Write your first spec (see below).

**Then install the docs-lint push gate, once in every clone.** The one command, run by a person
rather than by Claude, from anywhere inside the checkout:

```bash
sh scripts/hooks/install.sh
```

It writes the hooks directory's `pre-push`, after which a push whose commit fails `docs-lint` is
refused, with the linter's output and the one override, `DOCS_LINT_BYPASS=1`. The gate judges the
commit being pushed, not your working tree. If a `pre-push` hook of your own is already there, the
installer leaves it exactly as it is, exits 3, and prints a short block to paste into that hook,
before anything in it that reads standard input. A clone with the PR queue installed keeps its
queue, because both installers write the same wrapper. git does not version hooks, so every clone
(yours, a colleague's, a fresh one on another machine) needs its own run.

You do **not** need to run the skill's scaffolding mode: a repository made from this template already
has both the documents and the skill. Scaffolding is for retrofitting a repository that doesn't.

### B) Retrofitting an existing project

Install the skill (see the next section), then in a session in that repository say:

> Set this repo up for spec-driven development.

Claude copies the scaffold in without overwriting files you already have, fills in `CLAUDE.md` from
your actual manifest (`package.json`, `pyproject.toml`, and so on) rather than guessing, asks once
what your CI needs, and wires spec-lint in.

### Making the skill available

**In Claude Code, install the plugin once per machine.** This repository is a plugin marketplace
(`.claude-plugin/marketplace.json`) with one plugin, `spec-driven`, which carries the skill and its
scaffold. In a Claude Code session:

```text
/plugin marketplace add agriffi10/spec-driven-development-template
```

```text
/plugin install spec-driven@agriffi10-spec-driven
```

When the install asks for a scope, choose **user scope** (install for you): that is what makes the
skill available in every project. From a shell, `claude plugin install spec-driven@agriffi10-spec-driven`
installs at user scope by default. The skill is then invoked as `/spec-driven:spec-driven`, or by
describing the task.

**Updating.** The plugin carries no `version`, so every commit on `main` is a new version. Take the
latest from `/plugin` → Installed → **Update now**, or from a shell with
`claude plugin update spec-driven@agriffi10-spec-driven`, then restart the session. Refreshing only
the marketplace listing (`/plugin marketplace update`) does not update an installed plugin. To stop
doing this by hand, turn on auto-update for the marketplace under `/plugin` → Marketplaces; it is
off by default for marketplaces that are not Anthropic's.

**Remove any copied skill once the plugin is in.** A copy in `~/.claude/skills/spec-driven/`, or one
committed at `.claude/skills/spec-driven/` in a project you made earlier, keeps the bare
`/spec-driven` name and carries the same description as the plugin's skill, so both load and Claude
can pick the stale copy when a request matches. Delete the copy; the plugin is then the only one.

**Without the plugin**, a repository that commits the skill at `.claude/skills/spec-driven/SKILL.md`
gets it automatically, as `/spec-driven`. That is how this repository uses its own skill, and how a
project made from the template works if you keep the folder in step 5 — but that copy only changes
when you copy it again.

**In Cowork**, skills are installed once into Settings → Capabilities and are then available across
all your repositories. Zip the `.claude/skills/spec-driven/` folder with a **`.skill`** extension and
use the install button, or add it through settings. Cowork also reads a repository's `CLAUDE.md` as
project instructions.

A skill installed in Cowork is not automatically available in Claude Code, and the reverse is also
true. The plugin or the committed copy covers Claude Code; the Cowork install covers Cowork.

## Your first feature, end to end

A realistic sequence, so you know what to expect. Everything in quotes is what you type.

**1. Ask for a spec.**

> Draft SPEC-001 for a CSV export button on the reports page, from the spec template.

Claude writes `docs/specs/SPEC-001-csv-export.md` and comes back with questions it could not decide
for you — which columns, what happens when the report is empty, whether the file downloads or emails.
Answer them. These are the decisions that would otherwise have been made silently inside the
implementation.

Claude then sends the spec to a fresh-context reviewer, applies or rejects the findings, runs
spec-lint, and regenerates `docs/specs/index.yaml` from the spec's frontmatter. The spec's status is `Draft`.

If the feature needs more than eight requirements, expect Claude to propose splitting it into two
specs with a recorded build order rather than handing you one long one.

**2. Read it.** This is the moment your review is cheapest. Look at the Out of Scope list and the
acceptance criteria in particular: a criterion you can't imagine failing is one that isn't really
testing anything.

**3. Say go.**

> Build SPEC-001.

A Draft spec sitting in the repository is not a signal to start — Claude waits to be told. Now it
reads the spec in full, checks `main` is green, branches, marks the spec `In Progress`, generates an
implementation plan from the spec's phases, and sends that plan to a fresh-context reviewer before
writing any code. It does the same for how the work will be split into pull requests.

**4. Let it run.** The build works through the phases without stopping for approval. It will surface
progress; it will stop only if it hits something product-changing or genuinely ambiguous, and when it
does it will ask you — options to pick from, the recommended one first — rather than write the
choice out and stop.

**5. The work is reviewed before it goes public.** Claude commits locally and runs your formatter,
linter, type-checker and tests. Then the diff goes to **two** fresh-context reviewers with different
frames: one reads the change against the spec's acceptance criteria and the relevant rulebooks, and
the other starts somewhere other than the change — for code, by actually building it and running the
suites; for a documentation change, by checking every *other* place the same rule is stated. Findings
are fixed or rejected out loud. Only then does it push and open the PR.

Any acceptance criterion that can only settle once CI is green is listed under **Owed** in the pull
request rather than ticked early.

**6. It lands the PR.** Claude watches CI on the pull request, merges when green, and confirms `main`
went green afterwards. A red `main` becomes the next thing it fixes, ahead of any new work.

**7. It records what shipped.**

> Run the completion ritual for SPEC-001.

The spec's `spec_status` becomes `Completed`, the index is regenerated, a short delivery note appears in
`docs/spec-delivery/`, and anything reusable gets a one-line row in `docs/component-inventory.md` so
the next spec reuses it instead of rebuilding it.

## Running several agents at once

The default is one spec at a time. You can also run several sessions in parallel, each building a
different spec — but not by simply opening more windows.

**What goes wrong without help.** Give each session its own worktree and their *files* stop
colliding. The **remote** still doesn't. Two pull requests open at once means each is tested against a
`main` the other is about to move, and whichever merges second turns red for a reason neither agent
caused. You then spend the time you saved diagnosing failures that are artifacts of the parallelism.

**What this template does about it.** It serializes the *remote* while leaving the *work* parallel.
The rule is: **one pull request open at a time, taken in the order the agents asked for it, with
`main` settled and green before the next one goes up.** The tool that enforces it ships in
`scripts/pr-queue/`: a lock plus a first-come-first-served line. Installing it copies it *out* of the
repository, because a lock inside one working directory is invisible to sessions in the others.

**Setting it up**, once, before you launch anyone:

```bash
sh scripts/pr-queue/install.sh
```

The optional argument is the branch-name pattern the queue applies to, and it defaults to `.` —
every branch. Narrowing it to a few prefixes is the tempting setting and the one that fails open:
the day branch naming moves on, the hook enforces nothing and still looks installed, which is what
the earlier default did in both repos that took it. The installer refuses a blank or uncompilable
pattern, keeps an existing one on a re-install and says so, and prints how many of the repo's
branches the live pattern matches. The script copies the queue somewhere shared under your home
directory and installs a `pre-push` hook, so a session that tries to push out of turn — or with a
base behind `main` — is stopped rather than reminded. The same hook runs the docs-lint gate first,
so installing the queue also installs the gate. If you already have a `pre-push` hook of your own,
or one pointing at a different queue, or a relative `core.hooksPath` (which linked worktrees would
not resolve), it says so and leaves it alone; for a hook of your own it prints a block to paste in.

**Briefing each session.** Fill in `docs/templates/multi-agent-briefing.md` per session and paste it
as that session's first message. It covers what a session cannot work out for itself: to work in its
own worktree off a freshly fetched `origin/main`, who else is running and on what, which files two of them will both
edit, that its own tests and reviews come before the queue rather than instead of it — and that a
conflict is never resolved by deleting a peer's work. A session that isn't told does the sensible
thing for a session working alone, which is precisely what breaks a parallel run.

**Running an arc through.** Ask for a whole arc ("Build the stability arc") and the session you
asked becomes the orchestrator rather than the builder: it starts one build session per spec, and at
the outset and each time a spec lands it starts every spec that is now ready, without coming back to
you. Specs that don't need each other's results and touch different source files build in parallel,
each in its own session; the rest go one at a time in the arc's order. The PR queue goes in before
the first session starts. Landed means checked, not reported: every pull request merged, `main`
green on the merge commit, and the spec marked `Completed` on `origin/main`. The chain stops and
asks you when a session ends blocked or without its spec landed, a session is waiting on your
answer (its question is relayed word for word), `main` goes red, or the next spec isn't a Draft
ready to build. Finished sessions are archived as their landing is verified, and when
the last spec lands you get a report with the lessons the arc's sessions gathered.

**What you'll see.** Each agent builds normally, and at the end — after its own tests and its two
reviews, which the queue does *not* replace — it gets in line and waits its turn to push. `queue.sh
status` shows who holds the lock, who's waiting, and what's actually open on GitHub. A *waiting*
session that stops responding loses its place after half an hour, so a crashed agent doesn't hold up
the line; a session that crashes while it *holds* the lock is the expensive case, and takes 90
minutes to clear — see the troubleshooting entry below.

Full detail, including how to point the queue at something other than GitHub Actions, is in
`scripts/pr-queue/PROTOCOL.md`.

## What to say to Claude

You drive this by describing what you want. These phrases trigger the matching mode of the skill; in
Claude Code you can also invoke it directly with `/spec-driven`.

| You want to… | Say something like… | What Claude does |
|---|---|---|
| Set up an existing repo | "Set this repo up for spec-driven development." | Copies the scaffold in without clobbering, fills `CLAUDE.md` from your real stack, wires CI. |
| Write a spec | "Draft SPEC-007 for &lt;feature&gt; from the spec template." | Writes a spec with no open questions, sends it to one fresh-context reviewer, runs spec-lint, regenerates the index. Proposes a split if it runs past eight requirements. |
| Build a spec | "Build SPEC-007." | Plans from the spec's phases, gets the plan and the PR grouping reviewed, then builds on a branch straight through. |
| Review work | "Review this branch against SPEC-007 in a fresh context." | Runs **two** reviews in **different frames**, each in its own session or subagent, against the acceptance criteria and the relevant rulebooks — before the push, so the branch reaches GitHub already reviewed. |
| Finish a spec | "Run the completion ritual for SPEC-007." | Sets the status, regenerates the index, writes the delivery note, updates the component inventory. |
| Build a whole arc | "Build the stability arc." | Orchestrates: starts a build session for each spec as it becomes ready, without asking, independent specs in parallel and the rest in order. Stops and asks if a session ends blocked, `main` goes red, or the next spec isn't ready to build. |
| Run several at once | "Set up the PR queue and brief three agents for SPEC-007, SPEC-008 and SPEC-009." | Installs the queue, writes a briefing per session from the template, and tells each one to take its turn on the remote rather than push when ready. |

The scripts, which Claude runs for you or you can run yourself:

```bash
sh scripts/spec-lint.sh
```

```bash
sh scripts/docs-lint.sh
```

```bash
sh scripts/sync-from-skill.sh
```

```bash
sh scripts/check-mirror.sh
```

`spec-lint.sh` checks every spec in `docs/specs` (pass a different directory as an argument);
`spec-lint-test.sh` proves its checks still fire, and is what CI runs first. `gen-index.sh` regenerates
the indexes from the frontmatter — run it after any frontmatter change and commit the result.
`docs-lint.sh` checks the always-loaded tier: `CLAUDE.md`'s size, that its Key Decisions section is an
intro and one table of areas, that each decision under `docs/decisions/<area>/` carries its frontmatter, a
fence and an entry behind it, that the indexes are fresh, and that each rulebook cites its sources. The last two are maintenance scripts for *this* template repository, explained under
[Why the scaffold exists in two places](#why-the-scaffold-exists-in-two-places); projects created
from the template don't need them. `check-mirror-test.sh` does for the mirror check what
`spec-lint-test.sh` does for spec-lint: it runs the check against small repositories built to trip
it, so that a check which has stopped firing is noticed, and CI runs it before the check itself.

## What every file does

| Path | What it is | Who reads it |
|---|---|---|
| `CLAUDE.md` | **Always-loaded project memory.** Conventions, the table of decision areas, session workflow, and `@docs/…` pointers to everything else. Deliberately short. | Claude, every session (automatically) |
| `docs/process/INDEX.md` | The **process router**: which files load every session (the authority for that set), one row per part saying when to pull it, and where each kind of truth lives. Imported by `CLAUDE.md`. | You + Claude (every session) |
| `docs/process/session-rhythm.md` | The **operating loop** from session start to landing the PR. Imported by `CLAUDE.md`. | Claude (every session) |
| `docs/process/reviewer-contract.md` | The **review gate** in full — counts, frames, rotating the frame, briefing the reviewer, the exit rule, and the evidence. | Claude (before any review) |
| `docs/process/agent-roles.md` | **Which agent does which job** — the table, and the fences that keep every agent on the model that started the task. | Claude (before delegating) |
| `docs/process/spec-lifecycle.md`, `authoring-a-spec.md`, `completion-ritual.md`, `several-agents.md` | The remaining parts: statuses and arcs; what makes a spec buildable; the seven completion steps plus the doc-hygiene rules; the PR queue for parallel sessions, and running an arc through one session per spec. | Claude (when the router says) |
| `docs/process/knowledge-layout.md` | The **frontmatter** specs, decisions and rulebooks carry (the subset the reader accepts), the generated indexes, the decision register's rules, rulebook sources and staleness, and how a repo that predates them **migrates**. | Claude (when the router says) |
| `docs/process/operational-traps.md`, `ground-rules.md` | The two **per-project** parts — seeded as traps bite and constraints appear. | You + Claude |
| `docs/architecture.md` | Sectioned **design reference**, an append-only decision record, and Known Constraints. Pull the one section you need, never the whole file. | Claude (on demand) |
| `docs/decisions/index.yaml` | The **Key Decisions register's index**, generated by `gen-index.sh`: every area, what it governs, and each decision's **fence** (the claim and its constraint in one line), status and path. Read your area's block before working in it. Never edited by hand. | Claude (on demand) |
| `docs/decisions/<area>/<area>.md` | The **area concept**: the area's name (the `CLAUDE.md` row repeats it) and the code trees its decisions govern. | Claude (on demand) |
| `docs/decisions/<area>/<decision>.md` | One **decision**: its fence in the frontmatter, its full entry — reasoning, what was rejected, what not to build — in the body, and a dated History of how it changed. A reversal rewrites it in place and adds a History entry; it is never deleted. | Claude (on demand) |
| `docs/component-inventory.md` | One-line index of **reusable** modules and components, so a new spec reuses instead of rebuilding. | Claude (on demand) |
| `docs/best-practices/INDEX.md` | **Router** for the domain rulebooks: match your task to a domain, then load only the sections you need. | Claude (on demand) |
| `docs/best-practices/react/react.md` | React 18/19 rulebook (✅/🔴 rules, own internal index). Like every rulebook, it opens with frontmatter naming its **sources**, cites them in footnotes where a rule is version-specific, and carries a `stale_after` date past which docs-lint fails it until the sources are re-read. | Claude (on demand) |
| `docs/best-practices/accessibility/accessibility.md` | WCAG 2.2 rulebook, organized as a task index over Perceivable / Operable / Understandable / Robust. | Claude (on demand) |
| `docs/best-practices/python/python.md` | Python 3.12 / PEP 8 rulebook. | Claude (on demand) |
| `docs/best-practices/lambdas/lambdas.md` | AWS Lambda rulebook (Python; event-driven, Step Functions, IAM). Layer `python.md` over it for language style. | Claude (on demand) |
| `docs/specs/index.yaml` | The **spec index**, generated by `gen-index.sh` from each spec's frontmatter: id, title, description, status, dependencies, and every arc in build order. Never edited by hand; docs-lint fails it when stale. | You + Claude |
| `docs/specs/SPEC-XXX-*.md` | An individual **spec** — the unit of work. | You + Claude |
| `docs/spec-delivery/SPEC-XXX-*.md` | A short **"what shipped"** note written at completion. Read only when a later spec depends on that one. | Claude (on demand) |
| `docs/templates/spec-template.md` | The blank a new spec is written from. | You + Claude |
| `docs/templates/spec-completion-template.md` | The blank a delivery note is written from. | You + Claude |
| `docs/templates/multi-agent-briefing.md` | The blank a launch briefing is written from, when several agents run at once. One per session. | You + Claude |
| `scripts/spec-lint.sh` | **POSIX** shell linter. Fails a spec whose frontmatter is malformed or inconsistent, that's missing a required section, or that contains an "Open Questions"/"Checkpoint" heading; warns on unfilled placeholders, on requirements with no acceptance criteria anywhere in the file, and on a spec carrying more than eight requirements. No dependencies. | CI + you + Claude |
| `scripts/spec-lint-test.sh` | **POSIX** fixture corpus for the spec linter — one case per check, asserting the specific FAIL or WARN text rather than the exit code, plus an unfilled copy of the spec template as a live case. CI runs it before the lint; run it whenever you change `spec-lint.sh` or the template. | CI + you + Claude |
| `scripts/frontmatter.awk` | The **one frontmatter reader** every script shares, so a file is never read two ways. Holds frontmatter to the documented subset and turns any line it cannot classify into a failure naming the line. | the scripts |
| `scripts/gen-index.sh` | **POSIX** generator for `docs/specs/index.yaml` and `docs/decisions/index.yaml`. Deterministic, so docs-lint can regenerate and byte-compare; refuses (writes nothing) when a file it would list cannot be read. | you + Claude, after any frontmatter change |
| `tests/spec-lint/*.case` | Those fixtures. A `-ok` case asserts the linter stays SILENT where it should — the fenced FR heading, the lowercase section, the filename with a space. | you + Claude |
| `scripts/docs-lint.sh` | **POSIX** shell linter for the always-loaded tier. Fails when `CLAUDE.md` is over its byte budget, its Key Decisions section is anything but an intro and one area table, that table disagrees with the area directories, a decision's frontmatter or History is malformed, a fence has no entry or has grown into an essay, a generated index is missing or stale, a rulebook cites no sources, a footnote that is not one of them, or is past its `stale_after`, a Completed spec has no delivery doc, a delivery doc has become an essay, a pointer out of an always-loaded file goes nowhere, a part, rule, agent or decision file sits in a subdirectory of its tree, or a standing doc or script carries a dated measurement with no commit to re-measure from. No dependencies. | you + Claude, before every push |
| `scripts/docs-lint-test.sh` | **POSIX** fixture corpus for the doc linter — one case per construct, asserting the specific failure text rather than the exit code. Run it whenever you change `docs-lint.sh`; running the linter against your own docs proves your docs pass, not that the checks work. | you + Claude (when the linter changes) |
| `tests/docs-lint/*.case` | The fixtures themselves. A `-ok` case asserts the linter stays SILENT: false positives are a large share of what a gate gets wrong. | you + Claude |
| `scripts/pr-queue/queue.sh` | The **PR queue**: a lock and a first-come-first-served line that keeps one pull request open at a time when several agents share the repo. Runs from outside the repo — `install.sh` puts it there. | Claude (multi-agent runs) |
| `scripts/pr-queue/pre-push` | The git hook that makes the queue binding rather than advisory. Refuses a push from a participating branch that doesn't hold the lock, and one whose commits don't contain the remote's current `main` — the stale base a queue wait quietly creates. Branches outside the pattern are left alone; a remote it couldn't read is refused, not waved through. | Git |
| `scripts/pr-queue-test.sh` | **POSIX** fixture corpus for that hook — real pushes to real bare repos, each case asserting the specific refusal text, plus the silence cases that catch a check turning into a false positive. Run it whenever you change the queue or the hook. | you + Claude (when the queue changes) |
| `scripts/pr-queue/install.sh` | One-time setup for a multi-agent run: places the queue outside the repo and installs the hook wrapper. Refuses a blank or uncompilable pattern and an upgrade under a held lock; keeps an existing pattern and says so; leaves a foreign hook, or one naming a different queue, alone. | You + Claude |
| `scripts/pr-queue/install-test.sh` | **POSIX** fixture corpus for the installer — its refusals, its enforcement summary, and what it does to a hook that is already there — built in throwaway repos under `$TMPDIR`. Run it whenever you change `install.sh`. | Claude |
| `scripts/pr-queue/PROTOCOL.md` | The protocol the agents read: the four commands, what the lock covers, the configuration seams, and the stale-entry rules. | Claude (multi-agent runs) |
| `scripts/hooks/pre-push-gate` | The **docs-lint push gate**: exports each commit being pushed and runs that commit's own `scripts/docs-lint.sh` over it, refusing the push when the linter fails or could not run, or the commit could not be exported. Tags, deletions and commits that carry no linter pass in silence; `DOCS_LINT_BYPASS=1` is its one override. Run by the `pre-push` wrapper from the worktree a push is made from. | Git |
| `scripts/hooks/install.sh` | One-time setup per clone for the gate: writes the `pre-push` wrapper that runs the gate and then the PR queue's hook when one is installed, keeping any queue a wrapper already names. Leaves a hook of your own alone and prints a block to paste into it; refuses a relative `core.hooksPath`. | You (once per clone) |
| `scripts/hooks-test.sh` | **POSIX** fixture corpus for the gate, the wrapper and both installers — real pushes to real bare repos, each case asserting the refusal text or silence, then a mutation sweep that breaks each check in a copy and asserts its cases go red. Run it whenever you change an installer or anything under `scripts/hooks/`. | you + Claude (when the gate or an installer changes) |
| `scripts/sync-from-skill.sh` | Maintenance for **this template repo only** — regenerates the root scaffold from the skill's canonical copy. Delete it in a derived project. | Maintainers of this template |
| `scripts/check-mirror.sh` | Maintenance for **this template repo only** — fails if the root scaffold has drifted from the canonical copy, in either direction. Two lists in the script name what is root-only by design and so exempt: exact files, and whole directories (`template-specs/` is the one entry). Each entry is checked too — it must be written exactly as git lists the path (an entry such as `./README.md` or `template-specs/` is refused by name rather than silently matching nothing), a listed file must exist and be a file rather than a directory, a listed directory must hold a tracked file, and the payload must ship nothing under it. Delete it in a derived project, where customizing `CLAUDE.md` makes it fail by design. | CI + maintainers |
| `scripts/check-mirror-test.sh` | Maintenance for **this template repo only** — the **POSIX** fixture corpus for the mirror check. A check that is only ever run on a healthy repository can stop working without anyone noticing, so this builds a small throwaway git repository for each problem the check can report and each reason it can give for refusing to run, and asserts the exact message each one produces. It also covers cases the check must leave alone, such as an untracked file or the skill's own `SKILL.md`. It then runs a **mutation sweep**: it works through a list of the script's checks, breaks each one in a copy of the script, and requires every case named for that check to fail. The sweep knows only the checks on its list, so it shows that those are tested and says nothing about a check added without a line there. Run it whenever you change `check-mirror.sh`. Delete it in a derived project. | CI + maintainers |
| `scripts/signal-test.sh` | Maintenance for **this template repo only** — every script under `scripts/` with a `trap` must end its signal handling with one column-0 `trap 'exit N' HUP INT PIPE TERM`, trap no signal after it or off column 0, and exit with that N on each of the four. A script with no trap is not checked. A handler that only cleans up lets the shell resume after it; an untrapped signal kills dash without its EXIT trap. `--self-test` runs it against fixtures, one per way of breaking the rule. Delete it in a derived project. | CI + maintainers |
| `.github/workflows/spec-lint.yml` | Runs the spec-lint corpus and then spec-lint, on pull requests and pushes to `main` that touch `docs/specs/`, the spec template, the lint script, the frontmatter reader, its corpus, or the workflow itself. | CI |
| `.github/workflows/check-mirror.yml` | Runs the mirror check's corpus, then the mirror check, the signal test and spec-lint over `template-specs/` on every pull request and push to `main`, in **this template repo only**. The corpus runs first because a passing mirror check shows only that this repository passes, while the corpus shows that each check can still fail. The template's own specs are linted here because `spec-lint.yml` is part of the scaffold and is filtered to `docs/specs/`. Deliberately not path-filtered — the failure it exists to catch is a change in a path nobody thought to list. Delete it in a derived project. | CI |
| `.github/workflows/ci.yml.example` | **Inert** template for your language's formatter, linter, type-checker and tests (Node and Python jobs included). The `.example` extension means GitHub never runs it; you turn it into a real `ci.yml` at setup. | CI (once you fill it in) |
| `.github/pull_request_template.md` | PR checklist restating the rules: maps to the plan, no new open questions, **both framed pre-push reviews done**, gates green, owed criteria named, watch to green. | You + Claude |
| `.claude/rules/*.md` | **Path-scoped pointers**, one per governed tree, of two kinds: the process kind (specs, delivery docs, the register, the process, the PR queue, the agents, the rulebooks, the architecture doc), which says which process part to read first, and `decisions-<area>.md`, one per decision area that declares what it governs, which says to read that area's fences in the generated index first. Each fires when Claude reads or edits a matching file — with a file tool, or a one-file shell read with no pipe or redirect (`docs/process/INDEX.md` says which). A backstop for a session that forgot, not the mechanism. | Claude Code (on read or edit) |
| `.claude/settings.json` | The **permission allow-list** a build needs to run unattended: the gate scripts, `git fetch`/`worktree`/`rebase`/`push`, and `gh pr create`/`view`/`checks`/`merge` plus `gh run list`/`view`. Without it a session stops at "I'll open the PR" — before an outward action the harness asks, or in auto mode sends it to the classifier, unless a rule says not to. Merge it into an existing settings file; review what it grants. Its rules take effect only once you have trusted the folder (the workspace trust dialog), and a matching `ask` rule in your user settings still prompts. It deliberately omits `scripts/pr-queue/install.sh` and `scripts/hooks/install.sh` (run once, by a person) and `gh api` (too broad to allow by prefix). | Claude Code (at startup); you review it |
| `.claude/agents/*.md` | The **subagent roles** the roles table names — `spec-author`, `reviewer`, `implementer`, `scout` — each carrying its brief and `model: inherit`. | Claude Code (when delegating) |
| `.claude/skills/spec-driven/SKILL.md` | The **skill** — the procedure Claude follows. Claude Code discovers it at this path. | Claude Code (automatically) |
| `.claude/skills/spec-driven/README.md` | Human-facing note on what the skill folder contains and how to install it. | You |
| `.claude/skills/spec-driven/template/` | The **canonical copy** of the whole scaffold (see below). | The skill |
| `.gitignore` | OS and editor cruft, plus common Node and Python build artifacts. | Git |
| `template-specs/` | The specs for changes to **this template itself**, kept apart from `docs/specs/` because that directory is part of the scaffold and a spec there would ship into every project created from the template. Root-only: the skill's payload has no copy, and the mirror check exempts the directory. Its `README.md` says how the specs are linted and where their delivery documents go. **This template repo only** — delete it in a derived project. | Maintainers of this template |
| `.claude-plugin/marketplace.json` | Publishes this repository as a Claude Code **plugin marketplace** with one plugin, `spec-driven`: the skill at `.claude/skills/spec-driven/`, with its `source` set to that directory, so the plugin root holds only `SKILL.md`, `README.md` and the `template/` payload the skill scaffolds from. Rooting it there rather than at the repository root is load-bearing: `.claude/skills/` is not a directory a plugin scans, so a plugin rooted at the repository with no `skills` list loads no skill at all, and `claude plugin validate` still passes. It also keeps the plugin small, because a plugin loads `commands/`, `agents/`, `hooks/hooks.json`, `.mcp.json`, `bin/` and similar directories from its root, so a repository-rooted plugin would ship anything later added at the top of this repo to everyone who installed it. **This template repo only** — delete it in a derived project. | Claude Code (plugin install) |

## Why the scaffold exists in two places

The scaffold exists both at the repository root and inside the skill at
`.claude/skills/spec-driven/template/`. This is intentional, and the two copies have different jobs:

- The **root copy** is what a project created from this template actually uses day to day.
- The **skill's copy** makes the skill self-contained, so it can scaffold a *different, pre-existing*
  repository without this one being present.

**The skill's copy is the source of truth.** To change the scaffold, edit the files under
`.claude/skills/spec-driven/template/`, then run:

```bash
sh scripts/sync-from-skill.sh
```

and commit both copies. (Some editors and agents treat `.claude/` as protected; if that's your
situation, editing the root copy and copying it back into the skill is fine. What matters is that the
two end up identical and both are committed.)

**Never hand-edit the root `docs/`, `CLAUDE.md`, or `.github/` in this repository** — they are
generated. The next sync silently discards your change and then reports success. Eight files and one
directory at the root are *not* mirrored, because they can't be: `README.md`, `.gitignore`,
`.claude-plugin/marketplace.json`, the four maintenance scripts (`sync-from-skill.sh`,
`check-mirror.sh`, `check-mirror-test.sh` and `signal-test.sh`),
`.github/workflows/check-mirror.yml`, and the `template-specs/` directory, which holds the specs for
changes to this template itself. Those you edit directly.

**CI checks the mirror**, in both directions, because the two failures are different:

- A payload file that is missing at the root, differs in content, or differs in its executable bit —
  the "edited the payload, forgot to sync" case.
- A root file with no payload counterpart — an **orphan**, which is what a payload *deletion or
  rename* leaves behind. `sync-from-skill.sh` uses `cp -R`, which never deletes, so a stale root file
  survives every sync. Fix an orphan by hand.

The check exists because it was needed: two revisions' worth of changes landed in the payload alone
and the repository served a stale scaffold for weeks, because nothing was checking.

**CI also tests the check itself.** A check that passes on a healthy repository tells you the
repository is healthy; it does not tell you the check would notice a problem. So before the mirror
check runs, `scripts/check-mirror-test.sh` builds small throwaway repositories, each with one known
problem, and confirms the check reports exactly that problem.

> ⚠️ **The CI jobs are not yet *required* status checks on `main`**, so a red run doesn't currently
> block a merge — the `main` ruleset has no `required_status_checks` rule. To make them binding, add
> `check-mirror` and `spec-lint` under Settings → Rules → the `main` ruleset → *Require status checks
> to pass*.

## Where each guardrail is enforced

Some rules are enforced by a script, some by CI, and some only by the documents Claude reads. Knowing
which is which tells you what breaks silently if you skip a step.

| Guardrail | Enforced by |
|---|---|
| Specs are fully specified before build — no Open Questions | `spec-lint.sh` (CI) + `docs/process/` |
| Specs are structurally complete (required sections present) | `spec-lint.sh` (CI), its checks proven by `spec-lint-test.sh` first |
| A spec's id, status and dependencies live once, in its frontmatter, and are consistent across specs | `spec-lint.sh` (CI) |
| The indexes are what the frontmatter generates — never hand-edited, never stale | `docs-lint.sh` (local pre-push) |
| A rulebook cites the sources its version-specific rules rest on, and is re-read before its `stale_after` | `docs-lint.sh` (local pre-push) — the one check that reads the date |
| A spec stays one buildable slice — split past eight requirements | `spec-lint.sh` warns (CI), its ceiling and its fence/comment skips proven by `spec-lint-test.sh`; the reviewer decides |
| Every spec, plan and diff passes a fresh-context review before it moves on | `docs/process/` + `CLAUDE.md` + `SKILL.md` |
| The counts: one review on the spec, one on the plan, one on the PR grouping, **two** on the diff | `docs/process/` + `CLAUDE.md` + `SKILL.md` |
| Both diff reviews happened before the push, and owed criteria are named | PR template |
| The diff reviews gate the **push**, not the merge | `docs/process/` + `CLAUDE.md` + `SKILL.md` |
| Builds run off a reviewed plan, straight through — no per-phase checkpoints | `docs/process/` + `SKILL.md` |
| Emergent issues triaged by kind: reversible → decide, product-changing → escalate | `docs/process/` + `CLAUDE.md` |
| Formatter, linter, type-checker and tests green **before** a push | `docs/process/` + `CLAUDE.md` + PR template |
| Every PR watched and merged on green; `main` watched; red `main` fixed first | `docs/process/` + `CLAUDE.md` + PR template |
| Domain code follows the right rulebook, loading only what's needed | `best-practices/INDEX.md` + `docs/process/` |
| The always-loaded tier stays lean — budget, an area table instead of a digest, one file per decision with an entry behind every fence | `docs-lint.sh` (local pre-push, **not CI**) + `docs/process/completion-ritual.md` |
| A push is refused when the commit being pushed fails `docs-lint` | `scripts/hooks/pre-push-gate`, through the `pre-push` wrapper, **only in a clone where a person ran `sh scripts/hooks/install.sh`** (or the queue installer); `git push --no-verify` skips it, in silence, and nothing checks it server-side. Where it is not installed, the reviewer rule that every reviewer runs the repo's gates is what carries it. The gate runs the pushed commit's own `scripts/docs-lint.sh`, so pushing a branch fetched from someone else runs that branch's linter on your machine, as checking it out and running the linter would |
| The always-loaded set is exactly what the router's table names — `CLAUDE.md`'s imports match it row for row, the set is within its byte budget, and no imported file imports anything itself | `docs-lint.sh` (local pre-push) |
| Every process part is a router row and every row is a file; no stub at the old single-file path | `docs-lint.sh` (local pre-push) |
| Path-scoped rules and agent files keep their shape — frontmatter at byte 0, globs that match something, a body equal to the template, `model: inherit` | `docs-lint.sh` (local pre-push) |
| Every job goes to the role the roles table names, on the model that started the task | `docs/process/agent-roles.md` + `CLAUDE.md` + the `.claude/agents/` files |
| The doc linter's own checks still fire | `docs-lint-test.sh` (local, run when you change the linter) — a fixture per construct, each asserting its failure text |
| The spec linter's own checks still fire | `spec-lint-test.sh` (CI, before the lint) — a fixture per check and per exemption, each asserting its failure text, plus an unfilled copy of the spec template as a live case |
| Any gate you add is itself tested, not just run | `docs/process/reviewer-contract.md` — a gate run only on what it guards proves the artifacts pass, not that the gate works |
| One pull request open at a time when several agents share the repo | `scripts/pr-queue/` (the `pre-push` hook) |
| A branch is rebased on current `main` before it reaches the remote | `scripts/pr-queue/pre-push`, **for branches matching the enforced pattern in a checkout where the queue is installed** — a solo session, a repo that never installs it, and a branch outside the pattern are all still on prose alone. Nothing checks this server-side; GitHub's "require branches to be up to date" is the setting that would |
| The root scaffold matches the skill's canonical copy | `check-mirror.sh` (CI **and** local pre-push — the other gates cannot see the mirror) |
| The mirror check's own checks still fire | `check-mirror-test.sh` (CI, before the mirror check, **this template repo only**) — a fixture per finding, per refusal message and per exemption, each asserting its own message, plus a sweep that breaks each check on its list in turn and requires the cases named for it to fail. A check with no line in the sweep is not covered by it |
| Every script with a `trap` exits on a signal rather than resuming | `signal-test.sh` (CI, in the check-mirror workflow, **this template repo only**) |
| The template's own specs, in `template-specs/`, pass spec-lint | `spec-lint.sh template-specs` (CI, in the check-mirror workflow, **this template repo only**) |
| Your language's own quality gates | the `ci.yml` you create from `ci.yml.example` |

The rows enforced only by documents are the ones worth reading `docs/process/` for. They hold because the router and the session rhythm load with `CLAUDE.md` every session and the
other parts are pulled when the router says — not because anything fails when they're skipped.

## Maintaining and extending

**Changing the scaffold.** Edit the canonical copy under `.claude/skills/spec-driven/template/`, run
`sh scripts/sync-from-skill.sh`, and commit both copies. Run `sh scripts/check-mirror.sh` **before
pushing** rather than leaving it to CI. No other gate can see the mirror: `spec-lint.sh` reads only
the one spec directory it is given, and `docs-lint.sh` compares the two scaffolds not at all — it lints the root copy, so a
one-sided edit passes it whichever side you edited. `check-mirror.sh` is the only gate that
compares them, and it goes red on a one-sided change in either direction. A session hand-edited the
root scaffold here and got every other gate green on a change that had broken the mirror; a reviewer
caught it before the push, and nothing else would have until CI. A **deletion or rename** in the payload needs the stale root
file removed by hand — the sync will not do it.

**Changing the mirror check.** After any edit to `scripts/check-mirror.sh`, run
`sh scripts/check-mirror-test.sh`. A new check needs a case that trips it, a case it must leave
alone, and a line in the sweep at the bottom of that file that breaks it. The line is not optional:
the sweep can only break the checks it has a line for, so it fails when one of *those* can be broken
without its cases noticing, and it passes straight over a check that was added without one. A check
that can stop in more than one way, such as a pattern with several alternatives, needs a line and a
case for each way. A new root-only file needs only a line in the script's `ROOT_ONLY` list, because
the test builds its fixtures from that list.

**Adding a best-practices domain.** Create `docs/best-practices/<domain>/<domain>.md` written the way
the existing ones are: frontmatter (`type: Rulebook`, `title`, `description`, its `sources` — each
fetched and read before it is cited — and a `stale_after` about a year out), a short "how to use", an
internal index so a session can load one section, and imperative ✅/🔴 rules, with a footnote naming
its source on any rule that states a version-specific fact. docs-lint fails a rulebook without them;
`docs/process/knowledge-layout.md` → *Rulebooks* has the rules. Then add **one row** to
`docs/best-practices/INDEX.md`. The index is a router; the detail belongs in the doc.

**Keeping `CLAUDE.md` lean.** This is the file loaded on every session, so its size is a running cost.
A new architectural decision is **one file in its area under `docs/decisions/`**: its full entry in the
body and **one fence** in its frontmatter — never a paragraph, never the only home of a fact, and
never a line in `CLAUDE.md`, which names only the areas. If an edit pushes a section past a few lines,
the detail belongs in `docs/` behind a pointer.

**Recording what a spec delivered.** The completion ritual exists to stop the always-loaded tier
regrowing one spec at a time. A spec's status lives in its frontmatter alone, and Key Decisions is
grouped by area rather than kept as a per-spec changelog.

## Troubleshooting

**Claude isn't following the workflow.** Check that `CLAUDE.md` exists at the repository root and that
you started the session in the repository directory. In Claude Code you can invoke the skill directly
with `/spec-driven` (or `/spec-driven:spec-driven` from the plugin); if neither exists, check
`/plugin` → Installed shows `spec-driven` enabled, and the Errors tab for why it did not load. In Cowork, confirm the skill is installed under Settings → Capabilities — a
Claude Code install doesn't carry over.

**spec-lint fails on a spec.** It reports the file and the reason. A frontmatter failure names the
line and the rule it broke, or the key that is missing or inconsistent; a spec written before specs
carried frontmatter fails on every one of them, and `docs/process/knowledge-layout.md` → *Migrating*
is the procedure. A missing section means a required
heading (`## Overview`, `## Scope`, `## Functional Requirements`, `## Implementation Phases`) isn't
there. A banned header means the spec still contains "Open Questions" or "Checkpoint" — resolve the
question and write the answer into the spec rather than parking it. Warnings never fail the run:
unfilled template placeholders like `SPEC-XXX`, requirements with no acceptance criteria, and a spec
over the eight-requirement ceiling.

**spec-lint warns that a spec has too many requirements.** The usual fix is to split it in two and
record the pair as an arc (`arc` and `arc_order` in both specs' frontmatter), cutting along a seam the system already has — a
layer, a surface, the point where something inert goes live — rather than at whichever requirement
happens to be ninth. If the spec genuinely can't be divided, say why in one line under *Scope → In
Scope* and let the reviewer accept or reject it. "It's all one feature" is the claim to be most
skeptical of, since it's what every over-scoped spec says about itself.

**`check-mirror` is red.** Read the finding type, then work out **which side you edited** — the
repair depends on it. `MISSING`, `DIFFERS` or `MODE` after a *payload* edit means you didn't sync: run
`sh scripts/sync-from-skill.sh`, review the diff, commit both copies. `DIFFERS` or `MODE` after a
*root* edit means you hand-edited a generated file, and syncing would discard your work and then
report green: move the change into `.claude/skills/spec-driven/template/` first, then sync.
(`MISSING` has only the one cause — a payload file absent from the root — so sync is always its
repair.) One root edit is repaired the other way: bookkeeping for one of the template's own specs —
an inventory row, a line in `CLAUDE.md`, or a new decision file, which reports as `ORPHAN` — is
reverted, not moved, because moving it ships this template's records to every derived project
(`template-specs/README.md`).
`ORPHAN` means a root file has no counterpart in the payload, usually left behind by a deletion —
remove it by hand, restore it to the payload if the deletion was a mistake, or, if it's genuinely
root-only, add it to `ROOT_ONLY` in the script or keep it under a directory listed in
`ROOT_ONLY_DIRS`. Three rarer types: `DELETED` means a payload file is still
tracked by git but gone from your working copy, so stage the deletion; `STALE EXEMPTION` means the
script's `ROOT_ONLY` list names a file that no longer exists, or its `ROOT_ONLY_DIRS` list names a
directory that holds no tracked file, so drop that entry (the one exception is a `ROOT_ONLY` entry
that names a directory: the line says so, and the entry moves to `ROOT_ONLY_DIRS` instead, because
the file list exempts exact paths and a directory named there exempts nothing); `SHIPPED EXEMPTION` means the payload
carries a file under a directory that `ROOT_ONLY_DIRS` exempts at the root, and a directory cannot be
both, so remove the file from the payload or the entry from the list.

A line that starts with `error:` is different from a finding: the check refused to compare anything
and exited with status 2, because it was not given something it could compare. Most of these name
the environment, such as a missing `git` or a payload directory that is not there. One names the
script's own lists: `error: ROOT_ONLY entry './README.md' has a '.' or '..' path component`, or the
same for `ROOT_ONLY_DIRS`. An entry in either list has to be written exactly as `git ls-files`
prints the path, which means starting at the repository root with no leading `./` or `/`, no
trailing `/`, no whitespace around it and no wildcard such as `*`. An entry written any other way
would not match the file it was meant to name, so the check stops and names each such entry along
with what is wrong with it. The repair is to rewrite the entry in `scripts/check-mirror.sh`, not to
delete it: the file or directory it means is usually there. A space inside a name is fine. One case
needs more than a rewrite: an entry in `ROOT_ONLY` that ends in `/` usually names a directory, and
`ROOT_ONLY` lists files, so move it to `ROOT_ONLY_DIRS` and drop the slash there.

If you changed `scripts/check-mirror.sh` itself and the workflow fails one step earlier, in *Run the
mirror-check corpus*, the test of the check is what failed. Run `sh scripts/check-mirror-test.sh`
locally. A line starting `FAIL` names the case and what it expected. A line starting `FAIL  plant`
means the sweep could not show that one check on its list is still tested. Either the line that the
plant edits has changed, in which case the plant needs updating to match it, or a case named for
that check no longer fails when the check is broken, in which case the check needs a case that does.

**`check-mirror` fails in a project I created from this template.** It's meant to, and the fix is to
delete it. That check exists to keep the template's own two copies of the scaffold identical; your
project has one scaffold, and customizing `CLAUDE.md` or `docs/` makes the root differ from the copy
bundled in the skill. Remove `scripts/check-mirror.sh`, `scripts/check-mirror-test.sh`,
`scripts/sync-from-skill.sh`, `.github/workflows/check-mirror.yml` and `scripts/signal-test.sh`,
along with `.claude-plugin/`, which publishes this template's skill, and `template-specs/`, which
holds the template's own specs and is linted only by that workflow. `scripts/signal-test.sh` would
not fail in your project; it goes because that workflow is the only thing that runs it. This is the
same list as step 5 of the Quick start, which gives the reason for each item. Keep the rest of `.claude/skills/spec-driven/` unless you use the plugin.

**My edits to `docs/` keep disappearing.** In *this* template repository, the root `docs/`,
`CLAUDE.md` and `.github/` are generated from the skill's payload, and the sync overwrites them. Edit
the payload instead.

In a project created from the template the root files are yours, and nothing should overwrite them —
provided you deleted `scripts/sync-from-skill.sh` at setup. If you kept it, don't run it: your
project still carries the bundled payload copy, and the script's `cp -R` would overwrite your
customized `CLAUDE.md`, `docs/` and `.github/` with the blank template versions, then report success.

**CI is green but nothing was really checked.** Until you turn `ci.yml.example` into a real `ci.yml`,
the only check running in your project is spec-lint, which knows about your specs and nothing about
your code. (`docs-lint` is a local pre-push gate and never runs here.) (In this template repository itself, the mirror check runs too — it also
knows nothing about your code.)

**docs-lint fails on `CLAUDE.md` being over budget.** The fix is a cut, not a bigger number: move the
detail into `docs/` behind a pointer, then re-set `CLAUDE_MAX_BYTES` in `scripts/docs-lint.sh` to what
the file measures afterwards. Raising the cap to admit the edit in hand is exactly the failure the
budget exists to catch, and it is how a sibling project's always-loaded file reached 87 KB.

**docs-lint says an index is stale or missing.** An index is generated from the frontmatter: run
`sh scripts/gen-index.sh` and commit the result. Never edit it by hand, and resolve a merge conflict in
one the same way. If docs-lint says the generator *refuses* a tree, a file in it cannot be read or
lacks a key the index lists — spec-lint names the line.

**docs-lint says a rulebook is stale.** Its `stale_after` date has passed: the claim that its sources
were read has expired. Re-fetch every source it cites, correct any rule a source no longer supports,
and move `stale_after` forward about a year. This is the one check that turns red with no change to
the tree — on purpose, since a rulebook nobody has re-read is not one to follow unchecked.

**docs-lint says a fence has no entry, or refuses something in `CLAUDE.md`'s Key Decisions.** A decision
is one file in its area directory: its fence in the frontmatter `description`, its entry in the body
above `## History` — never a line in `CLAUDE.md`, which carries only the table of areas. A fence that
is the only home of a fact has quietly turned the register's front page into the archive. A repo whose
register predates one file per decision fails on every old file; the fix is the migration in
`docs/process/knowledge-layout.md`.

**A push was refused with "PUSH REFUSED — you do not hold the PR queue lock".** The PR queue is
installed and that branch is in a multi-agent run, so it has to take its turn: `queue.sh ticket`,
poll `queue.sh turn`, then `queue.sh acquire`. The queue applies to every branch by default; if
this branch genuinely is not part of such a run, narrow `enforce-branches` in the queue directory
deliberately (`install.sh '<regex>'`), knowing that a narrowed pattern fails open the day naming
moves on. `PR_QUEUE_BYPASS=1 git push …` overrides it for one push.

**An agent has been waiting in the queue for a long time.** Run `queue.sh status`. If a session holds
the lock and has stopped, the queue breaks that lock on its own after 90 minutes — but only once
there's also no pull request open and `main` is green, since age alone doesn't prove a session is
dead. If it says it could not read the remote, that's `gh` failing rather than the queue stalling:
every remote check deliberately waits instead of guessing, so a check that can't run holds the line.

**A review keeps finding more things.** Two rounds in the same frame is the cap. After that, change
the angle rather than iterating — have a reviewer try to *build* the thing, or read the whole module
instead of the diff. Exit when a fresh angle finds nothing, not when you reach a round number.

**The first review came back clean — is the second one still needed?** On a diff, yes. "Never exit on
a round count" governs when to stop *above* the required two, not permission to stop below it. A
clean review means nothing was found within the frame that reviewer was given. On a spec or a plan,
one clean review does close the gate. The reasoning, and the measurements behind it, are in
`docs/process/reviewer-contract.md`.
