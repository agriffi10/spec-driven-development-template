#!/bin/sh
# hooks-test.sh — the fixture corpus for scripts/hooks/pre-push-gate and the pre-push wrapper, and
# its mutation sweep.
#
# Why this exists. The gate is a GATE: few checks, each of which goes quiet invisibly. Running it
# against a healthy push proves the push is healthy and proves nothing about whether any check
# still fires, and half of a gate's regressions are false positives, which a corpus of failures
# alone cannot see. So every check has a case that trips it and the silence cases that say whom it
# must leave alone, and every case asserts the REFUSAL TEXT rather than only the exit status: the
# three refusals all exit 1, and a push refused for the wrong reason gets "fixed" in the wrong place.
#
# The cases drive REAL pushes to REAL bare repositories through a real hook, because the gate's
# contract is git's standard-input format and the wrapper's, and a test that hand-fed both would
# keep passing after either broke. The few cases that run the gate directly say why where they do.
# A case is one `if run <name>` block that prints exactly one result line, so the case floor below
# counts cases and the sweep can ask whether the case it names went red.
#
# SAFETY: every case builds its own throwaway repositories under $TMPDIR; nothing runs in the
# repository this script lives in. The run isolates itself by construction: HOME is an empty
# directory in its scratch, the system and global git configuration are not read, the overrides
# and git's own location variables are unset, and GIT_CEILING_DIRECTORIES stops repository
# discovery at the scratch root, so a command run in a plain directory of the scratch can never
# find a repository above it. An unfiltered run also checks that the invoking checkout's hooks
# directory and `git status --porcelain` are what they were, and that the scratch HOME is empty.
#
# Every case gives the gate an EMPTY TMPDIR of its own and fails if anything is left in it, so the
# rule that the gate cleans up holds on every path the corpus reaches.
#
# THE MUTATION SWEEP. After the cases pass, each PLANT below breaks one check in a copy of the
# script under test, a single-line edit that must land exactly once, and re-runs the cases that
# check owns. A plant counts as broken only when one of the cases it names reports FAIL in the
# sub-run; a sub-run that ends without reporting on that case fails the run, because that is how a
# sweep goes vacuous. The guard probes after the sweep prove each of those refusals fires.
#
# Usage: sh scripts/hooks-test.sh [case-name-substring]
#   HOOKS_TEST_SRC=<dir>     take hooks/ and pr-queue/ from <dir>, not scripts/ (the sweep uses it)
#   HOOKS_TEST_NO_SWEEP=1    run the cases only
#   HOOKS_TEST_FLOOR=1       hold a filtered run to the case floor too (the floor's own test uses it)
# POSIX sh. Needs git; needs no network, no gh and no GitHub. Run it when the gate, the wrapper or
# an installer changes, as scripts/pr-queue-test.sh is run.

set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SELF="$ROOT/scripts/$(basename "$0")"
SRC="${HOOKS_TEST_SRC:-$ROOT/scripts}"
FILTER="${1:-}"
WORK="${TMPDIR:-/tmp}/hooks-test.$$"
# A signal EXITS, and the EXIT trap then cleans up: a handler that only cleaned up let the shell
# resume after it with its scratch gone. HUP and PIPE are trapped too, because dash runs no EXIT
# trap when a signal kills it. `scripts/signal-test.sh` (template repo only) holds every script to this.
trap 'rm -rf "$WORK"' EXIT
trap 'exit 1' HUP INT PIPE TERM

# Parse the scripts before exercising them. A syntax error partway through a shell script can end a
# run with status 0: the gate never reaches its checks and every push sails through, which from the
# outside is indistinguishable from a clean corpus.
if ! sh -n "$SRC/hooks/pre-push-gate"; then
  echo "FAIL  scripts/hooks/pre-push-gate does not parse — a syntax error can exit 0 and look green."
  exit 1
fi

