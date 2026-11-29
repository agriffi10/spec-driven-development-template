#!/bin/sh
# check-mirror-test.sh — the fixture corpus for scripts/check-mirror.sh, and its mutation sweep.
#
# Why this exists. The mirror check is a GATE: few checks, each of which goes silent invisibly.
# Running it over this repository proves the repository passes and proves NOTHING about whether
# any check still fires — and half of a gate's regressions are false positives, which a corpus of
# only failures cannot see. So every finding and every refusal the gate can print has a case that
# trips it, and the silence cases say what it must leave alone.
#
# Each case asserts the gate's own TEXT together with its exit code, never a code or a count alone.
# The neighbouring path returns the same code: MISSING, DIFFERS and ORPHAN all exit 1, and every
# refusal exits 2. A finding is asserted as a whole line of stdout beside a verdict that counts the
# findings, and a refusal as the whole of stderr, so a neighbour firing beside the expected one
# fails the case too; where one neighbour is the likely impostor the case also names it as absent.
#
# How a case runs. The gate resolves its repository from `$0`, so each case builds a throwaway
# repository under this harness's scratch — at a path containing a space, where an earlier version
# of the gate went wrong — copies the gate under test to scripts/check-mirror.sh inside it, and
# runs that copy from OUTSIDE the repository. The baseline fixture is built from the two lists in
# the gate under test, so a root-only file added there later needs nothing changed here. A case
# that needs a different list rewrites the list in its own copy, and the rewrite is asserted to
# have landed: one that matched nothing would leave the case testing the unmodified gate. Files are
# staged with `git add` and never committed (the gate reads `git ls-files`), so no git identity is
# needed, and the developer's global and system git configuration are shut out, because a global
# `core.quotePath=false` or an excludes file would change what several cases see.
#
# Every run of the gate gets a private, empty TMPDIR, and every assertion fails if anything is
# left in it: that is the gate's own scratch cleanup, on every path, findings and refusals alike.
#
# THE MUTATION SWEEP. A corpus proves its checks fire only if breaking a check turns a case red,
# so after the cases pass, each PLANT below breaks one check in a copy of the gate — an edit that
# must change exactly one line and leave a script that still parses — and re-runs the cases named
# for that check, expecting every one of them to fail. A plant whose cases all still pass is a
# check nothing here tests, a named case that still passes is one that never needed the check, and
# a plant naming a case that does not exist fails rather than passing over nothing.
#
# The sweep is NOT a proof that every check is tested. It breaks the checks someone wrote a plant
# for, in the ways someone thought to break them; a check with no plant, or a way of stopping that
# no plant removes, is invisible to it. A new check owes its plants as well as its cases.
#
# What the sweep knowingly does NOT plant, and why, so that nobody reads the list as complete:
#   - the gate's signal line, which scripts/signal-test.sh owns;
#   - the `mktemp` failure, which exits 2 with no text of the gate's own to assert, and whose
#     mutant would go on to write its lists at the filesystem root;
#   - the blank-line guards on the tracked list, the payload list and the mirrored list: git never
#     prints an empty path, so removing any of them changes nothing a case could see;
#   - `IFS=` on the two reads of ROOT_ONLY and ROOT_ONLY_DIRS themselves, `-r` on every read, and
#     the quotes round `"$dir"` in the two patterns: each guards against an entry or a path the
#     gate refuses before that line is reached (whitespace round an entry, a glob character in
#     one, a backslash in a tracked path, which git prints quoted);
#   - the two `sort -o` calls on the payload and root lists: the first only orders the findings,
#     and the second matters only where the locale collates differently from git's byte order,
#     which no locale both macOS and the CI runner are sure to carry does;
#   - `set -e`, which no single finding or refusal depends on.
#
# Usage: sh scripts/check-mirror-test.sh [case-name-substring]
#   CHECK_MIRROR_TEST_SRC=<file>     take the gate from <file> (the sweep uses this)
#   CHECK_MIRROR_TEST_NO_SWEEP=1     run the cases only
# Both are announced when set, so a value leaked in from the environment cannot pass for a full
# run against this repository's gate.
# Exit 0: every case passed, and every plant unless the sweep was skipped (the last line says).
# Exit 1: a case or a plant failed. Exit 2: the substring matched no case, or git is missing.
# Exit 3: the harness could not make its scratch or build a fixture (`git init`, `git add` or
#         `git rm` failed); the run says nothing about the gate.
# Any other failure of the harness's own commands ends with the line "stopped before a verdict"
# and that command's status. So does a signal, with status 1.
# Maintenance for THIS template repo (root-only, like check-mirror.sh). POSIX sh; needs git, and
# no network.

set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${CHECK_MIRROR_TEST_SRC:-$ROOT/scripts/check-mirror.sh}"
FILTER="${1:-}"
CASE=""; verdict=""
# A fresh directory from mktemp, never a name this script chose: `mkdir -p` on a predictable
# name accepted whatever was already there, a symlink included, and the cleanup below then
# removed the symlink's target. The template names TMPDIR because a bare `mktemp -d` ignores it
# on macOS. Made before the traps, as the gate's is, so there is never a cleanup to run on an
# empty name.
WORK=$(mktemp -d "${TMPDIR:-/tmp}/check-mirror-test.XXXXXX") || {
  echo "error: check-mirror-test: could not make a scratch directory under ${TMPDIR:-/tmp}" >&2
  exit 3
}
# A signal EXITS, and the EXIT trap then cleans up: a handler that only cleaned up let the shell
# resume after it with its scratch gone. HUP and PIPE are trapped too, because dash runs no EXIT
# trap when a signal kills it. `scripts/signal-test.sh` holds every script to this.
# The cleanup also says so when the run ends without a verdict — a signal, or a command of the
# harness's own failing under `set -e` — because such a run otherwise ends in silence, or in
# another tool's words, with a status that reads like a failed case. It changes no exit status.
trap 'rc=$?; rm -rf "$WORK"; [ "$rc" -eq 0 ] || [ -n "$verdict" ] || echo "check-mirror-test: stopped before a verdict (exit $rc)${CASE:+, in case $CASE} — a signal, or a command of the harness itself failed. This says nothing about the gate." >&2' EXIT
trap 'exit 1' HUP INT PIPE TERM

# finish <status> — a deliberate non-zero exit: the run reached a verdict of its own.
finish() { verdict=1; exit "$1"; }

# broke <what failed> — the harness could not build a fixture. Not a verdict on the gate.
broke() {
  echo "error: check-mirror-test: $1 — the fixture${CASE:+ for case $CASE} could not be built, so this run says nothing about the gate" >&2
  finish 3
}

command -v git >/dev/null 2>&1 || { echo "error: check-mirror-test: git is required" >&2; finish 2; }
# Parse the gate before exercising it: a syntax error ends every case with the shell's own error
# and a non-zero status, which the sweep would otherwise count as a check going red.
if ! sh -n "$SRC"; then
  echo "FAIL  $SRC does not parse."
  finish 1
fi
# Say which gate this is when it is not the repository's own. The sweep sets the variable for its
# sub-runs; anyone else who has it set should know before reading a single "ok".
if [ -n "${CHECK_MIRROR_TEST_SRC:-}" ]; then
  echo "check-mirror-test: the gate under test is $SRC (CHECK_MIRROR_TEST_SRC is set), NOT this repository's scripts/check-mirror.sh."
fi

mkdir "$WORK/home"
# The physical path, with no doubled slash from a TMPDIR ending in one: the gate prints its root
# as `pwd` gives it, and two refusals are asserted with that path in them.
WORK=$(cd "$WORK" && pwd -P)
SH=$(command -v sh)
GIT=$(command -v git)
PREFIX='.claude/skills/spec-driven/template'

