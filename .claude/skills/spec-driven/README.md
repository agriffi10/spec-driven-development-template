# spec-driven (skill)

The **behavior** layer of the
[spec-driven-development-template](https://github.com/agriffi10/spec-driven-development-template):
the workflow Claude follows to author specs, run plan-gated builds, put spec/plan/diff through a blocking
fresh-context review gate, watch PRs/main, and run the completion ritual. The full method and rationale live in the top-level `README.md` and in
`docs/process/` (one file per part, behind the router `docs/process/INDEX.md`).

## Files here

- **`SKILL.md`** — the workflow Claude executes. **Claude Code auto-discovers it** at this path
  (`.claude/skills/spec-driven/SKILL.md`) — no install needed in a repo that contains it.
- **`template/`** — the **canonical copy** of the repo scaffold (`CLAUDE.md`, `docs/`, `scripts/`,
  `tests/`, `.github/`, `.claude/`). It lives here so the skill is self-contained and can scaffold a *different, pre-existing*
  repo. This is the **source of truth**; the repo root mirrors it (run `scripts/sync-from-skill.sh`
  after editing here, and commit both). `scripts/check-mirror.sh` runs in CI and goes red if the two
  drift in either direction — including the orphan a payload *deletion* leaves at the root, which the
  sync cannot clean up. `scripts/check-mirror-test.sh` runs before it in the same workflow and tests
  the check itself, with a fixture for each finding and each refusal message. The workflow is not a
  required status check yet, so red does not block a merge.

## Using it

- **Claude Code, as a plugin:** this repository publishes the skill through
  `.claude-plugin/marketplace.json`. Install once per machine with
  `/plugin marketplace add agriffi10/spec-driven-development-template` and
  `/plugin install spec-driven@agriffi10-spec-driven` at user scope; take later commits on `main`
  with `claude plugin update spec-driven@agriffi10-spec-driven` (or `/plugin` → Installed → Update
  now) or the marketplace's auto-update. It is invoked as `/spec-driven:spec-driven`. The plugin's
  root is this folder, so it carries `SKILL.md`, this README and `template/`, and nothing else from
  the repository; the relative links and maintenance scripts named here exist only in a clone.
- **Claude Code, committed:** a repository that contains this folder gets it automatically. Invoke
  explicitly with `/spec-driven`, or just describe the task ("draft a spec for X", "build SPEC-007",
  "run the completion ritual") and it triggers.
- **Cowork:** install once into Settings → Capabilities (global across repos). Zip this `spec-driven/`
  folder with a `.skill` extension and use the install button, or add it via settings. A Cowork install
  is separate from Claude Code's auto-discovery.