# --- isolation ----------------------------------------------------------------------------------
# The invoking checkout's hooks directory is located BEFORE the global configuration is shut out,
# because a global core.hooksPath is where git would really look; it and `git status --porcelain`
# are then recorded under the isolated environment, the same one the closing check reads them in.
SNAP_HOOKS=""
if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  SNAP_HOOKS="$(cd "$ROOT" && git rev-parse --git-path hooks)"
  case "$SNAP_HOOKS" in /*) ;; *) SNAP_HOOKS="$ROOT/$SNAP_HOOKS" ;; esac
fi
mkdir -p "$WORK/home"
WORK="$(cd "$WORK" && pwd -P)"
export HOME="$WORK/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_CEILING_DIRECTORIES="$WORK"
export GIT_AUTHOR_NAME=Tester GIT_AUTHOR_EMAIL=t@example.com
export GIT_COMMITTER_NAME=Tester GIT_COMMITTER_EMAIL=t@example.com
unset DOCS_LINT_BYPASS PR_QUEUE_BYPASS PR_QUEUE_DIR GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
snapshot() {
  if [ -d "$SNAP_HOOKS" ]; then ( cd "$SNAP_HOOKS" && find . -type f -exec cksum {} \; | sort ); fi
  git -C "$ROOT" status --porcelain
}
[ -z "$SNAP_HOOKS" ] || snapshot > "$WORK/snapshot.before"

ZERO=0000000000000000000000000000000000000000
NL='
'
pass=0; fail=0; out=""; rc=0

# --- fixture builders ---------------------------------------------------------------------------

g() { git -C "$D/repo" "$@"; }

# new_repo — in the case's directory $D: a bare origin.git and a repo on `main` whose base commit
# carries the std stub linter and the gate copied from $SRC, pushed before any hook is in place.
new_repo() {
  git init -q --bare "$D/origin.git"
  git init -q -b main "$D/repo"
  g remote add origin "$D/origin.git"
  mkdir -p "$D/repo/scripts/hooks"
  cp "$SRC/hooks/pre-push-gate" "$D/repo/scripts/hooks/pre-push-gate"
  stub std
  g add -A; g commit -qm base
  g push -q origin main
}

# place_hook — the hooks directory's pre-push. Until the installer exists, a one-line hook that
# runs the gate of the worktree a push is made from.
place_hook() {
  printf '#!/bin/sh\nexec sh "$(git rev-parse --show-toplevel)/scripts/hooks/pre-push-gate" "$@"\n' > "$D/repo/.git/hooks/pre-push"
  chmod +x "$D/repo/.git/hooks/pre-push"
}

# stub <mode> [arg] — scripts/docs-lint.sh in the case's repo, standing in for the real linter.
#   std            fails, printing "FAIL  <path> is present", for every file named bad-*
#   record <file>  std, and appends a line to <file> (an absolute path outside the tree) per run
#   marker <text>  prints <text> and exits 1
#   exit2          prints a line and exits 2, the linter's "could not run"
#   wait           sleeps two seconds and exits 0
#   cksum <path>   prints "stub: cksum <cksum of path>" and exits 1
#   size <path>    prints "stub: <path> is <n> bytes" and exits 1
stub() {
  f="$D/repo/scripts/docs-lint.sh"
  case "$1" in
    std|record)
      {
        printf '#!/bin/sh\n# A stand-in docs-lint for scripts/hooks-test.sh: fails on every file named bad-*.\n'
        [ "$1" = std ] || printf "echo run >> '%s'\n" "$2"
        printf '%s\n' 'st=0' \
          "for p in \$(find . -name .git -prune -o -type f -name 'bad-*' -print | sort); do" \
          '  echo "FAIL  ${p#./} is present"; st=1' \
          'done' \
          'exit $st'
      } > "$f" ;;
    marker) printf '#!/bin/sh\necho "%s"\nexit 1\n' "$2" > "$f" ;;
    exit2)  printf '#!/bin/sh\necho "stub: could not run here"\nexit 2\n' > "$f" ;;
    wait)   printf '#!/bin/sh\nsleep 2\nexit 0\n' > "$f" ;;
    cksum)  printf '#!/bin/sh\necho "stub: cksum $(cksum < %s)"\nexit 1\n' "$2" > "$f" ;;
    size)   printf '#!/bin/sh\necho "stub: %s is $(wc -c < %s | tr -d " ") bytes"\nexit 1\n' "$2" "$2" > "$f" ;;
  esac
}

# commit_bad [name] — a failing commit: adds bad-<name>.md, which the std stub refuses.
commit_bad()  { echo bad  > "$D/repo/bad-${1:-x}.md";  g add -A; g commit -qm "bad ${1:-x}"; }
# commit_good [name] — a passing commit that changes something, so there is a ref to push.
commit_good() { echo good > "$D/repo/good-${1:-x}.md"; g add -A; g commit -qm "good ${1:-x}"; }

# try_push <dir> <push args...> — push from <dir> through the hook, quietly, with the case's own
# TMPDIR ($PT, normally the case's empty tmp/), capturing output and status.
try_push() {
  pdir="$1"; shift
  set +e
  out="$(cd "$pdir" && env TMPDIR="$PT" git push -q "$@" 2>&1)"; rc=$?
  set -e
}
# try_push_env <dir> <VAR=value> <push args...> — the same with one more variable set.
try_push_env() {
  pdir="$1"; passign="$2"; shift 2
  set +e
  out="$(cd "$pdir" && env TMPDIR="$PT" "$passign" git push -q "$@" 2>&1)"; rc=$?
  set -e
}

# run_gate <stdin file> [VAR=value ...] — the gate run directly in the case's repo, standard output
# and standard error captured apart ($gout, $gerr) and together ($out).
run_gate() {
  rin="$1"; shift
  set +e
  ( cd "$D/repo" && env TMPDIR="$PT" "$@" sh "$SRC/hooks/pre-push-gate" origin "$D/origin.git" ) \
    < "$rin" > "$D/gate.out" 2> "$D/gate.err"; rc=$?
  set -e
  gout="$(cat "$D/gate.out")"; gerr="$(cat "$D/gate.err")"; out="$gout$gerr"
}

# ref_line <sha> [branch] — one line of a pre-push hook's standard input.
ref_line() { printf 'refs/heads/%s %s refs/heads/%s %s\n' "${2:-main}" "$1" "${2:-main}" "$ZERO"; }

# The probe scripts/signal-test.sh uses, word for word: 0 when this shell cannot trap the signal.
ignored_on_entry() {
  sh -c "trap 'exit 3' $1; kill -$1 \$\$; exit 0" && probe=0 || probe=$?
  [ "$probe" -ne 3 ]
}

# --- assertions -----------------------------------------------------------------------------------
# begin <name> starts a case in $WORK/<name> with an empty tmp/ for the gate; each assertion records
# the first reason it failed; finish prints the case's one result line.

begin() {
  cname="$1"; ok=1; why=""; cnote=""; out=""; rc=0
  D="$WORK/$1"; rm -rf "$D"; mkdir -p "$D/tmp"; CT="$D/tmp"; PT="$CT"
}
note_fail() { [ "$ok" = 0 ] || why="$1"; ok=0; }
has()     { case "$out" in *"$1"*) ;; *) note_fail "output lacked: $1" ;; esac; }
lacks()   { case "$out" in *"$1"*) note_fail "output carried: $1" ;; esac; }
exit_is() { [ "$rc" = "$1" ] || note_fail "exit $rc, wanted $1"; }
refused() { [ "$rc" -ne 0 ] || note_fail "exit 0, wanted a refusal"; }
silent()  { exit_is 0; [ -z "$out" ] || note_fail "expected no output at all"; }
# The names on the lines that begin "  Refused ref(s):" or "  Unchecked ref(s):", one per line.
ref_names() {
  printf '%s\n' "$out" |
    sed -n -e 's/^  Refused ref(s): \(.*\) at [0-9a-f]*$/\1/p' -e 's/^  Unchecked ref(s): \(.*\) at [0-9a-f]*$/\1/p' |
    awk '{ n = split($0, a, ", "); for (i = 1; i <= n; i++) print a[i] }'
}
ref_line_has()   { ref_names | grep -qxF "$1" || note_fail "no ref(s) line names $1"; }
ref_line_lacks() { ! ref_names | grep -qxF "$1" || note_fail "a ref(s) line names $1"; }
# reached <branch> — the remote's branch is the local branch's commit; not_reached, that it is not.
remote_sha() { git -C "$D/origin.git" rev-parse -q --verify "refs/heads/$1" 2>/dev/null || true; }
reached()     { [ "$(remote_sha "$1")" = "$(g rev-parse "$1")" ] || note_fail "$1 did not reach the remote"; }
not_reached() { [ "$(remote_sha "$1")" != "$(g rev-parse "$1")" ] || note_fail "$1 reached the remote"; }
tmp_empty()   { [ -z "$(ls -A "$CT")" ] || note_fail "${1:-}TMPDIR holds: $(ls -A "$CT" | head -3 | tr '\n' ' ')"; }
finish() {
  left="$(ls -A "$CT" 2>/dev/null || true)"
  [ -z "$left" ] || note_fail "left scratch behind in the case's TMPDIR: $(printf '%s\n' "$left" | head -3 | tr '\n' ' ')"
  if [ "$ok" = 1 ]; then pass=$((pass + 1)); echo "ok    $cname${cnote:+ ($cnote)}"
  else fail=$((fail + 1)); echo "FAIL  $cname: $why"; printf '%s\n' "$out" | sed 's/^/        /' | head -8; fi
}

run() { case "$1" in *"$FILTER"*) return 0 ;; *) return 1 ;; esac; }

REFUSED='PUSH REFUSED — docs-lint failed on the commit being pushed.'
EXIT2='PUSH REFUSED — docs-lint could not run on the commit being pushed (it exited 2).'
UNEXPORTED='PUSH REFUSED — the commit being pushed could not be exported for linting.'
OVERRIDE='Emergency override: DOCS_LINT_BYPASS=1 git push ...'
BYPASSED='pre-push: DOCS_LINT_BYPASS=1 — docs-lint check skipped'

# --- the gate: FR-001 -----------------------------------------------------------------------------

# A failing commit is refused, nothing reaches the remote, and the refusal says everything a reader
# needs: which commit, which branch, what the linter said, and the way out.
if run gate-failing-commit; then
  begin gate-failing-commit; new_repo; place_hook
  commit_bad; short="$(g rev-parse --short HEAD)"
  try_push "$D/repo" origin main
  refused; not_reached main
  has "$REFUSED"; has "  Refused ref(s): main at $short"; has "FAIL  bad-x.md is present"; has "$OVERRIDE"
  finish
fi

# The false-positive half: a passing commit goes through, and the gate prints nothing at all.
if run gate-passing-silent; then
  begin gate-passing-silent; new_repo; place_hook
  commit_good
  try_push "$D/repo" origin main
  silent; reached main
  finish
fi

# The working tree is not what is judged: a dirty tree that fails the linter does not refuse a
# clean commit. The precondition is asserted first, with the linter's own text, or the case could
# pass because the tree was never dirty.
if run gate-dirty-tree-clean-commit; then
  begin gate-dirty-tree-clean-commit; new_repo; place_hook
  echo note > "$D/repo/note.md"; g add -A; g commit -qm note
  echo edited >> "$D/repo/note.md"; echo bad > "$D/repo/bad-untracked.md"
  set +e; out="$(cd "$D/repo" && sh scripts/docs-lint.sh 2>&1)"; rc=$?; set -e
  exit_is 1; has "FAIL  bad-untracked.md is present"
  try_push "$D/repo" origin main
  silent; reached main
  finish
fi

# Its mirror: a fix that is in the working tree but not committed does not count.
if run gate-clean-tree-failing-commit; then
  begin gate-clean-tree-failing-commit; new_repo; place_hook
  commit_bad; rm "$D/repo/bad-x.md"
  set +e; out="$(cd "$D/repo" && sh scripts/docs-lint.sh 2>&1)"; rc=$?; set -e
  exit_is 0
  try_push "$D/repo" origin main
  refused; has "$REFUSED"; has "FAIL  bad-x.md is present"
  finish
fi

# The commit judged is the one being pushed, not HEAD: without this case, linting HEAD passes every
# other case, because every other case pushes the branch it stands on.
if run gate-branch-not-checked-out; then
  begin gate-branch-not-checked-out; new_repo; place_hook
  g checkout -q -b other-branch; commit_bad; g checkout -q main; commit_good
  try_push "$D/repo" origin other-branch
  refused; has "$REFUSED"; has "  Refused ref(s): other-branch at $(g rev-parse --short other-branch)"
  finish
fi

# The linter that runs is the pushed commit's own, not the working tree's copy.
if run gate-commits-own-linter; then
  begin gate-commits-own-linter; new_repo; place_hook
  stub marker "MARKER: the commit's own linter ran"; g add -A; g commit -qm "a linter that refuses"
  printf '#!/bin/sh\nexit 0\n' > "$D/repo/scripts/docs-lint.sh"
  try_push "$D/repo" origin main
  refused; has "$REFUSED"; has "MARKER: the commit's own linter ran"
  finish
fi

# Every tracked file, as git checks it out: a path marked export-ignore is still there, so a failing
# file cannot hide behind the attribute (`git archive` would drop it and pass the commit).
if run gate-export-ignore; then
  begin gate-export-ignore; new_repo; place_hook
  printf 'bad-hidden.md export-ignore\n' > "$D/repo/.gitattributes"; commit_bad hidden
  try_push "$D/repo" origin main
  refused; has "$REFUSED"; has "FAIL  bad-hidden.md is present"
  finish
fi

# ... and a path marked export-subst is not rewritten: the stub's checksum of it is the checksum a
# fresh checkout of the commit has.
if run gate-export-subst; then
  begin gate-export-subst; new_repo; place_hook
  printf 'stamp.txt export-subst\n' > "$D/repo/.gitattributes"
  printf 'commit $Format:%%H$ here\n' > "$D/repo/stamp.txt"
  stub cksum stamp.txt; g add -A; g commit -qm "a stamped file"
  git clone -q "$D/repo" "$D/fresh"; want="$(cksum < "$D/fresh/stamp.txt")"
  try_push "$D/repo" origin main
  refused; has "stub: cksum $want"
  finish
fi

# The attributes that shape the exported bytes are the commit's own: an uncommitted .gitattributes
# line in the pushing worktree must not reach the export. Asserted in force there first.
if run gate-attrs-from-commit; then
  begin gate-attrs-from-commit; new_repo; place_hook
  printf 'a\nb\n' > "$D/repo/two-lines.txt"; stub size two-lines.txt; g add -A; g commit -qm sized
  printf 'two-lines.txt eol=crlf\n' > "$D/repo/.gitattributes"
  out="$(g check-attr eol -- two-lines.txt)"; has "eol: crlf"
  try_push "$D/repo" origin main
  refused; has "stub: two-lines.txt is 4 bytes"; lacks "is 6 bytes"
  finish
fi

# Every tracked file when the pushing repository has a sparse checkout. The preconditions: the file
# is absent from the working tree, still tracked, and the gate is still there to run.
if run gate-sparse-complete; then
  begin gate-sparse-complete; new_repo; place_hook
  mkdir -p "$D/repo/keep" "$D/repo/drop"; echo k > "$D/repo/keep/k"
  echo bad > "$D/repo/drop/bad-sparse.md"; g add -A; g commit -qm "fails on a file outside the sparse set"
  g sparse-checkout set scripts keep >/dev/null 2>&1
  [ ! -e "$D/repo/drop/bad-sparse.md" ] || note_fail "precondition: the file is in the working tree"
  [ -n "$(g ls-files drop/bad-sparse.md)" ] || note_fail "precondition: git ls-files does not list the file"
  [ -f "$D/repo/scripts/hooks/pre-push-gate" ] || note_fail "precondition: the gate is not in the tree"
  try_push "$D/repo" origin main
  refused; has "$REFUSED"; has "FAIL  drop/bad-sparse.md is present"
  finish
fi

# One distinct commit is linted once however many refs carry it, in one block naming them all.
if run gate-two-refs-one-commit; then
  begin gate-two-refs-one-commit; new_repo; place_hook
  stub record "$D/runs"; commit_bad; g branch twin
  try_push "$D/repo" origin main twin
  refused; ref_line_has main; ref_line_has twin
  [ "$(printf '%s\n' "$out" | grep -c 'PUSH REFUSED' || true)" = 1 ] || note_fail "not exactly one refusal block"
  [ "$(wc -l 2>/dev/null < "$D/runs" | tr -d ' ')" = 1 ] || note_fail "the linter did not run exactly once"
  finish
fi

# Two commits, one failing: only the failing branch is named.
if run gate-two-commits-one-failing; then
  begin gate-two-commits-one-failing; new_repo; place_hook
  g checkout -q -b good-b; commit_good; g checkout -q main
  g checkout -q -b bad-b; commit_bad
  try_push "$D/repo" origin good-b bad-b
  refused; has "$REFUSED"; ref_line_has bad-b; ref_line_lacks good-b
  finish
fi

# The gate leaves nothing in TMPDIR, after an allowed push and after a refused one.
if run gate-tmpdir-empty; then
  begin gate-tmpdir-empty; new_repo; place_hook
  commit_good; try_push "$D/repo" origin main; silent; tmp_empty "after the allowed push: "
  commit_bad;  try_push "$D/repo" origin main; refused; has "$REFUSED"; tmp_empty "after the refused push: "
  finish
fi

# A signal exits 1 and leaves no scratch. The gate runs in the FOREGROUND, because a shell started
# with & inherits INT as ignored and could not trap it; a background sender signals it during the
# stub's wait. The stub exits 0, so the 1 can only come from the signal line: a handler that only
# cleaned up would go on to exit 0, and a gate with no signal line dies above 128 or exits 0. Run
# directly, because git is what a push would signal, not the gate.
if run gate-signals; then
  begin gate-signals; new_repo
  stub wait; g add -A; g commit -qm waits
  ref_line "$(g rev-parse HEAD)" > "$D/refs"
  skipped=""; checked=0
  for sig in HUP INT PIPE TERM; do
    if ignored_on_entry "$sig"; then skipped="$skipped $sig"; continue; fi
    checked=$((checked + 1)); rm -f "$D/pid"
    ( sleep 1; kill -"$sig" "$(cat "$D/pid")" ) &
    ( cd "$D/repo" && TMPDIR="$CT" sh -c 'echo $$ > "$1"; exec sh "$2" origin url < "$3"' \
        gate "$D/pid" "$SRC/hooks/pre-push-gate" "$D/refs" ) > /dev/null 2>&1 && grc=0 || grc=$?
    wait || true
    [ "$grc" = 1 ] || note_fail "$sig: exit $grc, wanted 1"
    tmp_empty "$sig: "
  done
  [ "$checked" -gt 0 ] || note_fail "every signal was skipped as ignored on entry — nothing was checked"
  [ -z "$skipped" ] || cnote="SKIPPED, ignored on entry:$skipped"
  finish
fi

# A gate run changes nothing in the repository: not the status, not a branch or tag, not the
# worktrees, after an allowed push and after a refused one.
if run gate-changes-nothing; then
  begin gate-changes-nothing; new_repo; place_hook
  g worktree add -q "$D/linked" -b side
  echo scratch > "$D/repo/untracked.txt"; echo edit >> "$D/repo/scripts/docs-lint.sh"
  state() { g status --porcelain; g for-each-ref refs/heads refs/tags; g worktree list; }
  commit_good; state > "$D/s1"; try_push "$D/repo" origin main; silent; state > "$D/s2"
  cmp -s "$D/s1" "$D/s2" || note_fail "the allowed push changed the repository"
  commit_bad;  state > "$D/s3"; try_push "$D/repo" origin main; refused; has "$REFUSED"; state > "$D/s4"
  cmp -s "$D/s3" "$D/s4" || note_fail "the refused push changed the repository"
  finish
fi

# The gate itself calls no git subcommand whose job is to contact a remote. Run directly, with a
# recording git first on PATH: git puts its own directory first on a hook's PATH, so a shim would
# see nothing the gate does through a push. The subcommand is the first word not starting with -.
if run gate-no-remote-subcommand; then
  begin gate-no-remote-subcommand; new_repo
  mkdir -p "$D/bin"; real_git="$(command -v git)"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s"\nexec "%s" "$@"\n' "$D/git.log" "$real_git" > "$D/bin/git"
  chmod +x "$D/bin/git"
  commit_good; ref_line "$(g rev-parse HEAD)" > "$D/refs.pass"
  commit_bad;  ref_line "$(g rev-parse HEAD)" > "$D/refs.fail"
  for which in pass fail; do
    : > "$D/git.log"
    run_gate "$D/refs.$which" PATH="$D/bin:$PATH"
    [ "$which" = pass ] && exit_is 0 || exit_is 1
    [ -s "$D/git.log" ] || note_fail "the $which run recorded no git call"
    subs="$(awk '{ for (i = 1; i <= NF; i++) if ($i !~ /^-/) { print $i; break } }' "$D/git.log")"
    for s in fetch pull push ls-remote remote clone; do
      if printf '%s\n' "$subs" | grep -qx "$s"; then note_fail "the $which run called git $s"; fi
    done
  done
  finish
fi

# The SHIPPED linter runs correctly in the exported tree, over the smallest conformant tree it
# checks anything in: silent when it passes, its own FAIL line once a stub sits at docs/process.md.
if run gate-shipped-linter; then
  begin gate-shipped-linter; new_repo; place_hook
  cp "$ROOT/scripts/docs-lint.sh" "$ROOT/scripts/frontmatter.awk" "$ROOT/scripts/gen-index.sh" "$D/repo/scripts/"
  mkdir -p "$D/repo/docs/process" "$D/repo/docs/decisions/area-a"
  printf '%s\n' '# P' '' 'Loaded every session.' '' '@docs/process/INDEX.md' '@docs/process/session-rhythm.md' '' \
    '- `@docs/decisions/index.yaml` — register' '' '## Key Decisions' '' 'Intro prose.' '' \
    '| Area | Directory |' '|---|---|' '| Area A | `docs/decisions/area-a/` |' '' '## Out of Scope' '' 'nothing' > "$D/repo/CLAUDE.md"
  printf '%s\n' '# Router' '' '## Loaded every session' '' '| File | Carries |' '|---|---|' \
    '| `CLAUDE.md` | x |' '| `docs/process/INDEX.md` | x |' '| `docs/process/session-rhythm.md` | x |' '' \
    '## One file per part' '' '| File | What it holds | When to pull it |' '|---|---|---|' \
    '| `docs/process/authoring-a-spec.md` | x | y |' > "$D/repo/docs/process/INDEX.md"
  printf '# Rhythm\n\ntext\n' > "$D/repo/docs/process/session-rhythm.md"
  printf '# Authoring\n\ntext\n' > "$D/repo/docs/process/authoring-a-spec.md"
  printf -- '---\ntype: Decision Area\ntitle: Area A\ngoverns: []\n---\n\nintro\n' > "$D/repo/docs/decisions/area-a/area-a.md"
  printf -- '---\ntype: Decision\ntitle: Label\ndescription: a fence.\n---\n\ntext\n\n## History\n\n### 2026-01-01\n\n- **Settled.**\n' > "$D/repo/docs/decisions/area-a/label.md"
  mkdir -p "$D/gen-tmp"; ( cd "$D/repo" && TMPDIR="$D/gen-tmp" sh scripts/gen-index.sh > /dev/null 2>&1 ) || note_fail "gen-index failed on the fixture"
  g add -A; g commit -qm "the smallest conformant tree"
  try_push "$D/repo" origin main
  silent; reached main
  printf '# Process\n\nMoved.\n' > "$D/repo/docs/process.md"; g add -A; g commit -qm "a stub at the old path"
  try_push "$D/repo" origin main
  refused; has "$REFUSED"; has "FAIL  docs/process.md exists beside docs/process/"
  finish
fi

# --- the gate: FR-002, what it leaves alone and how it refuses when it could not tell -----------

# A tag is not inspected; the same commit pushed to a branch is refused, which is what shows the
# silence is the tag exemption and not a gate that did not run.
if run gate-tag-exempt; then
  begin gate-tag-exempt; new_repo; place_hook
  commit_bad; g tag v1
  try_push "$D/repo" origin v1; silent
  try_push "$D/repo" origin main; refused; has "$REFUSED"
  finish
fi

# A deletion has no commit to lint.
if run gate-delete-exempt; then
  begin gate-delete-exempt; new_repo; place_hook
  g branch doomed; try_push "$D/repo" origin doomed; silent
  try_push "$D/repo" origin --delete doomed
  silent; [ -z "$(remote_sha doomed)" ] || note_fail "the remote branch was not deleted"
  finish
fi

# A commit with no linter belongs to a branch that predates the gate. With TMPDIR at a regular file
# it is still allowed, so nothing was exported for it (gate-export-refused uses the same TMPDIR).
if run gate-no-linter-exempt; then
  begin gate-no-linter-exempt; new_repo; place_hook
  g checkout -q -b nolint-a; g rm -q scripts/docs-lint.sh; commit_bad; g branch nolint-b
  try_push "$D/repo" origin nolint-a; silent; reached nolint-a
  : > "$D/a-file"; PT="$D/a-file"
  try_push "$D/repo" origin nolint-b; silent; reached nolint-b
  finish
fi

# No ref at all, and the one blank line the wrapper hands on for an up-to-date push.
if run gate-empty-stdin; then
  begin gate-empty-stdin; new_repo
  : > "$D/none"; run_gate "$D/none"; silent
  echo > "$D/blank"; run_gate "$D/blank"; silent
  finish
fi

# An object the repository does not have is evidence, not an exemption. Run directly, because git
# will not push an object it does not have.
if run gate-unknown-object; then
  begin gate-unknown-object; new_repo
  ref_line 1234567890abcdef1234567890abcdef12345678 nowhere > "$D/refs"
  run_gate "$D/refs"
  exit_is 1; has "$UNEXPORTED"; has "  Unchecked ref(s): nowhere at 1234567"
  finish
fi

# An object that exists but is not a commit is refused the same way: "readable as a commit" is its
# own check, and this is the case only it decides.
if run gate-not-a-commit; then
  begin gate-not-a-commit; new_repo
  ref_line "$(g rev-parse HEAD:scripts/docs-lint.sh)" blobbed > "$D/refs"
  run_gate "$D/refs"
  exit_is 1; has "$UNEXPORTED"; ref_line_has blobbed
  finish
fi

# A tag and a failing branch together: the refusal names the branch and not the tag.
if run gate-tag-and-branch; then
  begin gate-tag-and-branch; new_repo; place_hook
  commit_bad; g tag v1
  try_push "$D/repo" origin v1 main
  refused; has "$REFUSED"; ref_line_has main; ref_line_lacks v1
  finish
fi

# The override: exactly one line from the gate, and no linter run.
if run gate-bypass-allows; then
  begin gate-bypass-allows; new_repo; place_hook
  stub record "$D/runs"; commit_bad
  try_push_env "$D/repo" DOCS_LINT_BYPASS=1 origin main
  exit_is 0; [ "$out" = "$BYPASSED" ] || note_fail "the output was not exactly the one override line"
  [ ! -s "$D/runs" ] || note_fail "a linter ran under the override"
  finish
fi

# Only the value 1 overrides.
if run gate-bypass-only-1; then
  begin gate-bypass-only-1; new_repo; place_hook
  commit_bad
  for v in 0 true ''; do
    try_push_env "$D/repo" "DOCS_LINT_BYPASS=$v" origin main
    [ "$rc" -ne 0 ] || note_fail "DOCS_LINT_BYPASS='$v' let the push through"
    has "$REFUSED"
  done
  finish
fi

# A linter that exits 2 could not run, and a check that could not run is never read as a pass.
if run gate-linter-exit-2; then
  begin gate-linter-exit-2; new_repo; place_hook
  stub exit2; g add -A; g commit -qm "a linter that cannot run"; short="$(g rev-parse --short HEAD)"
  try_push "$D/repo" origin main
  refused; has "$EXIT2"; has "  Unchecked ref(s): main at $short"; has "stub: could not run here"; has "$OVERRIDE"
  finish
fi

# A commit that cannot be exported is refused: TMPDIR at a regular file, under which no directory
# can be made. (`mktemp -d` would make one elsewhere and exit 0; the gate goes under TMPDIR by name.)
if run gate-export-refused; then
  begin gate-export-refused; new_repo; place_hook
  commit_bad; short="$(g rev-parse --short HEAD)"
  : > "$D/a-file"; PT="$D/a-file"
  try_push "$D/repo" origin main
  refused; has "$UNEXPORTED"; has "  Unchecked ref(s): main at $short"; has "$OVERRIDE"
  finish
fi

# The gate judges the commit, not where it is going: a remote that is not origin is no exemption.
if run gate-second-remote; then
  begin gate-second-remote; new_repo; place_hook
  git init -q --bare "$D/backup.git"; g remote add backup "$D/backup.git"
  commit_bad
  try_push "$D/repo" backup main
  refused; has "$REFUSED"
  finish
fi

# Every refusal exits 1 and writes only to standard error. Run directly, so the two streams are seen
# apart; one run per refusal.
if run gate-refusals-stderr; then
  begin gate-refusals-stderr; new_repo
  commit_bad; ref_line "$(g rev-parse HEAD)" > "$D/refs.failed"
  stub exit2; g add -A; g commit -qm exit2; ref_line "$(g rev-parse HEAD)" > "$D/refs.exit2"
  ref_line 1234567890abcdef1234567890abcdef12345678 > "$D/refs.unknown"
  for which in failed exit2 unknown; do
    run_gate "$D/refs.$which"
    exit_is 1
    [ -z "$gout" ] || note_fail "the $which refusal wrote to standard output"
    case "$gerr" in *"PUSH REFUSED"*) ;; *) note_fail "the $which refusal wrote no refusal to standard error" ;; esac
  done
  finish
fi

# A filter that matched no case is a misspelling, not a pass, and the sweep depends on this text.
if [ -n "$FILTER" ] && [ "$((pass + fail))" -eq 0 ]; then
  echo "hooks-test: the filter '$FILTER' matched no case. Nothing ran, so nothing passed."
  exit 2
fi

echo "----"
echo "hooks-test: $pass passed, $fail failed."
[ "$fail" -eq 0 ] || exit 1

# --- the closing self-checks of an unfiltered run -------------------------------------------------
if [ -z "$FILTER" ]; then
  if [ -n "$SNAP_HOOKS" ]; then
    snapshot > "$WORK/snapshot.after"
    if cmp -s "$WORK/snapshot.before" "$WORK/snapshot.after"; then echo "ok    self-check checkout-untouched"
    else echo "FAIL  self-check checkout-untouched: the invoking checkout's hooks or status changed"; exit 1; fi
  fi
  if [ -z "$(ls -A "$HOME")" ]; then echo "ok    self-check home-empty"
  else echo "FAIL  self-check home-empty: something was written under HOME: $(ls -A "$HOME" | head -3 | tr '\n' ' ')"; exit 1; fi
fi

# --- the mutation sweep ---------------------------------------------------------------------------
# Runs only after a clean unfiltered run. Each plant is one sed edit to one file in a copy of
# hooks/ and pr-queue/, and the cases that check owns.
[ -z "$FILTER" ] && [ -z "${HOOKS_TEST_NO_SWEEP:-}" ] || exit 0

splant=0; sfail=0
plant_fail() { sfail=$((sfail + 1)); echo "FAIL  plant $1: $2"; }

# judge_subrun <plant> <case> <sub-run status> <sub-run output> — 0 when the named case reported
# FAIL, 1 when it reported ok, and 2 (with a FAIL line) when the sub-run cannot be read as either.
judge_subrun() {
  if printf '%s\n' "$4" | grep -q 'matched no case'; then
    plant_fail "$1" "names a case that does not exist: $2"; return 2
  fi
  if printf '%s\n' "$4" | awk -v c="$2" '$1 == "FAIL" && ($2 == c || $2 == c ":") { f = 1 } END { exit !f }'; then
    return 0
  fi
  if [ "$3" -eq 0 ] && printf '%s\n' "$4" | awk -v c="$2" '$1 == "ok" && $2 == c { f = 1 } END { exit !f }'; then
    return 1
  fi
  plant_fail "$1" "the sub-run for $2 exited $3 without reporting on $2"; return 2
}

# plant <name> <kind> <file under SRC> <sed expression> <case>... — kind is `logic` for an edit to
# a script's own logic, parsed with sh -n.
plant() {
  pname="$1"; pkind="$2"; pfile="$3"; pexpr="$4"; shift 4
  M="$WORK/mut-$pname"; rm -rf "$M"; mkdir -p "$M"
  cp -R "$SRC/hooks" "$SRC/pr-queue" "$M/"
  sed "$pexpr" "$SRC/$pfile" > "$M/$pfile"
  changed=$(diff "$SRC/$pfile" "$M/$pfile" | grep -c '^>' || true)
  if [ "$changed" -ne 1 ]; then plant_fail "$pname" "the edit changed $changed line(s), wanted exactly 1"; return 0; fi
  # A mutant that does not parse fails the sub-run's parse guard, which would count as "the case
  # went red" without the check ever being exercised.
  if ! sh -n "$M/$pfile" 2>/dev/null; then plant_fail "$pname" "the mutant does not parse, so its cases would fail for the wrong reason"; return 0; fi
  broke=0
  for c in "$@"; do
    set +e
    sub="$(HOOKS_TEST_SRC="$M" HOOKS_TEST_NO_SWEEP=1 sh "$SELF" "$c" 2>&1)"; prc=$?
    set -e
    judge_subrun "$pname" "$c" "$prc" "$sub" && verdict=0 || verdict=$?
    case "$verdict" in
      0) broke=1 ;;
      2) return 0 ;;
    esac
  done
  if [ "$broke" = 1 ]; then splant=$((splant + 1)); echo "ok    plant $pname"
  else plant_fail "$pname" "every case it names still passes — nothing tests that check"; fi
  rm -rf "$M"
}

G=hooks/pre-push-gate
plant bypass            logic $G 's#if \[ "\${DOCS_LINT_BYPASS:-}" = "1" \]; then#if [ "${DOCS_LINT_BYPASS:-}" = "never" ]; then#' gate-bypass-allows
plant bypass-only-1     logic $G 's#"\${DOCS_LINT_BYPASS:-}" = "1"#"${DOCS_LINT_BYPASS:-}" != ""#'                gate-bypass-only-1
plant heads-filter      logic $G 's|\*) continue ;; esac$|*) branch="${rref#refs/tags/}" ;; esac|'                   gate-tag-exempt gate-tag-and-branch
plant delete-exempt     logic $G 's#\[ "\$lref" = "(delete)" \] && continue#:#'                                       gate-delete-exempt
plant no-linter         logic $G 's#git cat-file -e "\$sha:\$LINTER" 2>/dev/null || continue#:#'                     gate-no-linter-exempt
plant lint-exit-1       logic $G 's#^    0) ;;$#    0|1) ;;#'                                                          gate-failing-commit
plant lint-exit-other   logic $G 's#^    \*) refuse "docs-lint could not run#    never) refuse "docs-lint could not run#' gate-linter-exit-2
plant unreadable-commit logic $G 's#if ! err="\$(git cat-file -e "\$sha^{commit}" 2>&1)"; then#if false; then#'       gate-unknown-object gate-not-a-commit
plant unexported        logic $G 's#if \[ "\$export_rc" -ne 0 \]; then#if false; then#'                              gate-export-refused
plant lint-the-commit   logic $G 's#( cd "\$tree" && unset#( cd . \&\& unset#'                                       gate-dirty-tree-clean-commit gate-clean-tree-failing-commit
plant pushed-sha        logic $G 's#GIT_INDEX_FILE="\$3" git read-tree "\$1" &&#GIT_INDEX_FILE="$3" git read-tree HEAD \&\&#' gate-branch-not-checked-out
plant export-attrs      logic $G 's#GIT_INDEX_FILE="\$3" GIT_WORK_TREE="\$2" git checkout-index -a$#GIT_INDEX_FILE="$3" git checkout-index -a --prefix="$2/"#' gate-attrs-from-commit
plant export-sparse     logic $G 's#^  GIT_INDEX_FILE="\$3" git read-tree "\$1" &&$#  GIT_INDEX_FILE="$3" GIT_WORK_TREE="$2" git read-tree --reset -u "$1" \&\&#' gate-sparse-complete
plant lint-once         logic $G 's#case "\$NL\$shas" in \*"\$NL\$lsha\$NL"\*) ;;#case "$NL$shas" in never) ;;#'    gate-two-refs-one-commit
plant every-branch      logic $G 's#printf "%s%s", sep, \$2; sep = ", "#printf "%s", $2#'                            gate-two-refs-one-commit
plant final-exit        logic $G 's#^\[ "\$refused" -eq 0 \] || exit 1$#[ "$refused" -eq 0 ] || exit 0#'              gate-failing-commit
plant stderr-only       logic $G 's#^  } >&2$#  }#'                                                                    gate-refusals-stderr
plant exit-cleanup      logic $G "s#^trap '\\[ -z \"\\\$SCRATCH\" \\] || rm -rf \"\\\$SCRATCH\"' EXIT\$#trap ':' EXIT#" gate-tmpdir-empty
plant signal-line       logic $G "s#^trap 'exit 1' HUP INT PIPE TERM\$#trap ':' HUP INT PIPE TERM#"                     gate-signals
plant override-line     logic $G 's#^    printf .  Emergency override: DOCS_LINT_BYPASS=1 git push \.\.\.\\n\\n.$#    printf "\\n"#' gate-failing-commit

echo "----"
echo "hooks-test sweep: $splant plant(s) broke their cases, $sfail failed."
[ "$sfail" -eq 0 ] || exit 1

# --- the guard probes: the sweep's own refusals have to fire --------------------------------------
# Each runs `plant`, or the function that judges a sub-run, in a subshell with a deliberately bad
# input and asserts the REASON it gives. A probe is neither a case nor a plant.
gfail=0
# probe <name> <text> <command...> — the command's output must carry <text>.
probe() {
  gname="$1"; gwant="$2"; shift 2
  set +e; gout="$("$@" 2>&1)"; set -e
  case "$gout" in
    *"$gwant"*) echo "ok    guard $gname" ;;
    *) gfail=$((gfail + 1)); echo "FAIL  guard $gname: wanted \"$gwant\""; printf '%s\n' "$gout" | sed 's/^/        /' | head -6 ;;
  esac
}
# probe_run <name> <text> <VAR=value...> -- <case filter> — a sub-run of this corpus must carry
# <text> AND exit non-zero.
probe_run() {
  gname="$1"; gwant="$2"; shift 2
  set +e; gout="$(env HOOKS_TEST_NO_SWEEP=1 "$@" 2>&1)"; grc=$?; set -e
  case "$gout" in
    *"$gwant"*) if [ "$grc" -ne 0 ]; then echo "ok    guard $gname"; return 0; fi ;;
  esac
  gfail=$((gfail + 1)); echo "FAIL  guard $gname: wanted \"$gwant\" and a non-zero exit, got exit $grc"
  printf '%s\n' "$gout" | sed 's/^/        /' | head -6
}

probe plant-edit-missed  "the edit changed 0 line(s)" plant probe-missed logic $G 's#this text is on no line#x#' gate-failing-commit
probe plant-two-lines    "the edit changed 2 line(s)" plant probe-two logic $G 's#refuse "\$UNEXPORTED" Unchecked#refuse "$UNEXPORTED"  Unchecked#' gate-failing-commit
probe plant-no-parse     "the mutant does not parse"  plant probe-parse logic $G 's#^refused=0; n=0; tree=""$#refused="0; n=0; tree=""#' gate-failing-commit
probe plant-inert        "every case it names still passes" plant probe-inert logic $G 's#^\# branches_of <sha>#\# branches_of  <sha>#' gate-failing-commit
probe plant-unreported   "without reporting on" judge_subrun probe-unreported gate-failing-commit 1 "a sub-run that printed nothing about its case"
probe plant-no-such-case "names a case that does not exist" plant probe-nocase logic $G 's#if \[ "\${DOCS_LINT_BYPASS:-}" = "1" \]; then#if [ "${DOCS_LINT_BYPASS:-}" = "never" ]; then#' no-such-case-anywhere

P="$WORK/probe-parse-gate"; rm -rf "$P"; mkdir -p "$P"; cp -R "$SRC/hooks" "$SRC/pr-queue" "$P/"
printf 'if then "\n' >> "$P/hooks/pre-push-gate"
probe_run parse-gate "FAIL  scripts/hooks/pre-push-gate does not parse" HOOKS_TEST_SRC="$P" sh "$SELF" gate-empty-stdin
probe_run filter-no-match "matched no case" sh "$SELF" no-case-is-called-this

echo "----"
[ "$gfail" -eq 0 ] || { echo "hooks-test: a guard probe failed — a refusal of the sweep's is not firing."; exit 1; }
echo "hooks-test: every guard probe fired for its own reason."