# Shut out every git configuration but the fixture's own, and anything a calling hook exported.
# The ceiling stops repository discovery at the scratch directory, so the case with no repository
# stays one even when TMPDIR itself sits inside a checkout.
HOME="$WORK/home"; XDG_CONFIG_HOME="$WORK/home/.config"
GIT_CONFIG_GLOBAL=/dev/null; GIT_CONFIG_SYSTEM=/dev/null; GIT_CONFIG_NOSYSTEM=1
GIT_CEILING_DIRECTORIES="$WORK"
export HOME XDG_CONFIG_HOME GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_CONFIG_NOSYSTEM GIT_CEILING_DIRECTORIES
# Git exports these to the hooks it runs, and a caller may have set any of them. The first three
# point git at another repository's directory, work tree or index; the object-directory pair would
# make every `git add` here write its blobs into someone else's object store, which it did; the
# common directory and the namespace relocate refs and configuration the same way.
# GIT_CEILING_DIRECTORIES needs no unset, since it is set just above. Nor does
# GIT_DISCOVERY_ACROSS_FILESYSTEM: the ceiling stops discovery inside this scratch directory, before
# any filesystem boundary is reached.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
unset GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_NAMESPACE

pass=0; fail=0; ran=0; rc=0; out=""; err=""; left=""; bad=""

# --- reading and rewriting the gate's two lists -------------------------------------------------

# entries <VAR> <script> — the entries of a single-quoted, one-per-line list, exactly as written.
entries() {
  awk -v v="$1" -v q="'" '
    !on && index($0, v "=" q) == 1 { on = 1; $0 = substr($0, length(v) + 3) }
    on { if (substr($0, length($0)) == q) { print substr($0, 1, length($0) - 1); exit } print }
  ' "$2"
}

LIST=$(entries ROOT_ONLY "$SRC")
DIRS=$(entries ROOT_ONLY_DIRS "$SRC")
# The first listed file that is not the gate itself, and the first listed directory: the cases
# that need "a root-only file" or "the exempt directory" use these rather than a name written here.
F1=$(printf '%s\n' "$LIST" | grep -Fvx 'scripts/check-mirror.sh' | sed -n 1p)
D1=$(printf '%s\n' "$DIRS" | sed -n 1p)
if [ -z "$F1" ] || [ -z "$D1" ]; then
  echo "FAIL  could not read ROOT_ONLY and ROOT_ONLY_DIRS from $SRC — the baseline fixture is built from them."
  finish 1
fi

# set_list <VAR> <entries, one per line> — rewrite that list in the fixture's copy of the gate.
# The new list goes through the environment, because `awk -v` would read its backslashes and
# refuses a newline. The rewrite must be read back as given, and must differ from what was there.
set_list() {
  was=$(entries "$1" "$G")
  NEW="$2" awk -v v="$1" -v q="'" '
    !on && !n && index($0, v "=" q) == 1 { on = 1; n = 1; print v "=" q ENVIRON["NEW"] q }
    on { if (substr($0, length($0)) == q) on = 0; next }
    { print }
  ' "$G" > "$G.new"
  mv "$G.new" "$G"
  now=$(entries "$1" "$G")
  if [ "$now" != "$2" ] || [ "$now" = "$was" ]; then bad="the rewrite of $1 did not land"; fi
}

# changed_lines <old> <new> — "<removed> <added>", which is "1 1" for a one-line edit.
changed_lines() {
  removed=$(diff "$1" "$2" | grep -c '^<' || true)
  added=$(diff "$1" "$2" | grep -c '^>' || true)
  echo "$removed $added"
}

# edit_gate <sed expression> — edit the fixture's copy of the gate; exactly one line must change.
edit_gate() {
  sed "$1" "$G" > "$G.new"
  delta=$(changed_lines "$G" "$G.new")
  [ "$delta" = "1 1" ] || bad="the edit of the gate changed '$delta' line(s) (removed, added), wanted exactly one"
  mv "$G.new" "$G"
}

# --- fixture builders ----------------------------------------------------------------------------

# put <path under the fixture repository> [content] — the content defaults to the path itself.
put() {
  mkdir -p "$(dirname "$R/$1")"
  printf '%s\n' "${2:-$1}" > "$R/$1"
}

# mirror <path> — the same file in the payload and at the root.
mirror() { put "$1" "$1"; put "$PREFIX/$1" "$1"; }

# The three git commands that build a fixture. Each says what failed and stops the run with the
# harness's own status: `git init` used to have both streams thrown away, so when it failed the
# run ended with git's status and not one byte of output.
init_repo() { git init -q "$R" > "$C/init.log" 2>&1 || broke "'git init' failed in $R: $(sed -n 1p "$C/init.log")"; }
track() { git -C "$R" add -A . || broke "'git add' failed in $R"; }
untrack() { git -C "$R" rm -r -q --cached -- "$1" || broke "'git rm --cached $1' failed in $R"; }

# new_fixture — for the case `run` just selected: a repository the gate passes. Every ROOT_ONLY
# file, a tracked file under every ROOT_ONLY_DIRS entry, and BASE mirrored files, one of them
# executable on both sides. $C is the case's scratch, $R the repository, $P its payload and $G
# its copy of the gate.
BASE=3
new_fixture() {
  C="$WORK/$CASE"; R="$C/mirror repo"; P="$R/$PREFIX"; G="$R/scripts/check-mirror.sh"; bad=""
  rm -rf "$C"; mkdir -p "$R/scripts" "$C/tmp" "$C/bin"
  init_repo
  cp "$SRC" "$G"
  printf '%s\n' "$LIST" | while IFS= read -r f; do
    [ -z "$f" ] || [ -e "$R/$f" ] || put "$f"
  done
  printf '%s\n' "$DIRS" | while IFS= read -r d; do
    [ -z "$d" ] || put "$d/README.md"
  done
  mirror CLAUDE.md
  mirror docs/guide.md
  mirror scripts/tool.sh
  chmod +x "$R/scripts/tool.sh" "$P/scripts/tool.sh"
  track
}

# run_gate [VAR=value]... — run the fixture's copy of the gate from outside its repository, with
# a private empty TMPDIR. Leaves stdout in $out, stderr in $err, the status in $rc, and whatever
# is still in that TMPDIR in $left.
run_gate() {
  rm -rf "$C/tmp"; mkdir "$C/tmp"
  set +e
  ( cd "$C" && env TMPDIR="$C/tmp" "$@" "$SH" "$G" > "$C/out" 2> "$C/err" ); rc=$?
  set -e
  out=$(cat "$C/out"); err=$(cat "$C/err"); left=$(ls -A "$C/tmp")
}

# --- assertions ----------------------------------------------------------------------------------

# report <ok> <what was asserted> <why it failed> — a fixture whose setup did not land, or a gate
# that left scratch behind, fails whatever the assertion itself found.
report() {
  r_ok=$1; r_why=$3
  if [ -n "$left" ]; then r_ok=0; r_why="the gate left scratch behind in TMPDIR: $(printf '%s' "$left" | tr '\n' ' ')"; fi
  if [ -n "$bad" ]; then r_ok=0; r_why="fixture: $bad"; fi
  if [ "$r_ok" = 1 ]; then pass=$((pass + 1)); echo "ok    $CASE: $2"
  else
    fail=$((fail + 1)); echo "FAIL  $CASE: $2 — $r_why"
    { printf '%s\n' "$out" | sed 's/^/        stdout: /'; printf '%s\n' "$err" | sed 's/^/        stderr: /'; } | sed -n 1,12p
  fi
}

has_line() { printf '%s\n' "$1" | grep -Fqx -- "$2"; }

# finds <whole line> — exit 1 AND this finding, as a whole line of stdout.
finds() {
  ok=1; why=""
  has_line "$out" "$1" || { ok=0; why="stdout lacked the line: $1"; }
  [ "$rc" -eq 1 ] || { ok=0; why="exit $rc, wanted 1"; }
  report "$ok" "finds ${1%% —*}" "$why"
}

# verdict <problems> <payload files> — exit 1 AND the verdict line with both counts, so a
# neighbouring finding that also fired, or a finding that printed without counting, fails here.
verdict() {
  ok=1; why=""; want="check-mirror: $1 problem(s) across $2 payload file(s)."
  has_line "$out" "$want" || { ok=0; why="stdout lacked the line: $want"; }
  [ "$rc" -eq 1 ] || { ok=0; why="exit $rc, wanted 1"; }
  report "$ok" "verdict of $1 problem(s) across $2 file(s)" "$why"
}

# refuses <the whole of stderr> — exit 2 AND exactly this refusal, with nothing beside it.
refuses() {
  ok=1; why=""
  [ "$err" = "$1" ] || { ok=0; why="stderr was not exactly: $1"; }
  [ "$rc" -eq 2 ] || { ok=0; why="exit $rc, wanted 2"; }
  report "$ok" "refuses with $(printf '%s\n' "$1" | sed -n 1p)" "$why"
}

# no_findings — a refusal that comes before any finding leaves stdout empty.
no_findings() {
  ok=1; why=""
  [ -z "$out" ] || { ok=0; why="stdout was not empty"; }
  report "$ok" "prints no finding" "$why"
}

# absent <prefix> — no line of stdout or stderr starts with this. A prefix, not a substring: the
# verdict's help text names every finding type in passing.
absent() {
  ok=1; why=""
  if printf '%s\n%s\n' "$out" "$err" | awk -v p="$1" 'index($0, p) == 1 { hit = 1 } END { exit hit ? 0 : 1 }'; then
    ok=0; why="a line starts with: $1"
  fi
  report "$ok" "no ${1% } line" "$why"
}

# silent <payload files> — exit 0, the success line with its count as the whole of stdout, and
# nothing on stderr: no finding and no refusal of any kind. The false-positive half of the corpus.
silent() {
  ok=1; why=""; want="check-mirror: $1 payload file(s) compared both ways, root matches."
  [ -z "$err" ] || { ok=0; why="stderr was not empty"; }
  [ "$out" = "$want" ] || { ok=0; why="stdout was not exactly: $want"; }
  [ "$rc" -eq 0 ] || { ok=0; why="exit $rc, wanted 0"; }
  report "$ok" "passes in silence over $1 file(s)" "$why"
}

run() {
  case "$1" in
    *"$FILTER"*) CASE=$1; ran=$((ran + 1)); return 0 ;;
  esac
  return 1
}

# --- silence: what the gate must leave alone ----------------------------------------------------

if run baseline-ok; then
  new_fixture; run_gate
  silent "$BASE"
fi

# .claude/skills/ is the skill, not the mirror: SKILL.md, the skill's README and any other skill
# sit outside the payload and owe no payload counterpart.
if run skill-files-ok; then
  new_fixture
  put .claude/skills/spec-driven/SKILL.md; put .claude/skills/spec-driven/README.md
  put .claude/skills/another-skill/SKILL.md
  track; run_gate
  silent "$BASE"
fi

# The payload prefix ends at the slash: a sibling directory and a sibling file that merely start
# with the payload's name are part of the skill, not payload files with a strange path.
if run payload-sibling-ok; then
  new_fixture
  put "$PREFIX-old/docs/guide.md"; put "$PREFIX.md"
  track; run_gate
  silent "$BASE"
fi

# The lists are what git tracks. An untracked file and a git-ignored one, at the root and inside
# the payload, are not drift — or .DS_Store and node_modules/ would turn a clean tree red.
if run untracked-ok; then
  new_fixture
  printf '%s\n' '*.log' 'node_modules/' > "$R/.git/info/exclude"
  put scratch.md; put docs/draft.md; put "$PREFIX/docs/payload-draft.md"
  put debug.log; put node_modules/pkg/index.js; put "$PREFIX/debug.log"
  run_gate
  silent "$BASE"
fi

# A mirrored path containing a space, and a mirrored name that is not ASCII. Git prints the second
# quoted unless core.quotePath is off, and a quoted path is refused.
if run mirrored-space-nonascii-ok; then
  new_fixture
  mirror "docs/my guide.md"; mirror "docs/café.md"
  track; run_gate
  silent $((BASE + 2))
fi

# The same two names under the exempt directory.
if run dir-space-nonascii-ok; then
  new_fixture
  put "$D1/my notes.md"; put "$D1/café.md"
  track; run_gate
  silent "$BASE"
fi

# A name that ENDS in a space, mirrored on both sides and then alone under the exempt directory.
# Git tracks such a name and prints it as it is, so every read of a list has to keep the line
# whole: a `read` without `IFS=` trims the space, and the gate then looks for a file that is not
# there (DELETED), or stops subtracting an exempt file from the orphan walk.
if run mirrored-trailing-space-ok; then
  new_fixture
  mirror "docs/x.md "
  track; run_gate
  silent $((BASE + 1))
fi
if run dir-trailing-space-ok; then
  new_fixture
  put "$D1/notes.md "
  track; run_gate
  silent "$BASE"
fi

# A directory and a file that share the exempt directory's name as a prefix, mirrored properly on
# both sides, are ordinary mirrored paths: the payload side of the match ends at the slash too.
if run dir-sibling-mirrored-ok; then
  new_fixture
  mirror "$D1-old/x.md"; mirror "$D1.md"
  track; run_gate
  silent $((BASE + 2))
fi

# A list need not be written in sorted order. `comm` needs sorted input, so the gate sorts.
if run list-unsorted-ok; then
  new_fixture
  set_list ROOT_ONLY "zz-root-only.md
$LIST"
  put zz-root-only.md
  track; run_gate
  silent "$BASE"
fi
if run dirs-unsorted-ok; then
  new_fixture
  set_list ROOT_ONLY_DIRS "zz-own
$DIRS
aa-own"
  put zz-own/notes.md; put aa-own/notes.md
  track; run_gate
  silent "$BASE"
fi

# A well-formed entry may hold a space INSIDE a name: only whitespace around an entry is refused.
if run entry-interior-space-ok; then
  new_fixture
  set_list ROOT_ONLY "$LIST
notes/read me.md"
  set_list ROOT_ONLY_DIRS "$DIRS
own specs"
  put "notes/read me.md"; put "own specs/SPEC-001.md"
  track; run_gate
  silent "$BASE"
fi

# A blank line in either list is skipped, not read as an entry that matches nothing.
if run entry-blank-line-ok; then
  new_fixture
  set_list ROOT_ONLY "$F1

$(printf '%s\n' "$LIST" | grep -Fvx -- "$F1")"
  set_list ROOT_ONLY_DIRS "
$DIRS"
  run_gate
  silent "$BASE"
fi

# --- findings: exit 1, one line each, and the verdict ---------------------------------------------

# In the payload, absent from the root. Not DIFFERS: `cmp` against a missing file fails too.
if run missing; then
  new_fixture
  rm "$R/docs/guide.md"
  track; run_gate
  finds "MISSING  docs/guide.md — in the skill payload, absent from the repo root"
  absent "DIFFERS "
  verdict 1 "$BASE"
fi

if run differs; then
  new_fixture
  put docs/guide.md "edited at the root"
  track; run_gate
  finds "DIFFERS  docs/guide.md"
  absent "MODE "
  verdict 1 "$BASE"
fi

# The executable bit, in each direction: the two halves of one condition, and a fixture exercising
# either would leave the other half free to be deleted.
if run mode-payload-exec; then
  new_fixture
  chmod -x "$R/scripts/tool.sh"
  track; run_gate
  finds "MODE     scripts/tool.sh — executable bit differs between payload and root"
  absent "DIFFERS "
  verdict 1 "$BASE"
fi
if run mode-root-exec; then
  new_fixture
  chmod +x "$R/docs/guide.md"
  track; run_gate
  finds "MODE     docs/guide.md — executable bit differs between payload and root"
  absent "DIFFERS "
  verdict 1 "$BASE"
fi

# A tracked payload file removed from the worktree and not yet staged. The root copy is still
# there, so without its own check this reads as DIFFERS. The root copy is reported too, as the
# ORPHAN it becomes once the deletion is staged: the reverse walk asks the worktree, not the index,
# whether the payload holds a counterpart. Two findings for one cause, and both are true.
if run deleted; then
  new_fixture
  rm "$P/docs/guide.md"
  run_gate
  finds "DELETED  docs/guide.md — tracked in the payload but missing from the worktree"
  finds "ORPHAN   docs/guide.md — tracked at the repo root with no counterpart in the skill payload"
  absent "DIFFERS "
  absent "MISSING "
  verdict 2 "$BASE"
fi

if run root-orphan; then
  new_fixture
  put docs/old.md
  track; run_gate
  finds "ORPHAN   docs/old.md — tracked at the repo root with no counterpart in the skill payload"
  verdict 1 "$BASE"
fi

# The rest of .claude/ IS mirrored — only .claude/skills/ is skipped — so a rule file with no
# payload counterpart is an orphan like any other.
if run claude-rules-orphan; then
  new_fixture
  put .claude/rules/r.md
  track; run_gate
  finds "ORPHAN   .claude/rules/r.md — tracked at the repo root with no counterpart in the skill payload"
  verdict 1 "$BASE"
fi

# A listed file that is gone. The entry is exempt from the orphan walk, so nothing else reports it.
if run stale-file; then
  new_fixture
  rm "$R/$F1"
  track; run_gate
  finds "STALE EXEMPTION  $F1 — listed as root-only but does not exist"
  absent "ORPHAN "
  verdict 1 "$BASE"
fi

# A listed directory that is gone, and one that is still there holding only an untracked file:
# the check reads what git tracks, so both are stale.
if run stale-dir-gone; then
  new_fixture
  rm -r "${R:?}/$D1"
  track; run_gate
  finds "STALE EXEMPTION  $D1/ — listed as a root-only directory but holds no tracked file"
  verdict 1 "$BASE"
fi
if run stale-dir-untracked; then
  new_fixture
  rm -r "${R:?}/$D1"
  track
  put "$D1/untracked.md"
  run_gate
  finds "STALE EXEMPTION  $D1/ — listed as a root-only directory but holds no tracked file"
  verdict 1 "$BASE"
fi

# Each listed directory is judged on its own. A stale entry listed AFTER one that holds files is
# still stale: a count carried over from the entry before it would let it pass.
if run stale-dir-after-held; then
  new_fixture
  set_list ROOT_ONLY_DIRS "$DIRS
ghost"
  run_gate
  finds "STALE EXEMPTION  ghost/ — listed as a root-only directory but holds no tracked file"
  verdict 1 "$BASE"
fi

# "Holds a tracked file" means a file on the ROOT side of the split. A directory inside the skill
# holds tracked files and none that the orphan walk ever sees, so an entry naming it exempts
# nothing and is stale; counted against the whole tracked list it would pass.
if run stale-dir-inside-skill; then
  new_fixture
  set_list ROOT_ONLY_DIRS "$DIRS
$PREFIX/docs"
  run_gate
  finds "STALE EXEMPTION  $PREFIX/docs/ — listed as a root-only directory but holds no tracked file"
  verdict 1 "$BASE"
fi

# A DIRECTORY named in the file list. Every file under it is listed too, so nothing is an orphan
# and the entry is simply dead: it exempts no path, and before it had a check of its own it
# passed the existence test in silence. The repair is the other list, and the line says so.
if run file-list-names-a-directory; then
  new_fixture
  set_list ROOT_ONLY "$LIST
own-notes/a.md
own-notes"
  put own-notes/a.md
  track; run_gate
  finds "STALE EXEMPTION  own-notes — listed as a root-only file but is a directory, so it exempts nothing: list it in ROOT_ONLY_DIRS instead"
  absent "ORPHAN "
  verdict 1 "$BASE"
fi

# A file and a directory of the same name are not counterparts, in either direction. Each walk
# asks for a FILE, so these are reported as what they are; a test for mere existence would send
# all three to `cmp` or past the orphan check.
#   - the root holds a directory where the payload has a file: MISSING, not DIFFERS;
if run root-is-a-directory; then
  new_fixture
  rm "$R/docs/guide.md"; mkdir "$R/docs/guide.md"
  track; run_gate
  finds "MISSING  docs/guide.md — in the skill payload, absent from the repo root"
  absent "DIFFERS "
  verdict 1 "$BASE"
fi
#   - a tracked payload file replaced in the worktree by a directory, not yet staged: DELETED (and
#     the ORPHAN beside it, as in the plain `deleted` case), not DIFFERS;
if run payload-file-became-a-directory; then
  new_fixture
  rm "$P/docs/guide.md"; mkdir "$P/docs/guide.md"
  run_gate
  finds "DELETED  docs/guide.md — tracked in the payload but missing from the worktree"
  finds "ORPHAN   docs/guide.md — tracked at the repo root with no counterpart in the skill payload"
  absent "DIFFERS "
  verdict 2 "$BASE"
fi
#   - the payload tracks a file INSIDE a directory whose name is a tracked file at the root: the
#     root file is an ORPHAN, and the payload file is MISSING. Everything here is tracked on both
#     sides, so this does not lean on what the walks do with an untracked counterpart.
if run payload-directory-root-file; then
  new_fixture
  put "$PREFIX/docs/old.md/inner.md"; put docs/old.md
  track; run_gate
  finds "ORPHAN   docs/old.md — tracked at the repo root with no counterpart in the skill payload"
  finds "MISSING  docs/old.md/inner.md — in the skill payload, absent from the repo root"
  verdict 2 $((BASE + 1))
fi

# A root file whose name ends in a space, beside a payload file with the same name less the space.
# They are different files, so the root one is an ORPHAN; a read that trimmed the line would find
# the payload file and pass it.
if run orphan-with-trailing-space; then
  new_fixture
  put "docs/guide.md "
  track; run_gate
  finds "ORPHAN   docs/guide.md  — tracked at the repo root with no counterpart in the skill payload"
  verdict 1 "$BASE"
fi

# The same name under the exempt directory in the payload: reported with its space intact.
if run shipped-trailing-space; then
  new_fixture
  mirror "$D1/x.md "
  track; run_gate
  finds "SHIPPED EXEMPTION  $D1/x.md  — in the skill payload, under a directory listed as root-only"
  verdict 1 $((BASE + 1))
fi

# The payload ships a file under the exempt directory, and the root holds the identical file. The
# forward walk is satisfied and the root copy is exempt from the reverse walk, so the shipped
# check is the only thing standing between this tree and a pass.
if run shipped-identical; then
  new_fixture
  mirror "$D1/x.md"
  track; run_gate
  finds "SHIPPED EXEMPTION  $D1/x.md — in the skill payload, under a directory listed as root-only"
  absent "MISSING "
  absent "DIFFERS "
  absent "ORPHAN "
  verdict 1 $((BASE + 1))
fi

# An entry naming a tree the payload mirrors, with a real orphan under it at the root. The entry
# exempts the orphan from the reverse walk, and the shipped check fails the run anyway: a
# directory entry cannot be used to make an orphan pass.
if run dir-names-mirrored-tree; then
  new_fixture
  set_list ROOT_ONLY_DIRS "$DIRS
docs"
  put docs/orphan.md
  track; run_gate
  finds "SHIPPED EXEMPTION  docs/guide.md — in the skill payload, under a directory listed as root-only"
  verdict 1 "$BASE"
fi

# The exemption ends at the slash on the root side: a sibling directory and a sibling file that
# share the exempt directory's name as a prefix are still orphans.
if run dir-sibling-orphans; then
  new_fixture
  put "$D1-old/x.md"; put "$D1.md"
  track; run_gate
  finds "ORPHAN   $D1-old/x.md — tracked at the repo root with no counterpart in the skill payload"
  finds "ORPHAN   $D1.md — tracked at the repo root with no counterpart in the skill payload"
  verdict 2 "$BASE"
fi

# --- refusals: exit 2, on stderr, before a verdict -------------------------------------------------

# No git on PATH. The private bin holds only what the gate runs before it asks for git.
if run no-git; then
  new_fixture
  ln -s "$(command -v dirname)" "$C/bin/dirname"
  run_gate PATH="$C/bin"
  refuses "error: git is required to enumerate the repo's files"
  no_findings
fi

if run not-a-work-tree; then
  new_fixture
  rm -rf "$R/.git"
  run_gate
  refuses "error: $R is not a git work tree"
  no_findings
fi

if run payload-dir-absent; then
  new_fixture
  rm -r "$R/.claude"
  track; run_gate
  refuses "error: skill template not found at $P"
  no_findings
fi

# The payload path is there and is a FILE. Still "not found": the check asks for a directory.
if run payload-is-a-file; then
  new_fixture
  rm -r "$P"; put "$PREFIX"
  track; run_gate
  refuses "error: skill template not found at $P"
  no_findings
fi

# A symlink is neither compared nor reported by a file walk. Named relative to the payload.
if run payload-symlink; then
  new_fixture
  ln -s guide.md "$P/docs/link.md"
  track; run_gate
  refuses "error: the skill payload contains symlinks, which this check cannot compare:
  docs/link.md"
  no_findings
fi

# `git ls-files` fails after printing part of a list. The shim fails for that one subcommand and
# passes everything else through, so the work-tree check before it still succeeds.
if run ls-files-fails; then
  new_fixture
  printf '%s\n' '#!/bin/sh' \
    'for a in "$@"; do' \
    '  if [ "$a" = ls-files ]; then echo listed-before-the-failure.md; exit 1; fi' \
    'done' \
    "exec '$GIT' \"\$@\"" > "$C/bin/git"
  chmod +x "$C/bin/git"
  run_gate PATH="$C/bin:$PATH"
  refuses "error: 'git ls-files' failed"
  no_findings
fi

# A tracked name holding a double quote: git prints it quoted whatever core.quotePath says, and a
# quoted line cannot be read as a path. Mirrored on both sides, so nothing else is wrong with it.
if run quoted-path; then
  new_fixture
  mirror 'docs/a"b.md'
  track; run_gate
  refuses 'error: a tracked path needs quoting (newline or quote in the name); refusing to compare:
  ".claude/skills/spec-driven/template/docs/a\"b.md"
  "docs/a\"b.md"'
  no_findings
fi

# A repository that tracks nothing at all.
if run nothing-tracked; then
  new_fixture
  rm -rf "$R/.git"; init_repo
  run_gate
  refuses "error: 'git ls-files' listed no files — refusing to report a vacuous pass"
  no_findings
fi

# Tracked files, none of them under the payload: the directory is there and git ships none of it.
if run payload-untracked; then
  new_fixture
  untrack "$PREFIX"
  run_gate
  refuses "error: no tracked files under $PREFIX — refusing to report a vacuous pass"
  absent "error: compared 0 files"
  no_findings
fi

# "compared 0 files" is a BACKSTOP: the refusal above stands in front of it, and with a real git
# nothing reaches it (a payload list that is not empty holds at least one path, and every path is
# compared). So it is tested as a backstop — the guard in front is removed from this case's copy
# of the gate, the removal asserted to change one line. The fixture is the vacuous pass itself: no
# payload file tracked and every tracked root file root-only, which without the backstop prints
# "0 payload file(s) compared both ways, root matches" and exits 0.
if run zero-compared-backstop; then
  new_fixture
  rm -r "$R/CLAUDE.md" "$R/docs" "$R/scripts/tool.sh"
  track
  untrack "$PREFIX"
  edit_gate 's#^\[ -s "\$tmp/payload" \] || {$#true || {#'
  run_gate
  refuses "error: compared 0 files — refusing to report a vacuous pass"
  absent "check-mirror: "
  no_findings
fi

# --- refusals: a malformed list entry --------------------------------------------------------------
# Each of these used to match nothing and be reported as the wrong problem: a STALE EXEMPTION
# telling the reader to drop an entry whose directory holds files, or an ORPHAN telling them to
# list a file that is listed. Now each is refused by name, before any check reads the lists — so
# the whole of stderr is the entry's own line and the closing line, and stdout is empty.

E_WS="has leading or trailing whitespace — an entry is compared exactly as written, so remove it"
E_LEAD="starts with '/' — write the path from the repository root, with no leading slash"
E_TRAIL="ends with '/' — write it with no trailing slash"
# In the FILE list a trailing slash almost always means a directory, and "drop the slash" would
# leave a directory named in a list of files. The repair there is the other list.
E_TRAIL_FILE="ends with '/' — this list names files: write a file's path with no trailing slash, and move a directory to ROOT_ONLY_DIRS"
E_EMPTY="has an empty path component ('//') — write a single slash"
E_DOT="has a '.' or '..' path component — write the path from the repository root without one (no leading './')"
E_GLOB="contains a glob character ('*', '?' or '[') — an entry is matched literally, never expanded"
E_CLOSE="error: ROOT_ONLY or ROOT_ONLY_DIRS holds a malformed entry, named above — nothing was compared. Write each entry in this script exactly as 'git ls-files' prints the path."
TAB=$(printf '\t')

# malformed <case> <list> <entry, with @ for the list's first real entry> <what is wrong with it>
# The list's first entry is replaced by the malformed spelling of itself, so the file or directory
# it means to name is there, tracked, and would be exempt if the entry were written properly. An
# entry with no @ in it (a bare `.`) replaces the first entry as written.
malformed() {
  run "$1" || return 0
  new_fixture
  first=$(entries "$2" "$G" | sed -n 1p); rest=$(entries "$2" "$G" | sed 1d)
  case "$3" in
    *@*) entry="${3%%@*}$first${3#*@}" ;;
    *)   entry=$3 ;;
  esac
  if [ -n "$rest" ]; then set_list "$2" "$entry
$rest"; else set_list "$2" "$entry"; fi
  run_gate
  refuses "error: $2 entry '$entry' $4
$E_CLOSE"
  no_findings
}

malformed malformed-dir-trailing-slash   ROOT_ONLY_DIRS '@/'       "$E_TRAIL"
malformed malformed-dir-dot-slash        ROOT_ONLY_DIRS './@'      "$E_DOT"
malformed malformed-dir-leading-space    ROOT_ONLY_DIRS ' @'       "$E_WS"
malformed malformed-dir-leading-tab      ROOT_ONLY_DIRS "$TAB@"    "$E_WS"
malformed malformed-dir-glob-star        ROOT_ONLY_DIRS '@/*'      "$E_GLOB"
malformed malformed-dir-glob-bracket     ROOT_ONLY_DIRS '[a-z]@'   "$E_GLOB"
malformed malformed-file-dot-slash       ROOT_ONLY      './@'      "$E_DOT"
malformed malformed-file-dotdot          ROOT_ONLY      'sub/../@' "$E_DOT"
malformed malformed-file-trailing-slash  ROOT_ONLY      '@/'       "$E_TRAIL_FILE"
malformed malformed-file-leading-slash   ROOT_ONLY      '/@'       "$E_LEAD"
malformed malformed-file-empty-component ROOT_ONLY      'sub//@'   "$E_EMPTY"
malformed malformed-file-trailing-space  ROOT_ONLY      '@ '       "$E_WS"
malformed malformed-file-trailing-tab    ROOT_ONLY      "@$TAB"    "$E_WS"
malformed malformed-file-glob-question   ROOT_ONLY      '@?'       "$E_GLOB"

# The `.` and `..` check is ONE line with FOUR ways to stop: two alternatives (`.` and `..`), each
# matched as a whole component by wrapping the entry in a slash on BOTH sides. The leading slash is
# what catches a component at the start, the trailing slash one at the end, and a bare `.` or `..`
# needs both. The cases above only ever put the component at the start or in the middle, so a gate
# that lost the trailing slash passed all of them and went back to reporting `template-specs/.` as
# a STALE EXEMPTION. So: each of the two components, in each of the four positions.
malformed malformed-file-leading-two-dots ROOT_ONLY      '../@'    "$E_DOT"
malformed malformed-file-middle-dot       ROOT_ONLY      'sub/./@' "$E_DOT"
malformed malformed-dir-ends-in-dot       ROOT_ONLY_DIRS '@/.'     "$E_DOT"
malformed malformed-file-ends-in-two-dots ROOT_ONLY      '@/..'    "$E_DOT"
malformed malformed-dir-only-a-dot        ROOT_ONLY_DIRS '.'       "$E_DOT"
malformed malformed-file-only-two-dots    ROOT_ONLY      '..'      "$E_DOT"

# Every defect of every entry in BOTH lists is reported before the exit: two entries in the first
# list, one of them wrong twice over, and one in the second.
if run malformed-all-reported; then
  new_fixture
  set_list ROOT_ONLY "./$F1
$(printf '%s\n' "$LIST" | grep -Fvx -- "$F1")
./ghost/"
  set_list ROOT_ONLY_DIRS "$D1/"
  run_gate
  refuses "error: ROOT_ONLY entry './$F1' $E_DOT
error: ROOT_ONLY entry './ghost/' $E_TRAIL_FILE
error: ROOT_ONLY entry './ghost/' $E_DOT
error: ROOT_ONLY_DIRS entry '$D1/' $E_TRAIL
$E_CLOSE"
  no_findings
fi

# The lists are checked FIRST, before anything is asked of the repository: a malformed entry is
# the script's own configuration, and it is reported even when there is no repository to compare,
# and even when there is no git. Checked after those refusals, it would hide behind them.
if run malformed-before-work-tree; then
  new_fixture
  set_list ROOT_ONLY "./$F1
$(printf '%s\n' "$LIST" | grep -Fvx -- "$F1")"
  rm -rf "$R/.git"
  run_gate
  refuses "error: ROOT_ONLY entry './$F1' $E_DOT
$E_CLOSE"
  no_findings
fi
if run malformed-before-git; then
  new_fixture
  set_list ROOT_ONLY "./$F1
$(printf '%s\n' "$LIST" | grep -Fvx -- "$F1")"
  ln -s "$(command -v dirname)" "$C/bin/dirname"
  run_gate PATH="$C/bin"
  refuses "error: ROOT_ONLY entry './$F1' $E_DOT
$E_CLOSE"
  no_findings
fi

# A filter that matched no case is a misspelling, not a pass — the sweep depends on this exit.
if [ "$ran" -eq 0 ]; then
  echo "check-mirror-test: no case matches '$FILTER'"
  finish 2
fi

echo "----"
echo "check-mirror-test: $pass assertion(s) passed across $ran case(s), $fail failed."
if [ -n "${CHECK_MIRROR_TEST_SRC:-}" ]; then
  echo "check-mirror-test: that was against $SRC, NOT this repository's scripts/check-mirror.sh."
fi
[ "$fail" -eq 0 ] || finish 1

# --- the mutation sweep ----------------------------------------------------------------------------
# Runs only after a clean full run. Each plant is one sed edit to a copy of the gate, and the cases
# that need that check. The plant passes when its edit changed exactly one line, the mutant still
# parses and still carries both lists as written, and EVERY case it names went red against it. A
# silence case is named by a plant too: breaking an exemption must turn it red, or the exemption
# is a comment. The cases that went red are printed, so the pairing is on the record.
#
# THE SWEEP KNOWS ONLY THE CHECKS THAT HAVE A PLANT. A check added to the gate with no line here,
# or a new way for an old check to stop, is invisible to it, and it will report every plant green
# over a gate that is half broken. It did: the `.`/`..` check matches a component by wrapping the
# entry in a slash on both sides, the first plants removed only its two alternatives, and a gate
# without the trailing slash passed all of them. So a compound check owes one plant per way it can
# stop — each alternative of a `case`, each half of an `||`, each test inside a half, each side of
# a wrapper — and one case per position that only that way catches.
#
# A run that skips the sweep says so on its last line. Exit 0 from the cases alone shows that the
# gate passes them, not that they would notice a broken gate, and a skip variable left in the
# environment would otherwise read as a full green run.
if [ -n "$FILTER" ]; then
  echo "check-mirror-test: sweep SKIPPED — a case filter was given, so only the cases matching '$FILTER' ran and no plant did."
  exit 0
fi
if [ -n "${CHECK_MIRROR_TEST_NO_SWEEP:-}" ]; then
  echo "check-mirror-test: sweep SKIPPED — CHECK_MIRROR_TEST_NO_SWEEP is set, so no plant ran and nothing here shows the cases still bite."
  exit 0
fi

splant=0; sfail=0
plant() {  # <name> <sed expression> <case>...
  pname="$1"; pexpr="$2"; shift 2
  M="$WORK/mutant-$pname.sh"
  sed "$pexpr" "$SRC" > "$M"
  delta=$(changed_lines "$SRC" "$M")
  if [ "$delta" != "1 1" ]; then
    sfail=$((sfail + 1)); echo "FAIL  plant $pname: the edit changed '$delta' line(s) (removed, added), wanted exactly one"; return 0
  fi
  # A mutant that does not parse, or that lost a list, fails every case for a reason that has
  # nothing to do with the check — a vacuous plant that looks strong.
  if ! sh -n "$M" 2>/dev/null; then
    sfail=$((sfail + 1)); echo "FAIL  plant $pname: the mutant does not parse, so its cases fail for the wrong reason"; return 0
  fi
  if [ "$(entries ROOT_ONLY "$M")" != "$LIST" ] || [ "$(entries ROOT_ONLY_DIRS "$M")" != "$DIRS" ]; then
    sfail=$((sfail + 1)); echo "FAIL  plant $pname: the edit changed a list, so its cases fail for the wrong reason"; return 0
  fi
  red=""; green=""; reasons=""
  for c in "$@"; do
    set +e
    CHECK_MIRROR_TEST_SRC="$M" CHECK_MIRROR_TEST_NO_SWEEP=1 "$SH" "$0" "$c" > "$WORK/sub.out" 2>&1; prc=$?
    set -e
    case "$prc" in
      0|1) ;;
      *) sfail=$((sfail + 1)); echo "FAIL  plant $pname names a case that does not exist (or its run broke, exit $prc): $c"; return 0 ;;
    esac
    # The name is a substring filter, so one that also matched a second case would credit this
    # plant with a kill its named case did not make.
    if ! grep -q ' across 1 case(s), ' "$WORK/sub.out"; then
      sfail=$((sfail + 1)); echo "FAIL  plant $pname: '$c' matches more than one case — name the case in full"; return 0
    fi
    if [ "$prc" -eq 1 ]; then
      red="$red $c"
      reasons="$reasons$(grep '^FAIL  ' "$WORK/sub.out" | sed -n '1s/^FAIL  /        /p')
"
    else
      green="$green $c"
    fi
  done
  if [ -z "$red" ]; then
    sfail=$((sfail + 1)); echo "FAIL  plant $pname: every case it names still passes — nothing tests that check"
  elif [ -n "$green" ]; then
    # EVERY named case must go red, not one of them. A plant line is a claim about which cases
    # need the check, and a case that passes without it is a claim nobody has tested — which is
    # how a case list comes to look like coverage of a position or an alternative it never probes.
    sfail=$((sfail + 1)); echo "FAIL  plant $pname: named but still passing without that check:$green — name only the cases that need it"
  else
    splant=$((splant + 1)); echo "ok    plant $pname — red:$red"
    # The first assertion each red case failed, so a kill for the wrong reason is visible.
    printf '%s' "$reasons"
  fi
}

# The list entries: each form, each alternative of a form, each list, and that everything is
# reported before the exit.
plant entry-ws-leading-space  's#in " "\*|"\$tab"\*|#in "$tab"*|#'                                   malformed-dir-leading-space
plant entry-ws-leading-tab    's#in " "\*|"\$tab"\*|#in " "*|#'                                      malformed-dir-leading-tab
plant entry-ws-trailing-space 's#|\*" "|\*"\$tab") bad_entry#|*"$tab") bad_entry#'                   malformed-file-trailing-space
plant entry-ws-trailing-tab   's#|\*" "|\*"\$tab") bad_entry#|*" ") bad_entry#'                      malformed-file-trailing-tab
plant entry-leading-slash     's#in /\*) bad_entry#in "") bad_entry#'                                malformed-file-leading-slash
plant entry-trailing-slash    's#in \*/) bad_entry#in "") bad_entry#'                                malformed-dir-trailing-slash malformed-file-trailing-slash
plant entry-slash-file-repair 's#in ROOT_ONLY) no_slash=#in "") no_slash=#'                          malformed-file-trailing-slash malformed-all-reported
plant entry-slash-dir-repair  's#in ROOT_ONLY) no_slash=#in ROOT_ONLY*) no_slash=#'                  malformed-dir-trailing-slash malformed-all-reported
plant entry-empty-component   's#in \*//\*) bad_entry#in "") bad_entry#'                             malformed-file-empty-component
plant entry-dot               's#in \*/\./\*|\*/\.\./\*) bad_entry#in */../*) bad_entry#'            malformed-dir-dot-slash malformed-file-dot-slash malformed-file-middle-dot malformed-dir-ends-in-dot malformed-dir-only-a-dot
plant entry-dotdot            's#in \*/\./\*|\*/\.\./\*) bad_entry#in */./*) bad_entry#'             malformed-file-leading-two-dots malformed-file-dotdot malformed-file-ends-in-two-dots malformed-file-only-two-dots
plant entry-dot-at-the-start  's#^    case "/\$entry/" in#    case "$entry/" in#'                    malformed-dir-dot-slash malformed-file-leading-two-dots malformed-dir-only-a-dot malformed-file-only-two-dots
plant entry-dot-at-the-end    's#^    case "/\$entry/" in#    case "/$entry" in#'                    malformed-dir-ends-in-dot malformed-file-ends-in-two-dots malformed-dir-only-a-dot malformed-file-only-two-dots
plant entry-glob-star         's#in \*\\\*\*|\*\\?\*|\*\\\[\*) bad_entry#in *\\?*|*\\[*) bad_entry#'  malformed-dir-glob-star
plant entry-glob-question     's#in \*\\\*\*|\*\\?\*|\*\\\[\*) bad_entry#in *\\**|*\\[*) bad_entry#'  malformed-file-glob-question
plant entry-glob-bracket      's#in \*\\\*\*|\*\\?\*|\*\\\[\*) bad_entry#in *\\**|*\\?*) bad_entry#'  malformed-dir-glob-bracket
plant entry-reads-files       's#^printf .* | malformed_entries ROOT_ONLY || malformed=1$#:#'        malformed-file-dot-slash
plant entry-reads-dirs        's#^printf .* | malformed_entries ROOT_ONLY_DIRS || malformed=1$#:#'   malformed-dir-trailing-slash
plant entry-refusal-exits     's#^if \[ "\$malformed" -ne 0 \]; then$#if false; then#'               malformed-dir-trailing-slash malformed-file-dot-slash
plant entry-every-defect      's#^  found=1$#  exit 1#'                                              malformed-all-reported
plant entry-both-lists        's#malformed_entries ROOT_ONLY || malformed=1$#malformed_entries ROOT_ONLY || exit 2#' malformed-all-reported
# The entries are refused BEFORE the repository is asked anything. Moving a block is not a one-line
# edit, so each plant makes the refusal wait on one of the repository checks instead, which is
# what the move would do: a gate with no git, or no work tree, then reports that and not the entry.
plant entry-first-before-git  's#^if \[ "\$malformed" -ne 0 \]; then$#if [ "$malformed" -ne 0 ] \&\& command -v git >/dev/null 2>\&1; then#' malformed-before-git
plant entry-first-before-repo 's#^if \[ "\$malformed" -ne 0 \]; then$#if [ "$malformed" -ne 0 ] \&\& git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>\&1; then#' malformed-before-work-tree malformed-before-git

# The refusals about the repository, the payload and the tracked list.
plant git-required            's#^command -v git >/dev/null 2>&1 || {$#true || {#'                   no-git
plant work-tree               's#^git -C "\$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 || {$#true || {#' not-a-work-tree
plant payload-dir             's#^\[ -d "\$SKILL_TEMPLATE" \] || {$#true || {#'                      payload-dir-absent
plant payload-is-a-directory  's#^\[ -d "\$SKILL_TEMPLATE" \] || {$#[ -e "$SKILL_TEMPLATE" ] || {#' payload-is-a-file
plant symlink                 's#^if \[ -n "\$symlinks" \]; then$#if false; then#'                   payload-symlink
plant symlink-names           's#sed "s|^\$SKILL_TEMPLATE/|  |" >&2$#sed "s|^|  |" >\&2#'            payload-symlink
plant ls-files-status         's#^if ! git -C \(.*\) > "\$tmp/tracked"; then$#if git -C \1 > "$tmp/tracked" \&\& false; then#' ls-files-fails
plant quote-path-off          's#-c core.quotePath=false ls-files#ls-files#'                         mirrored-space-nonascii-ok dir-space-nonascii-ok
plant tracked-only            's#core.quotePath=false ls-files >#core.quotePath=false ls-files --cached --others >#' untracked-ok
plant quoted-path             's#^if grep -q .^". "\$tmp/tracked"; then$#if false; then#'            quoted-path
plant quoted-path-names       's#^  grep .^". "\$tmp/tracked" | sed .*#  :#'                         quoted-path
plant nothing-tracked         's#^\[ -s "\$tmp/tracked" \] || {$#true || {#'                         nothing-tracked
plant payload-untracked       's#^\[ -s "\$tmp/payload" \] || {$#true || {#'                         payload-untracked
plant zero-compared           's#^if \[ "\$checked" -eq 0 \]; then$#if false; then#'                 zero-compared-backstop
plant compared-count          's#^  checked=\$((checked + 1))$#  :#'                                 baseline-ok

# Every read of a list of tracked paths keeps the line whole. `IFS=` is what does it: without it
# `read` trims a name that ends in a space. Five reads, each found by the line before it.
plant read-whole-tracked      '/^: > "\$tmp\/root_all"$/{n;s#^while IFS= read -r rel; do$#while read -r rel; do#;}' mirrored-trailing-space-ok orphan-with-trailing-space
plant read-whole-forward      '/^# --- payload -> root: /{n;s#^while IFS= read -r rel; do$#while read -r rel; do#;}' mirrored-trailing-space-ok
plant read-whole-reverse      '/^comm -23 "\$tmp\/root_listed" /{n;s#^while IFS= read -r rel; do$#while read -r rel; do#;}' orphan-with-trailing-space mirrored-trailing-space-ok
plant read-whole-dir-root     '/^  held=0$/{n;s#^  while IFS= read -r rel; do$#  while read -r rel; do#;}' dir-trailing-space-ok
plant read-whole-dir-payload  '/^  fi$/{n;s#^  while IFS= read -r rel; do$#  while read -r rel; do#;}' shipped-trailing-space

# The split of the tracked list into the payload side and the root side.
plant payload-prefix-slash    's#^    "\$PAYLOAD_PREFIX"/\*) printf#    "$PAYLOAD_PREFIX"*) printf#' payload-sibling-ok
plant skills-skipped          's#^    \.claude/skills/\*)    : ;;$#    "")    : ;;#'                 skill-files-ok
plant skills-skip-too-wide    's#^    \.claude/skills/\*)    : ;;$#    .claude/*)    : ;;#'          claude-rules-orphan

# The two exemption lists: staleness, the directory match on each side, and the shipped check.
plant stale-file              's#^  elif \[ ! -e "\$ROOT/\$rel" \]; then$#  elif false; then#'       stale-file
plant file-list-directory     's#^  if \[ -d "\$ROOT/\$rel" \]; then$#  if false; then#'             file-list-names-a-directory
plant list-sorted             's#"\$ROOT_ONLY" | sort > "\$tmp/root_only"$#"$ROOT_ONLY" | cat > "$tmp/root_only"#' list-unsorted-ok
# A blank ROOT_ONLY line names the repository root, which is a directory: skipped, or it would be
# reported as one named in the file list.
plant files-blank-line        '/| sort > "\$tmp\/root_only"$/{n;n;s#^  \[ -n "\$rel" \] || continue$#  :#;}' entry-blank-line-ok
plant dirs-blank-line         's#^  \[ -n "\$dir" \] || continue$#  :#'                              entry-blank-line-ok
plant stale-dir               's#^  if \[ "\$held" -eq 0 \]; then$#  if false; then#'                stale-dir-gone stale-dir-untracked stale-dir-after-held stale-dir-inside-skill
plant held-count              's#^        held=\$((held + 1))$#        :#'                           baseline-ok
plant held-reset-per-entry    's#^  held=0$#  : "${held:=0}"#'                                       stale-dir-after-held
plant held-counts-root-side   's#^  done < "\$tmp/root_all"$#  done < "$tmp/tracked"#'               stale-dir-inside-skill
plant dir-exempts             '/^  held=0$/,/^  done < "\$tmp\/root_all"$/s#"\$dir"/\*)#"")#'        baseline-ok
plant dir-slash-root          '/^  held=0$/,/^  done < "\$tmp\/root_all"$/s#"\$dir"/\*)#"$dir"*)#'   dir-sibling-orphans
plant dir-slash-payload       '/^  if \[ "\$held" -eq 0 \]; then$/,/^  done < "\$tmp\/payload"$/s#"\$dir"/\*)#"$dir"*)#' dir-sibling-mirrored-ok
plant shipped                 '/^  if \[ "\$held" -eq 0 \]; then$/,/^  done < "\$tmp\/payload"$/s#"\$dir"/\*)#"")#' shipped-identical dir-names-mirrored-tree
plant exempt-sorted           's#^sort -o "\$tmp/root_exempt" "\$tmp/root_exempt"$#:#'               dirs-unsorted-ok

# The forward walk, payload to root.
plant deleted                 's#^  if \[ ! -f "\$src" \]; then$#  if false; then#'                  deleted
plant missing                 's#^  elif \[ ! -f "\$dst" \]; then$#  elif false; then#'              missing
plant differs                 's#^  elif ! cmp -s "\$src" "\$dst"; then$#  elif false; then#'        differs
# Each walk asks for a FILE. Asking only whether the path exists lets a directory of the same
# name stand in for one.
plant deleted-wants-a-file    's#^  if \[ ! -f "\$src" \]; then$#  if [ ! -e "$src" ]; then#'        payload-file-became-a-directory
plant missing-wants-a-file    's#^  elif \[ ! -f "\$dst" \]; then$#  elif [ ! -e "$dst" ]; then#'    root-is-a-directory
plant mode-payload-exec       's#{ \[ -x "\$src" \] && \[ ! -x "\$dst" \]; } ||#{ false; } ||#'      mode-payload-exec
plant mode-root-exec          's#|| { \[ ! -x "\$src" \] && \[ -x "\$dst" \]; }; then#|| { false; }; then#' mode-root-exec
# Each half of the MODE condition is itself two tests, and losing either turns the half into a
# false positive: on a pair that is executable on both sides, or on neither. The baseline holds one
# pair of each kind.
plant mode-half-1-payload-bit 's#{ \[ -x "\$src" \] && \[ ! -x "\$dst" \]; } ||#{ [ ! -x "$dst" ]; } ||#' baseline-ok
plant mode-half-1-root-bit    's#{ \[ -x "\$src" \] && \[ ! -x "\$dst" \]; } ||#{ [ -x "$src" ]; } ||#' baseline-ok
plant mode-half-2-payload-bit 's#|| { \[ ! -x "\$src" \] && \[ -x "\$dst" \]; }; then#|| { [ -x "$dst" ]; }; then#' baseline-ok
plant mode-half-2-root-bit    's#|| { \[ ! -x "\$src" \] && \[ -x "\$dst" \]; }; then#|| { [ ! -x "$src" ]; }; then#' baseline-ok

# The reverse walk, root to payload: each subtraction, then the orphan test.
plant orphan-minus-files      's#^comm -23 "\$tmp/root_all" "\$tmp/root_only" > "\$tmp/root_listed"$#cp "$tmp/root_all" "$tmp/root_listed"#' baseline-ok
plant orphan-minus-dirs       's#^comm -23 "\$tmp/root_listed" "\$tmp/root_exempt" > "\$tmp/root_mirrored"$#cp "$tmp/root_listed" "$tmp/root_mirrored"#' baseline-ok
plant orphan                  's#^  if \[ ! -f "\$SKILL_TEMPLATE/\$rel" \]; then$#  if false; then#' root-orphan
plant orphan-wants-a-file     's#^  if \[ ! -f "\$SKILL_TEMPLATE/\$rel" \]; then$#  if [ ! -e "$SKILL_TEMPLATE/$rel" ]; then#' payload-directory-root-file payload-file-became-a-directory

# Every finding must COUNT as well as print: one that printed without counting would end in the
# success line and exit 0. The edit lands on the line after the finding's own.
plant counts-stale-file       '/^    echo "STALE EXEMPTION  \$rel — listed as root-only but /{n;s#drift=\$((drift + 1))#:#;}' stale-file
plant counts-file-list-dir    '/^    echo "STALE EXEMPTION  \$rel — listed as a root-only file but /{n;s#drift=\$((drift + 1))#:#;}' file-list-names-a-directory
plant counts-stale-dir        '/^    echo "STALE EXEMPTION  \$dir/{n;s#drift=\$((drift + 1))#:#;}'   stale-dir-gone
plant counts-shipped          '/^        echo "SHIPPED EXEMPTION  /{n;s#drift=\$((drift + 1))#:#;}'  shipped-identical
plant counts-deleted          '/^    echo "DELETED  /{n;s#drift=\$((drift + 1))#:#;}'                deleted
plant counts-missing          '/^    echo "MISSING  /{n;s#drift=\$((drift + 1))#:#;}'                missing
plant counts-differs          '/^    echo "DIFFERS  /{n;s#drift=\$((drift + 1))#:#;}'                differs
plant counts-mode             '/^    echo "MODE     /{n;s#drift=\$((drift + 1))#:#;}'                mode-payload-exec
plant counts-orphan           '/^    echo "ORPHAN   /{n;s#drift=\$((drift + 1))#:#;}'                root-orphan

# The verdict, and the gate's scratch.
plant verdict-branch          's#^if \[ "\$drift" -gt 0 \]; then$#if false; then#'                   missing root-orphan
plant verdict-exit            's#^  exit 1$#  exit 0#'                                               differs stale-file
plant scratch-removed         's#^trap .rm -rf "\$tmp". EXIT$#: scratch left behind#'                baseline-ok missing nothing-tracked

echo "----"
echo "check-mirror-test sweep: $splant plant(s) broke their cases, $sfail failed."
[ "$sfail" -eq 0 ] || finish 1
