#!/bin/sh
# hooks-test.sh — the fixture corpus for scripts/hooks/pre-push-gate, the pre-push wrapper, and both
# installers' handling of it (scripts/hooks/install.sh and scripts/pr-queue/install.sh), and its
# mutation sweep.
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
# The fixed text (each refusal, each installer's output for each verdict, the wrapper and the block)
# is asserted byte for byte against fixtures below, not by phrase, so a dropped line or a lost piece
# of advice turns a case red without a plant of its own. Most of that text is the spec's, verbatim;
# the rest is installer wording the spec describes without quoting, pinned here (see the fixtures).
#
# WHAT THE SWEEP DOES NOT PLANT, and why: edits that change nothing a person or a later script can
# see. The gate abbreviating an object name by `printf %.7s` instead of `git rev-parse --short` (the
# same in any repository this size); the override line going to standard output (git sends a hook's
# standard output to standard error); the linter run with standard input open or with GIT_DIR left
# set, and the export tree not removed per commit or reused across commits (the shipped linter calls
# no git and reads no standard input, and the gate's own scratch is removed on exit); the blank-ref
# skip removed (the case after it skips such a line too); the installers' double-quote stripping of
# a Q= value (no generation of wrapper ever wrote double quotes); the gate installer finding the
# main worktree with `rev-parse --show-toplevel` (it changes only the remedy's path for a relative
# hooks path run from a linked worktree); and, in the wrapper, `top` taken from PWD, the gate run
# without "$@", or the queue's hook tested with -f instead of -x (a hook runs at the worktree's
# root, the gate ignores its arguments, and the queue installer always makes its hook executable).
# Also the gate installer's "exactly one sdd_q= line" test beside its comparison of the whole block:
# a hook with several such lines never matches the one block the installer prints, so loosening the
# count changes no verdict.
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
if ! sh -n "$SRC/hooks/install.sh"; then
  echo "FAIL  scripts/hooks/install.sh does not parse — every case installs the wrapper with it."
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

# place_hook — the hooks directory's pre-push, written by the gate installer from $SRC, so every
# case that pushes goes through the wrapper a person would install. A failed install is the case's
# failure, not the run's: under a mutant installer it is often the very thing a plant looks for.
place_hook() {
  set +e
  iout="$(cd "$D/repo" && sh "$SRC/hooks/install.sh" 2>&1)"; irc=$?
  set -e
  [ "$irc" = 0 ] || note_fail "the gate installer exited $irc: $(printf '%s\n' "$iout" | head -1)"
}

# install_queue [dir] [queue] — the PR queue's installer from $SRC, always with PR_QUEUE_DIR set
# (default $D/queue), so nothing is ever written under HOME. Output in $qout, status in $qrc.
install_queue() {
  set +e
  qout="$(cd "${1:-$D/repo}" && PR_QUEUE_DIR="${2:-$D/queue}" sh "$SRC/pr-queue/install.sh" '.' 2>&1)"; qrc=$?
  set -e
}
# run_installer <gate|queue> [queue] — either installer in $D/repo, captured as $out and $rc.
run_installer() {
  set +e
  if [ "$1" = gate ]; then out="$(cd "$D/repo" && sh "$SRC/hooks/install.sh" 2>&1)"; rc=$?
  else out="$(cd "$D/repo" && PR_QUEUE_DIR="${2:-$D/queue}" sh "$SRC/pr-queue/install.sh" '.' 2>&1)"; rc=$?; fi
  set -e
}
# hold_lock <branch> — the lock as `queue.sh acquire` writes it, written directly so the corpus
# needs no gh and no network.
hold_lock() {
  mkdir -p "$D/queue/lock"
  printf 'spec SPEC-1\nbranch %s\nsince 2026-01-01T00:00:00Z\n' "$1" > "$D/queue/lock/holder"
}
# qdir — the queue directory as the queue installer records it (made absolute with cd and pwd).
qdir() { mkdir -p "$D/queue"; ( cd "$D/queue" && pwd ); }
HOOKF() { printf '%s' "$D/repo/.git/hooks/pre-push"; }
# line_of <n> <file> — the file's nth line.
line_of() { sed -n "${1}p" "$2"; }

# The wrapper scripts/pr-queue/install.sh wrote at commit 08643d9, the one every existing clone
# holds, line for line as that installer's heredoc writes it.
wrapper_08643d9() {
  printf '%s\n' '#!/bin/sh' \
    '# PR_QUEUE_WRAPPER — written by scripts/pr-queue/install.sh. Execs the real hook from the queue' \
    '# directory, so enforcement disappears with the queue rather than outliving it: delete the queue' \
    '# and this becomes a no-op, which is where the missing-queue fail-open actually lives.' \
    '#' \
    '# The Q= line below is this file'"'"'s identity. A later install reads it to tell its own wrapper from' \
    '# a foreign hook and from a wrapper belonging to a DIFFERENT queue. Keep it one line, first field.' \
    '# SINGLE quotes: a path with a space would otherwise parse as an assignment plus a command, and the' \
    '# wrapper would exit 0 — installing cleanly, saying so, and enforcing nothing. Double quotes would' \
    '# still interpolate a $ in the path.'
  printf "Q='%s'\n" "$1"
  printf '%s\n' '[ -x "$Q/pre-push" ] && exec "$Q/pre-push" "$@"' 'exit 0'
}
# The two older generations: a bare Q= line, and a queue named only on the exec line.
wrapper_bare_q() {
  printf '%s\n' '#!/bin/sh' '# PR_QUEUE_WRAPPER — written by scripts/pr-queue/install.sh.'
  printf 'Q=%s\n' "$1"
  printf '%s\n' '[ -x "$Q/pre-push" ] && exec "$Q/pre-push" "$@"' 'exit 0'
}
wrapper_exec_line() {
  printf '%s\n' '#!/bin/sh' '# PR_QUEUE_WRAPPER — written by scripts/pr-queue/install.sh.'
  printf '[ -x "%s/pre-push" ] && exec "%s/pre-push" "$@"\n' "$1" "$1"
  printf 'exit 0\n'
}
# A foreign hook of the user's own, and the same hook with the line the queue installer advised at
# 08643d9 added by hand (it ends in the marker, which is what the identity rule must not be fooled by).
foreign_hook() { printf '#!/bin/sh\necho "the user'"'"'s own hook ran" > /dev/null\nexit 0\n'; }
foreign_hand_marked() {
  printf '#!/bin/sh\necho "the user'"'"'s own hook ran" > /dev/null\n'
  printf '[ -x "%s/pre-push" ] && exec "%s/pre-push" "$@"   # PR_QUEUE_WRAPPER\n' "$1" "$1"
}

# expected_block <queue> — the block for a hook of your own, as the spec gives it, with the queue on
# its sdd_q= line. The corpus's own copy, so each installer's printed block is checked against it.
expected_block() {
  printf '%s\n' "# --- docs-lint gate and PR queue: pasted by hand from the installer's advice ---" \
    'sdd_refs="$(cat)"' \
    'sdd_rc=0' \
    'sdd_top="$(git rev-parse --show-toplevel 2>/dev/null || true)"' \
    'if [ -n "$sdd_top" ] && [ -f "$sdd_top/scripts/hooks/pre-push-gate" ]; then' \
    '  printf '"'%s\\n'"' "$sdd_refs" | sh "$sdd_top/scripts/hooks/pre-push-gate" "$@" || sdd_rc=1' \
    'fi'
  printf "sdd_q='%s'\n" "$1"
  printf '%s\n' 'if [ -n "$sdd_q" ] && [ -x "$sdd_q/pre-push" ]; then' \
    '  printf '"'%s\\n'"' "$sdd_refs" | "$sdd_q/pre-push" "$@" || sdd_rc=1' \
    'fi' \
    '[ "$sdd_rc" -eq 0 ] || exit 1' \
    '[ -z "$sdd_refs" ] || exec 0<<SDD_REFS' \
    '$sdd_refs' \
    'SDD_REFS' \
    "$BLOCK_END"
}
BLOCK_END='# --- end of the pasted block; the pushed refs are on standard input again, and in $sdd_refs ---'
# extract_block — from an installer's output on standard input, the lines from the block's first
# line to its last.
extract_block() {
  sed -n "/^# --- docs-lint gate and PR queue: pasted by hand from the installer's advice ---\$/,/^# --- end of the pasted block;/p"
}

# The rest of the golden text: each fixed output, with the variable parts substituted, compared byte
# for byte, so a dropped line, a truncated message or a lost piece of advice turns a case red rather
# than passing a phrase check. Two sources, and they are not the same claim:
#   - the SPEC's text, verbatim: the block, the advice, the wrapper (the Data Model), the three
#     refusal blocks and the override line (the Interface Contract), the gate installer's install
#     summary, and the verdict lines "The block in that hook is current.", "... must be replaced
#     whole ...", "It names:" and "This installer's queue:";
#   - the INSTALLERS' wording, which the spec describes without quoting and leaves to the builder,
#     pinned so that a change to it is a deliberate edit here as well: the "THE HOOK WAS NOT
#     INSTALLED" headlines, the lines "The docs-lint gate does not run for pushes from this clone
#     ..." and "The queue works, but nothing enforces it ...", the summary line "LEFT ALONE, it is
#     not ours; its block is current", the current-verdict lines ("The hook at ... was left alone",
#     "It already runs the docs-lint gate ...", "The block this installer prints, for comparison:")
#     and the dangling-link text.

# expected_wrapper <queue> — the spec's Data Model, with the queue on its Q= line.
expected_wrapper() {
  printf '%s\n' '#!/bin/sh' '# PR_QUEUE_WRAPPER — written by scripts/hooks/install.sh or scripts/pr-queue/install.sh.'
  printf "Q='%s'\n" "$1"
  printf '%s\n' "GATE='scripts/hooks/pre-push-gate'" 'refs="$(cat)"' 'rc=0' \
    'top="$(git rev-parse --show-toplevel 2>/dev/null || true)"' \
    'if [ -n "$top" ] && [ -f "$top/$GATE" ]; then' \
    '  printf '"'%s\\n'"' "$refs" | sh "$top/$GATE" "$@" || rc=1' 'fi' \
    'if [ -n "$Q" ] && [ -x "$Q/pre-push" ]; then' \
    '  printf '"'%s\\n'"' "$refs" | "$Q/pre-push" "$@" || rc=1' 'fi' 'exit "$rc"'
}
# wrapper_is <queue> — the hooks directory's pre-push is the reference wrapper for that queue.
wrapper_is() {
  expected_wrapper "$1" > "$D/expected-wrapper"
  cmp -s "$D/expected-wrapper" "$(HOOKF)" || note_fail "the wrapper is not the spec's Data Model for Q='$1'"
}

# expected_refusal <headline> <Refused|Unchecked> <names> <short> <body> <committed|evidence> — one
# refusal block as the Interface Contract gives it.
expected_refusal() {
  printf '\n  PUSH REFUSED — %s\n\n' "$1"
  printf '  %s ref(s): %s at %s\n\n' "$2" "$3" "$4"
  printf '%s\n' "$5" | sed 's/^/    /'
  printf '\n'
  if [ "$6" = committed ]; then
    printf '%s\n' '  docs-lint ran on the tracked files of that commit, not on your working tree, so a fix that' \
      '  is not committed does not count: commit it, then push again.'
  else
    printf '%s\n' '  A check that could not run is not evidence that it passed.'
  fi
  printf '%s\n' '  Emergency override: DOCS_LINT_BYPASS=1 git push ...' ''
}
# refusal_body — the indented body of the one refusal in $D/gate.err, unindented: what git, the
# export or the linter printed, whose exact words are the platform's.
refusal_body() { awk 'p == 2 && /^$/ { exit } p == 2 { sub(/^    /, ""); print } p == 1 && /^$/ { p = 2 } /^  (Refused|Unchecked) ref\(s\): / { p = 1 }' "$D/gate.err"; }
# gate_err_is <file> — the gate's standard error, byte for byte.
gate_err_is() { cmp -s "$1" "$D/gate.err" || note_fail "the refusal is not the spec's text, byte for byte"; }

ADVICE_TEXT='  Paste the block below into that hook, before anything in that hook that reads standard input.
  It reads standard input once and gives the same refs back on standard input, so the hook'"'"'s own
  lines after it read them as git gave them; they are also in $sdd_refs.
  It replaces any line ending in "# PR_QUEUE_WRAPPER" that an earlier installer advised.
  A hook that already carries this block is current only if it is the block printed below, line
  for line, its sdd_q= line included; otherwise replace the whole block.'

# expected_gi_installed <hook> <queue> — the gate installer's whole output on success.
expected_gi_installed() {
  printf '%s\n' 'Pre-push gate installed.' "  hook:   $1" \
    '  gate:   scripts/hooks/pre-push-gate, run from the worktree a push is made from' "  queue:  ${2:-none}"
}
# expected_gi_foreign <hook> <none|stale|current> <block queue> [names] — the gate installer's whole
# output for a hook that is not this template's.
expected_gi_foreign() {
  if [ "$2" = current ]; then
    printf '%s\n' "  hook:   $1 — LEFT ALONE, it is not ours; its block is current" '' \
      "The hook at $1 is not this template's wrapper and was left alone." \
      '  The block in that hook is current.'
    if [ -n "$3" ]; then printf '%s\n' "  It already runs the docs-lint gate, and the PR queue's hook at $3, through the pasted block."
    else printf '%s\n' '  It already runs the docs-lint gate through the pasted block.'; fi
    printf '%s\n' '  The block this installer prints, for comparison:'
  else
    printf '%s\n' "  hook:   $1 — LEFT ALONE, it is not ours" '' \
      "THE HOOK WAS NOT INSTALLED — $1 already exists and is not this template's wrapper."
    if [ "$2" = stale ]; then
      printf '%s\n' '  The block in that hook must be replaced whole with the block printed below.' "      It names: $4"
    else
      printf '%s\n' '  The docs-lint gate does not run for pushes from this clone until the block below is in that hook.'
    fi
    printf '%s\n' "$ADVICE_TEXT"
  fi
  printf '\n'; expected_block "$3"
}
# expected_qi_foreign <hook> <none|stale|current> <queue> [names] — the queue installer's text for a
# hook that is not this template's, from its first line to the end of its output.
expected_qi_foreign() {
  if [ "$2" = current ]; then
    printf '%s\n' "The hook at $1 is not this template's wrapper and was left alone." \
      '  The block in that hook is current.' \
      "  It already runs the docs-lint gate, and this queue's hook, through the pasted block." \
      '  The block this installer prints, for comparison:'
  else
    printf '%s\n' "⚠️  THE HOOK WAS NOT INSTALLED — $1 already exists and is not ours." \
      '   The queue works, but nothing enforces it until the block below is in that hook.'
    if [ "$2" = stale ]; then
      printf '%s\n' '  The block in that hook must be replaced whole with the block printed below.' \
        "      It names: $4" "      This installer's queue: $3"
    fi
    printf '%s\n' "$ADVICE_TEXT"
  fi
  printf '\n'; expected_block "$3"
}
# expected_gi_dangling <hook> <target> and expected_qi_dangling <hook> <target> — what each says when
# pre-push is a symbolic link to a file that does not exist (the queue installer's from its headline).
expected_gi_dangling() {
  printf '%s\n' "  hook:   $1 — LEFT ALONE, it is a symbolic link to a file that does not exist" '' \
    "THE HOOK WAS NOT INSTALLED — $1 is a symbolic link to $2, which does not exist." \
    '  It was left alone. Remove the link and run this installer again, and it installs the wrapper:' \
    "      rm \"$1\"" '      sh scripts/hooks/install.sh'
}
expected_qi_dangling() {
  printf '%s\n' "⚠️  THE HOOK WAS NOT INSTALLED — $1 is a symbolic link to $2, which does not exist." \
    '   It was left alone. Remove the link and run this installer again, and it installs the wrapper:' \
    "       rm \"$1\"" '       sh scripts/pr-queue/install.sh'
}
# old_block <queue> — the block as the commit before the give-back printed it: the same first line
# and sdd_q= line, the body without the give-back, and the earlier end line.
old_block() {
  expected_block "$1" | sed -e '/^\[ -z "\$sdd_refs" \] || exec 0<<SDD_REFS$/,/^SDD_REFS$/d' \
    -e 's/^# --- end of the pasted block;.*/# --- end of the pasted block; the pushed refs are in $sdd_refs ---/'
}
# qi_foreign_part — that text, taken from the queue installer's output in $out.
qi_foreign_part() { printf '%s\n' "$out" | awk '/THE HOOK WAS NOT INSTALLED — |^The hook at / { f = 1 } f'; }
# out_is <expected text> <what> — $out is that text exactly; qi_is the same for the queue's part.
out_is() { [ "$out" = "$1" ] || note_fail "$2 is not the expected text, byte for byte"; }
qi_is()  { [ "$(qi_foreign_part)" = "$1" ] || note_fail "$2 is not the expected text, byte for byte"; }

# stub <mode> [arg] — scripts/docs-lint.sh in the case's repo, standing in for the real linter.
#   std            fails, printing "FAIL  <path> is present", for every file named bad-*
#   record <file>  std, and appends a line to <file> (an absolute path outside the tree) per run
#   marker <text>  prints <text> and exits 1
#   exit2          prints a line and exits 2, the linter's "could not run"
#   wait           sleeps two seconds and exits 0
#   cksum <path>   prints "stub: cksum <cksum of path>" and exits 1
#   size <path>    prints "stub: <path> is <n> bytes" and exits 1
#   status <n>     prints a line and exits <n>
#   signal         prints a line and kills itself with TERM
#   mode           prints the mode of the gate's scratch directory and exits 1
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
    status) printf '#!/bin/sh\necho "stub: exiting %s"\nexit %s\n' "$2" "$2" > "$f" ;;
    signal) printf '#!/bin/sh\necho "stub: killing itself"\nkill -TERM $$\nsleep 5\n' > "$f" ;;
    mode)   printf '#!/bin/sh\necho "stub: scratch mode $(ls -ld "$TMPDIR/.." | cut -c1-10)"\nexit 1\n' > "$f" ;;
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

# try_git <dir> <git args...> — any git command from <dir>, with the case's TMPDIR, captured.
try_git() {
  pdir="$1"; shift
  set +e
  out="$(cd "$pdir" && env TMPDIR="$PT" git "$@" 2>&1)"; rc=$?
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
LOCKED='PUSH REFUSED — you do not hold the PR queue lock.'
BLOCK_TOP="# --- docs-lint gate and PR queue: pasted by hand from the installer's advice ---"
CURRENT='The block in that hook is current.'
REPLACE='The block in that hook must be replaced whole with the block printed below.'
GATE_LINE="GATE='scripts/hooks/pre-push-gate'"
# printed_block — the block an installer printed in $out.
printed_block() { printf '%s\n' "$out" | extract_block; }
# wrapper_lines <q> — the wrapper's third and fourth lines carry queue <q> and the GATE= line.
wrapper_lines() {
  [ "$(line_of 3 "$(HOOKF)")" = "Q='$1'" ] || note_fail "the wrapper's third line is not Q='$1': $(line_of 3 "$(HOOKF)")"
  [ "$(line_of 4 "$(HOOKF)")" = "$GATE_LINE" ] || note_fail "the wrapper's fourth line is not the GATE= line"
}
# same_file <a> <b> <what> — byte-identical, or the case fails naming <what>.
same_file() { cmp -s "$1" "$2" || note_fail "$3"; }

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
  # Run directly as well, in both orders, because git chooses the order of a push's ref lines: a
  # passing commit read after a failing one must not clear the refusal.
  { ref_line "$(g rev-parse bad-b)" bad-b; ref_line "$(g rev-parse good-b)" good-b; } > "$D/refs.bad-first"
  { ref_line "$(g rev-parse good-b)" good-b; ref_line "$(g rev-parse bad-b)" bad-b; } > "$D/refs.good-first"
  for order in bad-first good-first; do
    run_gate "$D/refs.$order"
    [ "$rc" = 1 ] || note_fail "$order: exit $rc, wanted 1"
    has "$REFUSED"; ref_line_has bad-b; ref_line_lacks good-b
  done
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

# A gate run changes nothing in the repository: not the status, not the index, not a branch or tag,
# not the worktrees, after an allowed push and after a refused one. Every commit is made FIRST, and
# only then the staged, unstaged and untracked state, because the commit helpers run `git add -A`
# and would sweep that state into a commit before it is ever looked at. Each push carries HEAD and
# a branch that is not checked out, since an export through the real index would overwrite the
# staged change with the pushed commit and put the other branch's files in the index.
if run gate-changes-nothing; then
  begin gate-changes-nothing; new_repo; place_hook
  g worktree add -q "$D/linked" -b side
  g checkout -q -b other-good; commit_good other; g checkout -q main
  g checkout -q -b other-bad;  commit_bad other;  g checkout -q main
  echo staged > "$D/repo/staged.txt"; echo kept > "$D/repo/unstaged.txt"; g add staged.txt unstaged.txt; g commit -qm "two tracked files"
  echo "a staged edit" >> "$D/repo/staged.txt"; g add staged.txt
  echo "an unstaged edit" >> "$D/repo/unstaged.txt"; echo scratch > "$D/repo/untracked.txt"
  state() { g status --porcelain; g ls-files -s; g for-each-ref refs/heads refs/tags; g worktree list; }
  state > "$D/s1"
  case "$(g status --porcelain)" in *"M  staged.txt"*" M unstaged.txt"*"?? untracked.txt"*) ;;
    *) note_fail "precondition: the staged, unstaged and untracked state is not in place" ;; esac
  try_push "$D/repo" origin HEAD other-good; silent; state > "$D/s2"
  same_file "$D/s1" "$D/s2" "the allowed push changed the repository"
  try_push "$D/repo" origin HEAD:refs/heads/head-copy other-bad; refused; has "$REFUSED"; ref_line_has other-bad; state > "$D/s3"
  same_file "$D/s1" "$D/s3" "the refused push changed the repository"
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

# A last ref line with no trailing newline is judged like any other. git always ends its lines, so
# this is run directly; a gate that skipped such a line would let a failing commit through.
if run gate-unterminated-line; then
  begin gate-unterminated-line; new_repo
  commit_bad
  printf 'refs/heads/main %s refs/heads/main %s' "$(g rev-parse HEAD)" "$ZERO" > "$D/refs"
  [ "$(tail -c 1 "$D/refs" | od -An -c | tr -d ' ')" != '\n' ] || note_fail "precondition: the ref line ends in a newline"
  run_gate "$D/refs"
  exit_is 1; has "$REFUSED"; has "FAIL  bad-x.md is present"; ref_line_has main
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

# The refusal text, byte for byte against the Interface Contract, for each of the three kinds: every
# line the linter printed (two here), the closing lines, the override, and for an export or an
# object that failed, the error that says why. Run directly, so standard error is the gate's alone.
if run gate-refusal-text; then
  begin gate-refusal-text; new_repo
  echo bad > "$D/repo/bad-a.md"; echo bad > "$D/repo/bad-b.md"; g add -A; g commit -qm "two failures"
  ref_line "$(g rev-parse HEAD)" > "$D/refs.failed"; short="$(g rev-parse --short HEAD)"
  run_gate "$D/refs.failed"; exit_is 1
  expected_refusal "docs-lint failed on the commit being pushed." Refused main "$short" \
    "$(printf '%s\n' 'FAIL  bad-a.md is present' 'FAIL  bad-b.md is present')" committed > "$D/want.failed"
  gate_err_is "$D/want.failed"
  stub exit2; g add -A; g commit -qm exit2
  ref_line "$(g rev-parse HEAD)" > "$D/refs.exit2"; short="$(g rev-parse --short HEAD)"
  run_gate "$D/refs.exit2"; exit_is 1
  expected_refusal "docs-lint could not run on the commit being pushed (it exited 2)." Unchecked main "$short" \
    "stub: could not run here" evidence > "$D/want.exit2"
  gate_err_is "$D/want.exit2"
  : > "$D/a-file"; PT="$D/a-file"; run_gate "$D/refs.exit2"; PT="$CT"; exit_is 1
  body="$(refusal_body)"
  case "$body" in *"Not a directory"*) ;; *) note_fail "the export refusal does not carry the error that says why" ;; esac
  expected_refusal "the commit being pushed could not be exported for linting." Unchecked main "$short" "$body" evidence > "$D/want.unexported"
  gate_err_is "$D/want.unexported"
  ref_line 1234567890abcdef1234567890abcdef12345678 nowhere > "$D/refs.unknown"
  run_gate "$D/refs.unknown"; exit_is 1
  body="$(refusal_body)"
  case "$body" in *1234567890abcdef1234567890abcdef12345678*) ;; *) note_fail "the refusal for an unknown object does not carry git's error" ;; esac
  expected_refusal "the commit being pushed could not be exported for linting." Unchecked nowhere 1234567 "$body" evidence > "$D/want.unknown"
  gate_err_is "$D/want.unknown"
  finish
fi

# A linter that could not be executed (126), was not found (127) or died of a signal is evidence
# too: only 0 passes and only 1 is "failed"; everything else is "could not run".
if run gate-linter-other-statuses; then
  begin gate-linter-other-statuses; new_repo; place_hook
  for st in 126 127 signal; do
    g checkout -q -b "lint-$st" main
    if [ "$st" = signal ]; then stub signal; want=143; else stub status "$st"; want="$st"; fi
    g add -A; g commit -qm "a linter that ends with $st"
    try_push "$D/repo" origin "lint-$st"; refused
    has "PUSH REFUSED — docs-lint could not run on the commit being pushed (it exited $want)."
  done
  finish
fi

# The scratch directory is the gate's own: made with mode 700, and a directory already at its path
# is a refusal, never adopted (and then deleted by the gate's cleanup). The gate is started through
# `sh -c ... exec`, which keeps the process id the path is named for. The umask is set to 022 for
# the runs, so mode 700 can only come from the gate.
if run gate-scratch-safety; then
  begin gate-scratch-safety; new_repo
  stub mode; g add -A; g commit -qm mode; ref_line "$(g rev-parse HEAD)" > "$D/refs.mode"
  stub std; g add -A; g commit -qm "a passing commit"; ref_line "$(g rev-parse HEAD)" > "$D/refs.pass"
  old_umask="$(umask)"; umask 022
  run_gate "$D/refs.mode"; exit_is 1; has "stub: scratch mode drwx------"
  set +e
  out="$(cd "$D/repo" && TMPDIR="$CT" sh -c 'mkdir "$TMPDIR/pre-push-gate.$$" && echo planted > "$TMPDIR/pre-push-gate.$$/planted" && exec sh "$1" origin url < "$2"' \
    planted "$SRC/hooks/pre-push-gate" "$D/refs.pass" 2>&1)"; rc=$?
  set -e
  umask "$old_umask"
  exit_is 1; has "$UNEXPORTED"
  [ "$(cat "$CT"/pre-push-gate.*/planted 2>/dev/null)" = planted ] || note_fail "the directory already at the scratch path was adopted or removed"
  rm -rf "$CT"/pre-push-gate.*
  finish
fi

# A relative TMPDIR is resolved against the directory the hook runs in, and a passing commit passes.
if run gate-relative-tmpdir; then
  begin gate-relative-tmpdir; new_repo; place_hook
  mkdir -p "$D/repo/rel-tmp"; commit_good
  PT=rel-tmp; try_push "$D/repo" origin main; PT="$CT"
  silent; reached main
  [ -z "$(ls -A "$D/repo/rel-tmp")" ] || note_fail "the gate left scratch in the relative TMPDIR"
  finish
fi

# A gate that lost its mode bit (core.fileMode=false, or a skipped chmod) still runs: the wrapper
# tests it with -f and runs it with sh.
if run gate-mode-bit-lost; then
  begin gate-mode-bit-lost; new_repo; place_hook
  commit_bad; chmod -x "$D/repo/scripts/hooks/pre-push-gate"
  [ ! -x "$D/repo/scripts/hooks/pre-push-gate" ] || note_fail "precondition: the gate is still executable"
  try_push "$D/repo" origin main; refused; has "$REFUSED"
  finish
fi

# --- the gate installer: FR-003 -------------------------------------------------------------------

# A fresh clone: the wrapper is written, executable, and its contract lines are in place.
if run install-fresh; then
  begin install-fresh; new_repo
  run_installer gate
  exit_is 0; out_is "$(expected_gi_installed "$(HOOKF)" '')" "the install summary"
  [ -x "$(HOOKF)" ] || note_fail "the wrapper is not executable"
  case "$(line_of 2 "$(HOOKF)")" in "# PR_QUEUE_WRAPPER"*) ;; *) note_fail "the second line is not the marker line" ;; esac
  wrapper_lines ''; wrapper_is ''
  finish
fi

# Installed, it enforces: a passing commit goes through in silence and a failing one is refused.
if run install-enforces; then
  begin install-enforces; new_repo; place_hook
  commit_good; try_push "$D/repo" origin main; silent; reached main
  commit_bad;  try_push "$D/repo" origin main; refused; has "$REFUSED"
  finish
fi

if run install-idempotent; then
  begin install-idempotent; new_repo; place_hook; cp "$(HOOKF)" "$D/first"
  run_installer gate; exit_is 0
  same_file "$D/first" "$(HOOKF)" "the second run changed the wrapper"
  finish
fi

# A wrapper of ours that lost its executable bit is executable again: the write always happens.
if run install-exec-bit; then
  begin install-exec-bit; new_repo; place_hook; chmod -x "$(HOOKF)"
  run_installer gate; exit_is 0
  [ -x "$(HOOKF)" ] || note_fail "the wrapper is still not executable"
  finish
fi

# Linked worktrees share the common git directory's hooks: installed from a linked worktree it
# covers the main one, and installed from the main worktree it covers a linked one.
if run install-linked-worktree; then
  begin install-linked-worktree; new_repo
  g worktree add -q "$D/linked" -b side
  set +e; out="$(cd "$D/linked" && sh "$SRC/hooks/install.sh" 2>&1)"; rc=$?; set -e
  exit_is 0; [ -f "$(HOOKF)" ] || note_fail "the common hooks directory has no pre-push"
  commit_bad; try_push "$D/repo" origin main; refused; has "$REFUSED"
  rm -f "$(HOOKF)"; place_hook
  echo bad > "$D/linked/bad-linked.md"; git -C "$D/linked" add -A; git -C "$D/linked" commit -qm "bad linked"
  try_push "$D/linked" origin side; refused; has "$REFUSED"; has "FAIL  bad-linked.md is present"
  finish
fi

# The gate that runs is the pushing worktree's own copy: pushed with `git -C <linked>` from a
# subdirectory of the main worktree, it is refused while the linked tree has the gate and allowed in
# silence once that tree has none, though the main worktree still does.
if run install-pushing-worktree; then
  begin install-pushing-worktree; new_repo; place_hook
  g worktree add -q "$D/linked" -b side
  echo bad > "$D/linked/bad-linked.md"; git -C "$D/linked" add -A; git -C "$D/linked" commit -qm "bad linked"
  try_git "$D/repo/scripts" -C "$D/linked" push -q origin side
  refused; has "$REFUSED"
  rm "$D/linked/scripts/hooks/pre-push-gate"
  try_git "$D/repo/scripts" -C "$D/linked" push -q origin side
  silent
  finish
fi

if run install-path-with-space; then
  begin install-path-with-space; D="$D/a dir"; mkdir -p "$D"; new_repo; place_hook
  commit_bad; try_push "$D/repo" origin main; refused; has "$REFUSED"
  finish
fi

# A foreign hook is left alone, byte for byte, and the installer prints the block to paste instead.
if run install-foreign-plain; then
  begin install-foreign-plain; new_repo; foreign_hook > "$(HOOKF)"; chmod +x "$(HOOKF)"; cp "$(HOOKF)" "$D/orig"
  run_installer gate
  exit_is 3; has "LEFT ALONE"; has "it is not ours"
  out_is "$(expected_gi_foreign "$(HOOKF)" none '')" "the output for a foreign hook"
  same_file "$D/orig" "$(HOOKF)" "the foreign hook was changed"
  finish
fi

# The marker anywhere but the second line does not make a hook ours (the defect D7 closes).
if run install-foreign-hand-marked; then
  begin install-foreign-hand-marked; new_repo; foreign_hand_marked "$(qdir)" > "$(HOOKF)"; chmod +x "$(HOOKF)"
  cp "$(HOOKF)" "$D/orig"
  run_installer gate
  exit_is 3; has "LEFT ALONE"
  same_file "$D/orig" "$(HOOKF)" "the hand-marked foreign hook was changed"
  finish
fi

# A relative core.hooksPath would fire in the main worktree only: refused, nothing written.
if run install-relative-hookspath; then
  begin install-relative-hookspath; new_repo; g config core.hooksPath .githooks
  run_installer gate
  exit_is 1; has "core.hooksPath is relative"; has "git config core.hooksPath \"$D/repo/.githooks\""
  if [ -e "$D/repo/.githooks/pre-push" ] || [ -e "$(HOOKF)" ]; then note_fail "a wrapper was written"; fi
  finish
fi

if run install-absolute-hookspath; then
  begin install-absolute-hookspath; new_repo; g config core.hooksPath "$D/abs-hooks"; place_hook
  [ -x "$D/abs-hooks/pre-push" ] || note_fail "no wrapper at the absolute hooks path"
  commit_bad; try_push "$D/repo" origin main; refused; has "$REFUSED"
  finish
fi

# A core.hooksPath written with ~ is the home directory, as git reads it, not a relative path. The
# case gives the installer and the push an empty HOME of its own, so the corpus's HOME stays empty.
if run install-tilde-hookspath; then
  begin install-tilde-hookspath; new_repo; mkdir -p "$D/home"
  g config core.hooksPath '~/ghooks'
  set +e; out="$(cd "$D/repo" && HOME="$D/home" sh "$SRC/hooks/install.sh" 2>&1)"; rc=$?; set -e
  exit_is 0; has "  hook:   $D/home/ghooks/pre-push"; lacks "relative"
  [ -x "$D/home/ghooks/pre-push" ] || note_fail "no wrapper under the home directory's ghooks"
  commit_bad; try_push_env "$D/repo" HOME="$D/home" origin main; refused; has "$REFUSED"
  finish
fi

# A symbolic link at the path whose target does not exist is not this template's wrapper: left
# alone, as any foreign hook is, and the link is untouched.
if run install-dangling-symlink; then
  begin install-dangling-symlink; new_repo; ln -s "$D/nowhere" "$(HOOKF)"
  run_installer gate; exit_is 3
  out_is "$(expected_gi_dangling "$(HOOKF)" "$D/nowhere")" "the output for a dangling symlink"
  lacks "Paste the block below"
  if [ ! -L "$(HOOKF)" ] || [ -e "$(HOOKF)" ] || [ "$(readlink "$(HOOKF)")" != "$D/nowhere" ]; then
    note_fail "the dangling symlink was changed"
  fi
  finish
fi

# The gate installer's verdict on a block it cannot call current: several sdd_q= lines, or none.
if run install-block-stale; then
  begin install-block-stale; new_repo
  { echo '#!/bin/sh'; expected_block "$D/q-one"; printf "sdd_q='%s'\n" "$D/q-two"; } > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer gate; exit_is 3
  out_is "$(expected_gi_foreign "$(HOOKF)" stale '' 'more than one queue')" "the verdict on two sdd_q= lines"
  { echo '#!/bin/sh'; expected_block '' | grep -v '^sdd_q='; } > "$(HOOKF)"
  run_installer gate; exit_is 3
  out_is "$(expected_gi_foreign "$(HOOKF)" stale '' 'no queue')" "the verdict on a block with no sdd_q= line"
  finish
fi

# An unwritable hooks directory is exit 1 and says so; nothing is created or changed. Skipped as
# root, who can write anywhere.
if run install-unwritable; then
  begin install-unwritable; new_repo
  if [ "$(id -u)" -eq 0 ]; then cnote="SKIPPED, running as root"
  else
    ls -A "$D/repo/.git/hooks" > "$D/before"
    chmod 500 "$D/repo/.git/hooks"
    run_installer gate
    chmod 700 "$D/repo/.git/hooks"
    exit_is 1; has "could not be written"
    ls -A "$D/repo/.git/hooks" > "$D/after"
    same_file "$D/before" "$D/after" "a file in the hooks directory was created or removed"
  fi
  finish
fi

# Outside a checkout. GIT_CEILING_DIRECTORIES is what makes this safe to run: without it, discovery
# from a plain directory under TMPDIR would find any repository TMPDIR sits in, and write its hook.
if run install-outside-checkout; then
  begin install-outside-checkout; mkdir -p "$D/plain"
  set +e; out="$(cd "$D/plain" && sh "$SRC/hooks/install.sh" 2>&1)"; rc=$?; set -e
  exit_is 1; has "run this from inside the checkout"
  [ -z "$(ls -A "$D/plain")" ] || note_fail "the plain directory is not empty"
  if [ -n "$SNAP_HOOKS" ]; then
    snapshot > "$D/snapshot"
    same_file "$WORK/snapshot.before" "$D/snapshot" "the invoking checkout changed"
  fi
  finish
fi

if run install-usage; then
  begin install-usage; new_repo
  set +e; out="$(cd "$D/repo" && sh "$SRC/hooks/install.sh" now 2>&1)"; rc=$?; set -e
  exit_is 2
  printf '%s\n' "$out" | grep -q '^usage: sh scripts/hooks/install.sh' || note_fail "no line begins with the usage"
  [ ! -e "$(HOOKF)" ] || note_fail "a hook was written"
  finish
fi

# The write is a rename: a new inode, and the same file names in the hooks directory afterwards.
if run install-rename; then
  begin install-rename; new_repo; place_hook
  echo "# a line the next install drops" >> "$(HOOKF)"
  ino1="$(ls -i "$(HOOKF)" | awk '{ print $1 }')"; ls -A "$D/repo/.git/hooks" > "$D/before"
  run_installer gate; exit_is 0
  ino2="$(ls -i "$(HOOKF)" | awk '{ print $1 }')"; ls -A "$D/repo/.git/hooks" > "$D/after"
  [ "$ino1" != "$ino2" ] || note_fail "the inode did not change, so the wrapper was rewritten in place"
  same_file "$D/before" "$D/after" "the file names in the hooks directory changed"
  finish
fi

# The installer sets no signal handler: the word is not in it at all, comments included, because
# scripts/signal-test.sh lists any file whose text matches its discovery pattern.
if run install-no-trap; then
  begin install-no-trap
  if grep -Eq '(^|[^A-Za-z_])trap([^A-Za-z_]|$)' "$SRC/hooks/install.sh"; then note_fail "the installer contains the word"; fi
  finish
fi

# --- the one wrapper and the PR queue: FR-004 -----------------------------------------------------

# The wrapper every existing clone holds, upgraded by the gate installer: the queue is kept, and
# the queue's hook still refuses a session without the lock.
if run compose-gate-over-queue-wrapper; then
  begin compose-gate-over-queue-wrapper; new_repo; install_queue; QD="$(qdir)"
  [ "$qrc" = 0 ] || note_fail "the queue installer exited $qrc"
  wrapper_08643d9 "$QD" > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer gate
  exit_is 0; has "  queue:  $QD"; wrapper_lines "$QD"
  out_is "$(expected_gi_installed "$(HOOKF)" "$QD")" "the install summary"; wrapper_is "$QD"
  g checkout -q -b spec-1/x; commit_good; hold_lock spec-2/other
  try_push "$D/repo" origin spec-1/x; refused; has "$LOCKED"
  finish
fi

if run compose-gate-over-bare-q; then
  begin compose-gate-over-bare-q; new_repo; QD="$(qdir)"
  wrapper_bare_q "$QD" > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer gate; exit_is 0; wrapper_lines "$QD"
  finish
fi

if run compose-gate-over-exec-line; then
  begin compose-gate-over-exec-line; new_repo; QD="$(qdir)"
  wrapper_exec_line "$QD" > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer gate; exit_is 0; wrapper_lines "$QD"
  finish
fi

if run compose-queue-over-gate; then
  begin compose-queue-over-gate; new_repo; place_hook
  run_installer queue; exit_is 0; wrapper_lines "$(qdir)"; wrapper_is "$(qdir)"
  has "  gate:      scripts/hooks/pre-push-gate, run first, from the worktree a push is made from"
  finish
fi

# Order does not matter: gate then queue, queue then gate, and the queue alone write one file, and
# running either installer again leaves it as it is.
if run compose-order; then
  begin compose-order; new_repo
  rm -f "$(HOOKF)"; place_hook; install_queue; cp "$(HOOKF)" "$D/gate-then-queue"
  rm -f "$(HOOKF)"; install_queue; place_hook; cp "$(HOOKF)" "$D/queue-then-gate"
  rm -f "$(HOOKF)"; install_queue; cp "$(HOOKF)" "$D/queue-alone"
  [ "$qrc" = 0 ] || note_fail "the queue installer exited $qrc"
  same_file "$D/gate-then-queue" "$D/queue-then-gate" "gate-then-queue and queue-then-gate differ"
  same_file "$D/gate-then-queue" "$D/queue-alone" "the gate installer and the queue installer write different wrappers"
  place_hook;    same_file "$D/queue-alone" "$(HOOKF)" "the gate installer run again changed the wrapper"
  install_queue; same_file "$D/queue-alone" "$(HOOKF)" "the queue installer run again changed the wrapper"
  finish
fi

# A wrapper naming a different queue: the queue installer still refuses it, and the gate installer
# keeps the queue it names.
if run compose-different-queue; then
  begin compose-different-queue; new_repo; install_queue; QD="$(qdir)"; cp "$(HOOKF)" "$D/orig"
  run_installer queue "$D/queue-b"
  exit_is 3; has "DIFFERENT queue"; same_file "$D/orig" "$(HOOKF)" "the queue installer repointed the wrapper"
  run_installer gate; exit_is 0; wrapper_lines "$QD"
  finish
fi

# The defect D7 names, closed in the queue installer too.
if run queue-foreign-hand-marked; then
  begin queue-foreign-hand-marked; new_repo; QD="$(qdir)"
  foreign_hand_marked "$QD" > "$(HOOKF)"; chmod +x "$(HOOKF)"; cp "$(HOOKF)" "$D/orig"
  run_installer queue
  exit_is 3; has "LEFT ALONE"; same_file "$D/orig" "$(HOOKF)" "the hand-marked foreign hook was replaced"
  qi_is "$(expected_qi_foreign "$(HOOKF)" none "$QD")" "the output for a foreign hook"
  finish
fi

# Each installer prints the block verbatim but for the queue, compared line for line with the
# corpus's own copy of the spec's text, and the two phrases that say where it goes.
if run block-printed; then
  begin block-printed; new_repo; foreign_hook > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer gate
  [ "$(printed_block)" = "$(expected_block '')" ] || note_fail "the gate installer's block is not the spec's"
  has "before anything in that hook that reads standard input"; has "gives the same refs back on standard input"
  out_is "$(expected_gi_foreign "$(HOOKF)" none '')" "the gate installer's output"
  run_installer queue
  [ "$(printed_block)" = "$(expected_block "$(qdir)")" ] || note_fail "the queue installer's block is not the spec's"
  has "before anything in that hook that reads standard input"; has "gives the same refs back on standard input"
  qi_is "$(expected_qi_foreign "$(HOOKF)" none "$(qdir)")" "the queue installer's output"
  finish
fi

# The block, taken from the queue installer's own output and pasted before a hook's own lines,
# refuses a failing commit by the holder and a passing one by a session without the lock, and lets
# the holder's passing commit through, after which the hook's own lines run.
if run block-pasted; then
  begin block-pasted; new_repo; foreign_hook > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer queue; exit_is 3
  # The hook records what git gave it, then the block, then the hook's own lines, which record what
  # they read on standard input: the same bytes, because the block gives the refs back.
  { echo '#!/bin/sh'; printf 'cat > "%s"; exec 0< "%s"\n' "$D/git-gave" "$D/git-gave"; printed_block
    printf 'cat > "%s"\ntouch "%s"\nexit 0\n' "$D/own-lines-read" "$D/own-lines-ran"; } > "$D/pasted"
  [ "$(printed_block | wc -l | tr -d ' ')" = 16 ] || note_fail "the queue installer printed no whole block to paste"
  cp "$D/pasted" "$(HOOKF)"
  g checkout -q -b spec-1/x; commit_bad; hold_lock spec-1/x
  try_push "$D/repo" origin spec-1/x; refused; has "$REFUSED"
  g rm -q bad-x.md; g commit -qm fixed; hold_lock spec-2/other
  try_push "$D/repo" origin spec-1/x; refused; has "$LOCKED"
  [ ! -e "$D/own-lines-ran" ] || note_fail "the hook's own lines ran after a refusal"
  hold_lock spec-1/x
  try_push "$D/repo" origin spec-1/x; exit_is 0
  [ -e "$D/own-lines-ran" ] || note_fail "the hook's own lines did not run after the allowed push"
  [ -s "$D/git-gave" ] || note_fail "git gave the hook no refs"
  same_file "$D/git-gave" "$D/own-lines-read" "the hook's own lines did not read the refs git gave"
  finish
fi

if run block-still-foreign; then
  begin block-still-foreign; new_repo; QD="$(qdir)"
  { echo '#!/bin/sh'; expected_block "$QD"; echo 'exit 0'; } > "$(HOOKF)"; chmod +x "$(HOOKF)"; cp "$(HOOKF)" "$D/orig"
  run_installer gate;  exit_is 3; same_file "$D/orig" "$(HOOKF)" "the gate installer changed a hook carrying the block"
  run_installer queue; exit_is 3; same_file "$D/orig" "$(HOOKF)" "the queue installer changed a hook carrying the block"
  finish
fi

# A stale block is said out loud: an empty queue, another queue, and two sdd_q= lines.
if run block-stale; then
  begin block-stale; new_repo; QD="$(qdir)"
  for variant in empty other two; do
    case "$variant" in
      empty) { echo '#!/bin/sh'; expected_block ''; } > "$(HOOKF)" ;;
      other) { echo '#!/bin/sh'; expected_block "$D/another queue"; } > "$(HOOKF)" ;;
      two)   { echo '#!/bin/sh'; expected_block "$QD"; printf "sdd_q='%s'\n" "$QD"; } > "$(HOOKF)" ;;
    esac
    chmod +x "$(HOOKF)"; cp "$(HOOKF)" "$D/orig"
    run_installer queue
    exit_is 3; has "$REPLACE"
    [ "$(printed_block)" = "$(expected_block "$QD")" ] || note_fail "$variant: the printed block does not carry the installer's queue"
    case "$variant" in empty) names="no queue" ;; other) names="$D/another queue" ;; two) names="more than one queue" ;; esac
    qi_is "$(expected_qi_foreign "$(HOOKF)" stale "$QD" "$names")" "$variant: the verdict"
    same_file "$D/orig" "$(HOOKF)" "$variant: the hook was changed"
  done
  finish
fi

# Its mirror: a block naming the installer's own queue is current, and the installer says nothing
# that contradicts that.
if run block-current; then
  begin block-current; new_repo; QD="$(qdir)"
  { echo '#!/bin/sh'; expected_block "$QD"; } > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer queue
  exit_is 3; has "$CURRENT"; lacks "must be replaced"; lacks "nothing is enforced"; lacks "nothing enforces it"
  lacks "THE HOOK WAS NOT INSTALLED"; lacks "Paste the block below"
  has "  hook:      $(HOOKF) — LEFT ALONE, it is not ours; its block is current"
  qi_is "$(expected_qi_foreign "$(HOOKF)" current "$QD")" "the verdict on a current block"
  finish
fi

# The gate installer never sets or clears a queue: it keeps the one a block names, and prints an
# empty one for a hook with no block.
if run block-gate-keeps-queue; then
  begin block-gate-keeps-queue; new_repo
  { echo '#!/bin/sh'; expected_block "$D/some queue"; } > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer gate
  exit_is 3; has "$CURRENT"
  [ "$(printed_block)" = "$(expected_block "$D/some queue")" ] || note_fail "the printed block does not keep the block's queue"
  out_is "$(expected_gi_foreign "$(HOOKF)" current "$D/some queue")" "the verdict on a current block"
  foreign_hook > "$(HOOKF)"
  run_installer gate
  [ "$(printed_block)" = "$(expected_block '')" ] || note_fail "the printed block for a hook with no block is not empty-queued"
  out_is "$(expected_gi_foreign "$(HOOKF)" none '')" "the output for a hook with no block"
  finish
fi

# The queue installer's rule for whose hook a dangling symbolic link is: the same as the gate
# installer's. It is left alone, not replaced.
if run queue-dangling-symlink; then
  begin queue-dangling-symlink; new_repo; ln -s "$D/nowhere" "$(HOOKF)"
  run_installer queue; exit_is 3
  has "  hook:      $(HOOKF) — LEFT ALONE, it is a symbolic link to a file that does not exist"
  qi_is "$(expected_qi_dangling "$(HOOKF)" "$D/nowhere")" "the output for a dangling symlink"
  lacks "Paste the block below"
  if [ ! -L "$(HOOKF)" ] || [ -e "$(HOOKF)" ] || [ "$(readlink "$(HOOKF)")" != "$D/nowhere" ]; then
    note_fail "the dangling symlink was changed"
  fi
  finish
fi

# A hook carries the block only when one of its lines is the block's first line: an sdd_q= line on
# its own says nothing about a block, and the queue installer must not give a verdict on one.
if run queue-block-first-line; then
  begin queue-block-first-line; new_repo; QD="$(qdir)"
  printf '#!/bin/sh\nsdd_q='"'"'%s'"'"'\nexit 0\n' "$QD" > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer queue; exit_is 3; lacks "The block in that hook"
  qi_is "$(expected_qi_foreign "$(HOOKF)" none "$QD")" "the output for a hook with no block"
  finish
fi

# The block gives the refs back: a hook's own line after it, which counts the ref lines it reads as
# `git lfs pre-push` reads them, sees as many as git gave, and none when there is nothing to send. A
# failing commit is still refused. Then the hook is run directly with one ref line and no newline.
if run block-gives-refs-back; then
  begin block-gives-refs-back; new_repo; foreign_hook > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer gate; exit_is 3
  { echo '#!/bin/sh'; printf 'cat > "%s"; exec 0< "%s"\n' "$D/git-gave" "$D/git-gave"; printed_block
    printf '%s\n' 'n=0; while read -r l || [ -n "$l" ]; do n=$((n + 1)); done'
    printf 'echo "$n" > "%s"\nexit 0\n' "$D/own-count"; } > "$(HOOKF)"
  g checkout -q -b r1; commit_good r1; g checkout -q -b r2; commit_good r2
  try_push "$D/repo" origin r1 r2; silent
  [ "$(wc -l < "$D/git-gave" | tr -d ' ')" = 2 ] || note_fail "precondition: git did not give the hook two ref lines"
  [ "$(cat "$D/own-count" 2>/dev/null)" = 2 ] || note_fail "the hook's own line read $(cat "$D/own-count" 2>/dev/null) ref line(s), wanted 2"
  rm -f "$D/git-gave" "$D/own-count"
  try_push "$D/repo" origin r1 r2; exit_is 0
  if [ -e "$D/git-gave" ]; then
    [ ! -s "$D/git-gave" ] || note_fail "precondition: git gave refs for a push with nothing to send"
    [ "$(cat "$D/own-count" 2>/dev/null)" = 0 ] || note_fail "the hook's own line read refs on a push with nothing to send"
  fi
  commit_bad; try_push "$D/repo" origin r2; refused; has "$REFUSED"
  g checkout -q r1
  set +e
  ( cd "$D/repo" && printf 'refs/heads/r1 %s refs/heads/r1 %s' "$(g rev-parse r1)" "$ZERO" | env TMPDIR="$CT" sh "$(HOOKF)" origin url ) > /dev/null 2>&1; hrc=$?
  set -e
  [ "$hrc" = 0 ] || note_fail "the hook run directly with an unterminated line exited $hrc"
  [ "$(cat "$D/own-count" 2>/dev/null)" = 1 ] || note_fail "with an unterminated line, the hook's own line read $(cat "$D/own-count" 2>/dev/null) ref line(s), wanted 1"
  finish
fi

# The gate installer's current verdict for a block with no queue: the path a gate-only clone takes
# when a person re-runs the installer after pasting the block it printed.
if run block-gate-current-empty; then
  begin block-gate-current-empty; new_repo
  { echo '#!/bin/sh'; expected_block ''; echo 'exit 0'; } > "$(HOOKF)"; chmod +x "$(HOOKF)"
  run_installer gate; exit_is 3; has "$CURRENT"
  out_is "$(expected_gi_foreign "$(HOOKF)" current '')" "the verdict on a current block with no queue"
  finish
fi

# A block from the commit before the give-back, with git-lfs's line after it: its first line and its
# sdd_q= line are a current block's, but its body is not, and its git-lfs line would read nothing.
# Each installer calls it stale and prints the block and the advice to replace it.
if run block-old-body; then
  begin block-old-body; new_repo; QD="$(qdir)"
  { echo '#!/bin/sh'; old_block ''; echo 'git lfs pre-push "$@"'; } > "$(HOOKF)"; chmod +x "$(HOOKF)"; cp "$(HOOKF)" "$D/orig"
  [ "$(old_block '' | wc -l | tr -d ' ')" = 13 ] || note_fail "precondition: the earlier block is not 13 lines"
  run_installer gate; exit_is 3; lacks "$CURRENT"
  out_is "$(expected_gi_foreign "$(HOOKF)" stale '' 'no queue')" "the gate installer's verdict on an earlier block"
  same_file "$D/orig" "$(HOOKF)" "the gate installer changed the hook"
  { echo '#!/bin/sh'; old_block "$QD"; echo 'git lfs pre-push "$@"'; } > "$(HOOKF)"; cp "$(HOOKF)" "$D/orig"
  run_installer queue; exit_is 3; lacks "$CURRENT"
  qi_is "$(expected_qi_foreign "$(HOOKF)" stale "$QD" "$QD")" "the queue installer's verdict on an earlier block"
  same_file "$D/orig" "$(HOOKF)" "the queue installer changed the hook"
  finish
fi

# With both installed (the queue installer first, then the gate installer, which wrote the wrapper
# last), every reason for a refusal shows in one attempt, and each refusal is its own.
both_fixture() { new_repo; install_queue; place_hook; g checkout -q -b spec-1/x; }

if run both-holder-failing; then
  begin both-holder-failing; both_fixture; commit_bad; hold_lock spec-1/x
  try_push "$D/repo" origin spec-1/x; refused; has "$REFUSED"; lacks "$LOCKED"
  finish
fi

# The queue's hook names the refused branch, which shows it received the ref list after the gate
# had read it.
if run both-nonholder-passing; then
  begin both-nonholder-passing; both_fixture; commit_good; hold_lock spec-2/other
  try_push "$D/repo" origin spec-1/x
  refused; has "$LOCKED"; has "  Refused ref(s): spec-1/x"; lacks "$REFUSED"; lacks "$EXIT2"; lacks "$UNEXPORTED"
  finish
fi

if run both-nonholder-failing; then
  begin both-nonholder-failing; both_fixture; commit_bad; hold_lock spec-2/other
  try_push "$D/repo" origin spec-1/x; refused; has "$REFUSED"; has "$LOCKED"
  finish
fi

if run both-holder-passing; then
  begin both-holder-passing; both_fixture; commit_good; hold_lock spec-1/x
  try_push "$D/repo" origin spec-1/x; silent; reached spec-1/x
  finish
fi

# The two overrides are independent: each skips its own check and nothing else.
if run both-bypasses; then
  begin both-bypasses; both_fixture; commit_bad; hold_lock spec-2/other
  try_push_env "$D/repo" PR_QUEUE_BYPASS=1 origin spec-1/x; refused; has "$REFUSED"
  try_push_env "$D/repo" DOCS_LINT_BYPASS=1 origin spec-1/x; refused; has "$LOCKED"
  finish
fi

# A deleted queue takes its hook with it, and the wrapper's test for it lets the push through; the
# gate still judges.
if run both-queue-deleted; then
  begin both-queue-deleted; both_fixture; rm -rf "$D/queue"
  commit_bad; try_push "$D/repo" origin spec-1/x; refused; has "$REFUSED"
  g checkout -q -b fine main; commit_good fine; try_push "$D/repo" origin fine; silent; reached fine
  finish
fi

# A tree without the gate, with the queue installed by the queue installer alone: the queue's hook
# still decides, and the wrapper prints nothing of its own.
if run queue-tree-without-gate; then
  begin queue-tree-without-gate; new_repo; install_queue
  [ "$qrc" = 0 ] || note_fail "the queue installer exited $qrc"
  g checkout -q -b spec-1/x; g rm -q scripts/hooks/pre-push-gate; commit_good; hold_lock spec-2/other
  try_push "$D/repo" origin spec-1/x
  refused; has "$LOCKED"; lacks "scripts/hooks/pre-push-gate"; lacks "$REFUSED"; lacks "$UNEXPORTED"
  hold_lock spec-1/x
  try_push "$D/repo" origin spec-1/x; silent
  finish
fi

# The gate installer does not consult the queue's lock: it replaces only the wrapper, by rename.
if run install-held-lock; then
  begin install-held-lock; new_repo; install_queue; QD="$(qdir)"; hold_lock spec-1/x
  run_installer gate; exit_is 0; wrapper_lines "$QD"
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

# A FLOOR, NOT AN EXIT CODE. Every mechanical way to lose the corpus (a renamed case, a filter that
# stops matching, a block deleted by a careless edit) ends with fewer cases run and a success line,
# and a green run over less looks exactly like a green run over everything. TWO below the number
# of `if run` blocks this file ships, so adding a case needs no edit here and removing one does: a
# case pruned on purpose is a deliberate lowering in the same change, and two lost by accident red
# the run. Every unfiltered run is held to it; a filtered run only with HOOKS_TEST_FLOOR=1, which
# is how the floor's own probe below shows it fires. When cases are added, re-derive it to two
# below the new count rather than leaving it to go stale under a growing corpus.
CASES_MIN=79
if { [ -z "$FILTER" ] || [ -n "${HOOKS_TEST_FLOOR:-}" ]; } && [ "$((pass + fail))" -lt "$CASES_MIN" ]; then
  echo "hooks-test: only $((pass + fail)) case(s) ran, against a floor of $CASES_MIN. The corpus has shrunk"
  echo "or gone missing; if cases were removed on purpose, lower CASES_MIN in the same change."
  exit 1
fi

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

# run_mutant_installer <mutant dir> <file> <repo> — the mutant's installer in <repo>, its output
# on standard output; the queue installer with its queue inside the mutant's directory.
run_mutant_installer() {
  if [ "$2" = hooks/install.sh ]; then ( cd "$3" && sh "$1/hooks/install.sh" 2>&1 ) || true
  else ( cd "$3" && PR_QUEUE_DIR="$1/artifact-queue" sh "$1/pr-queue/install.sh" '.' 2>&1 ) || true; fi
}

# artifact_parses <kind> <mutant dir> <file> — for a `wrapper` or `block` plant, the artifact the
# mutant installer produces must exist and parse. `sh -n` on an installer does not parse either,
# because both are data in quoted heredocs: a wrapper line that lost a quote leaves the installer
# parsing and the wrapper not, a push through it is refused for a syntax error, and the plant would
# count as broken without its check ever running. An empty artifact is never parsed as nothing.
artifact_parses() {
  case "$1" in
    wrapper)
      A="$2/artifact-wrapper"; rm -rf "$A"; git init -q -b main "$A"
      run_mutant_installer "$2" "$3" "$A" > /dev/null
      if [ ! -s "$A/.git/hooks/pre-push" ]; then echo "the mutant wrote no wrapper to parse"; return 1; fi
      if ! sh -n "$A/.git/hooks/pre-push" 2>/dev/null; then echo "the wrapper the mutant writes does not parse"; return 1; fi ;;
    block)
      A="$2/artifact-block"; rm -rf "$A"; git init -q -b main "$A"
      foreign_hook > "$A/.git/hooks/pre-push"; chmod +x "$A/.git/hooks/pre-push"
      run_mutant_installer "$2" "$3" "$A" | extract_block > "$2/artifact-block.sh"
      if [ "$(sed -n 1p "$2/artifact-block.sh")" != "$BLOCK_TOP" ] ||
         [ "$(sed -n '$p' "$2/artifact-block.sh")" != "$BLOCK_END" ]; then
        echo "the mutant printed no block to parse"; return 1
      fi
      if ! sh -n "$2/artifact-block.sh" 2>/dev/null; then echo "the block the mutant prints does not parse"; return 1; fi ;;
  esac
  return 0
}

# plant <name> <kind> <file under SRC> <sed expression> <case>... — kind is `logic` for an edit to
# a script's own logic, parsed with sh -n; `wrapper` or `block` for an edit to the wrapper or the
# block an installer carries, whose artifact is parsed as well. The kind is declared, not inferred,
# because a logic plant on an installer can rightly stop it from writing a wrapper at all.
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
  if [ "$pkind" != logic ]; then
    if ! why_artifact="$(artifact_parses "$pkind" "$M" "$pfile")"; then plant_fail "$pname" "$why_artifact"; return 0; fi
  fi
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
plant pushed-sha        logic $G 's#^  git read-tree "\$1" &&$#  git read-tree HEAD \&\&#'                                 gate-branch-not-checked-out
plant export-attrs      logic $G 's#^  GIT_WORK_TREE="\$2" git checkout-index -a$#  git checkout-index -a --prefix="$2/"#'     gate-attrs-from-commit
plant export-sparse     logic $G 's#^  git read-tree "\$1" &&$#  GIT_WORK_TREE="$2" git read-tree --reset -u "$1" \&\&#'      gate-sparse-complete
plant export-own-index  logic $G 's#^  GIT_INDEX_FILE="\$3"; export GIT_INDEX_FILE$#  :#'                                  gate-changes-nothing
plant lint-once         logic $G 's#case "\$NL\$shas" in \*"\$NL\$lsha\$NL"\*) ;;#case "$NL$shas" in never) ;;#'    gate-two-refs-one-commit
plant every-branch      logic $G 's#printf "%s%s", sep, \$2; sep = ", "#printf "%s", $2#'                            gate-two-refs-one-commit
plant unterminated-line logic $G 's#^while read -r lref lsha rref _rsha || \[ -n "\${lref:-}" \]; do$#while read -r lref lsha rref _rsha; do#' gate-unterminated-line
plant final-exit        logic $G 's#^\[ "\$refused" -eq 0 \] || exit 1$#[ "$refused" -eq 0 ] || exit 0#'              gate-failing-commit
plant stderr-only       logic $G 's#^  } >&2$#  }#'                                                                    gate-refusals-stderr
plant exit-cleanup      logic $G "s#^trap '\\[ -z \"\\\$SCRATCH\" \\] || rm -rf \"\\\$SCRATCH\"' EXIT\$#trap ':' EXIT#" gate-tmpdir-empty
plant signal-line       logic $G "s#^trap 'exit 1' HUP INT PIPE TERM\$#trap ':' HUP INT PIPE TERM#"                     gate-signals
plant override-line     logic $G 's#^    printf .  Emergency override: DOCS_LINT_BYPASS=1 git push \.\.\.\\n\\n.$#    printf "\\n"#' gate-failing-commit

# The wrapper, in each installer's copy. Each names cases whose fixture runs that installer LAST,
# since the last installer to run is the one whose wrapper is in place.
GI=hooks/install.sh; QI=pr-queue/install.sh
plant wrapper-queue-refs         wrapper $GI 's#^  printf .%s\\n. "\$refs" | "\$Q/pre-push" "\$@" || rc=1$#  "$Q/pre-push" "$@" < /dev/null || rc=1#' both-nonholder-passing
plant wrapper-gate-refs          wrapper $GI 's#^  printf .%s\\n. "\$refs" | sh "\$top/\$GATE" "\$@" || rc=1$#  sh "$top/$GATE" "$@" < /dev/null || rc=1#' install-enforces
plant wrapper-gate-present       wrapper $GI 's#^if \[ -n "\$top" \] && \[ -f "\$top/\$GATE" \]; then$#if [ -n "$top" ]; then#' install-pushing-worktree
plant wrapper-queue-present      wrapper $GI 's#^if \[ -n "\$Q" \] && \[ -x "\$Q/pre-push" \]; then$#if [ -n "$Q" ]; then#' both-queue-deleted
plant wrapper-both-run           wrapper $GI 's#| sh "\$top/\$GATE" "\$@" || rc=1$#| sh "$top/$GATE" "$@" || exit 1#' both-nonholder-failing
plant wrapper-exit               wrapper $GI 's#^exit "\$rc"$#exit 0#' install-enforces
plant queue-wrapper-queue-refs   wrapper $QI 's#^  printf .%s\\n. "\$refs" | "\$Q/pre-push" "\$@" || rc=1$#  "$Q/pre-push" "$@" < /dev/null || rc=1#' queue-tree-without-gate
plant queue-wrapper-gate-present wrapper $QI 's#^if \[ -n "\$top" \] && \[ -f "\$top/\$GATE" \]; then$#if [ -n "$top" ]; then#' queue-tree-without-gate

# The block. block-pasted is built from the queue installer's output, so the first three prove that
# installer's copy; the gate installer's copy is proved by block-printed's comparison with the spec.
plant block-queue-refs           block $QI 's#^  printf .%s\\n. "\$sdd_refs" | "\$sdd_q/pre-push" "\$@" || sdd_rc=1$#  "$sdd_q/pre-push" "$@" < /dev/null || sdd_rc=1#' block-pasted
plant block-gate-refs            block $QI 's#^  printf .%s\\n. "\$sdd_refs" | sh "\$sdd_top/scripts/hooks/pre-push-gate" "\$@" || sdd_rc=1$#  sh "$sdd_top/scripts/hooks/pre-push-gate" "$@" < /dev/null || sdd_rc=1#' block-pasted
plant block-exit                 block $QI 's#^\[ "\$sdd_rc" -eq 0 \] || exit 1$#:#' block-pasted
plant gi-block-queue-refs        block $GI 's#^  printf .%s\\n. "\$sdd_refs" | "\$sdd_q/pre-push" "\$@" || sdd_rc=1$#  "$sdd_q/pre-push" "$@" < /dev/null || sdd_rc=1#' block-printed

# The gate installer.
plant gi-foreign-anywhere   logic $GI 's#^  if sed -n .2p. "\$HOOK" 2>/dev/null | grep -q .^\# PR_QUEUE_WRAPPER.; then$#  if grep -q PR_QUEUE_WRAPPER "$HOOK" 2>/dev/null; then#' install-foreign-hand-marked
plant gi-foreign-any        logic $GI 's#^  if sed -n .2p. "\$HOOK" 2>/dev/null | grep -q .^\# PR_QUEUE_WRAPPER.; then$#  if true; then#' install-foreign-plain
plant gi-relative-hookspath logic $GI 's#^    \*) relative_hooks_path ;;$#    *) HOOKS="$REPO/$HOOKS_CFG" ;;#' install-relative-hookspath
plant gi-keep-queue         logic $GI 's#^if write_wrapper "\$existing_q" "\$hook_tmp" 2>/dev/null; then$#if write_wrapper "" "$hook_tmp" 2>/dev/null; then#' compose-gate-over-queue-wrapper
plant gi-block-queue        logic $GI 's#^    print_block "\$block_q"$#    print_block ""#' block-gate-keeps-queue
plant gi-rename             logic $GI 's#^  mv -f "\$hook_tmp" "\$HOOK" || #  cat "$hook_tmp" > "$HOOK" \&\& rm -f "$hook_tmp" || #' install-rename
plant gi-usage              logic $GI 's#^\[ "\$\#" -eq 0 \] || usage$#:#' install-usage

# The queue installer.
plant qi-foreign-anywhere   logic $QI 's#^  if sed -n .2p. "\$HOOK" 2>/dev/null | grep -q .^\# PR_QUEUE_WRAPPER.; then$#  if grep -q PR_QUEUE_WRAPPER "$HOOK" 2>/dev/null; then#' queue-foreign-hand-marked
plant qi-block-compare      logic $QI 's#^  if \[ "\$block_n" -eq 1 \] && \[ "\$block_line" = "sdd_q=.\$Q." \] && .*; then$#  if true; then#' block-stale
plant qi-different-queue    logic $QI 's#^    if \[ -n "\$existing_q" \] && \[ "\$existing_q" != "\$Q" \]; then$#    if false; then#' compose-different-queue
plant qi-current-quiet      logic $QI 's#^if \[ "\$block_verdict" != current \]; then unenforced=1; fi$#if true; then unenforced=1; fi#' block-current
plant qi-dangling           logic $QI 's#^if \[ "\$hook_status" = installed \] && { \[ -e "\$HOOK" \] || \[ -L "\$HOOK" \]; }; then$#if [ "$hook_status" = installed ] \&\& [ -e "$HOOK" ]; then#' queue-dangling-symlink
plant qi-block-first-line   logic $QI 's#^if \[ "\$hook_status" = blocked \] && grep -qxF "\$BLOCK_FIRST" "\$HOOK" 2>/dev/null; then$#if [ "$hook_status" = blocked ] \&\& grep -qF "sdd_q=" "$HOOK" 2>/dev/null; then#' queue-block-first-line
plant qi-gate-line          logic $QI 's#^              echo "  gate:      scripts/hooks/pre-push-gate, run first, from the worktree a push is made from" ;;$#              : ;;#' compose-queue-over-gate
plant qi-block-gives-back   block $QI 's#^\[ -z "\$sdd_refs" \] || exec 0<<SDD_REFS$#[ -z "$sdd_refs" ] || : 0<<SDD_REFS#' block-pasted

# Added after the execution review: each was a mutant that changed what a person sees and passed
# every case. Each now has the case it names.
plant lint-exit-narrowed    logic $G 's#^    \*) refuse "docs-lint could not run#    2) refuse "docs-lint could not run#'     gate-linter-other-statuses
plant refused-sticky        logic $G 's#^    0) ;;$#    0) refused=0 ;;#'                                                        gate-two-commits-one-failing
plant linter-every-line     logic $G 's#^    1) refuse "\$FAILED" Refused "\$sha" "\$short" "\$(cat "\$SCRATCH/out.\$n")"#    1) refuse "$FAILED" Refused "$sha" "$short" "$(head -1 "$SCRATCH/out.$n")"#' gate-refusal-text
plant commit-advice         logic $G 's#^NOT_COMMITTED=.*#NOT_COMMITTED=""#'                                                         gate-refusal-text
plant not-evidence          logic $G "s#^NOT_EVIDENCE=.*#NOT_EVIDENCE=''#"                                                          gate-refusal-text
plant export-error-shown    logic $G 's#refuse "\$UNEXPORTED" Unchecked "\$sha" "\$short" "\$err" "\$NOT_EVIDENCE"#refuse "$UNEXPORTED" Unchecked "$sha" "$short" "" "$NOT_EVIDENCE"#' gate-refusal-text
plant scratch-no-adopt      logic $G 's#err="\$( (umask 077; mkdir "\$d" \&\& mkdir "\$d/tmp") 2>&1)"#err="$( (umask 077; mkdir -p "$d/tmp") 2>\&1)"#' gate-scratch-safety
plant scratch-umask         logic $G 's#(umask 077; mkdir "\$d"#(mkdir "$d"#'                                                     gate-scratch-safety
plant tmpdir-absolute       logic $G 's#^    case "\$base" in /\*) ;; \*) base="\$PWD/\$base" ;; esac$#    :#'                        gate-relative-tmpdir
plant wrapper-gate-mode     wrapper $GI 's#^if \[ -n "\$top" \] && \[ -f "\$top/\$GATE" \]; then$#if [ -n "$top" ] \&\& [ -x "$top/$GATE" ]; then#' gate-mode-bit-lost
plant wrapper-gate-run-sh   wrapper $GI 's#^  printf .%s\\n. "\$refs" | sh "\$top/\$GATE" "\$@" || rc=1$#  printf "%s\\n" "$refs" | "$top/$GATE" "$@" || rc=1#' gate-mode-bit-lost
plant gi-stale-names        logic $GI 's#block_names="more than one queue"#block_names="no queue"#'                          install-block-stale
plant gi-dangling           logic $GI 's#^if \[ ! -e "\$HOOK" \] && \[ ! -L "\$HOOK" \]; then$#if [ ! -e "$HOOK" ]; then#'             install-dangling-symlink
plant gi-block-gives-back   block $GI 's#^\[ -z "\$sdd_refs" \] || exec 0<<SDD_REFS$#[ -z "$sdd_refs" ] || : 0<<SDD_REFS#'          block-gives-refs-back
plant gi-block-body         logic $GI 's#^    if \[ "\$block_n" -eq 1 \] && \[ "\$(hook_block "\$HOOK")" = "\$(print_block "\$block_q")" \]; then$#    if [ "$block_n" -eq 1 ]; then#' block-old-body
plant qi-block-body         logic $QI 's# && \[ "\$(hook_block "\$HOOK")" = "\$(print_block "\$Q")" \]; then$#; then#'          block-old-body
plant gi-current-empty-text logic $GI 's#^        echo "  It already runs the docs-lint gate through the pasted block."$#        :#'   block-gate-current-empty
plant qi-current-summary    logic $QI 's#LEFT ALONE, it is not ours; its block is current"#LEFT ALONE"#'                 block-current
plant gi-dangling-text      logic $GI 's#^if \[ "\$hook_state" = foreign \] && \[ -L "\$HOOK" \] && \[ ! -e "\$HOOK" \]; then hook_state=dangling; fi$#:#' install-dangling-symlink
plant qi-dangling-text      logic $QI 's#^if \[ "\$hook_status" = blocked \] && \[ -L "\$HOOK" \] && \[ ! -e "\$HOOK" \]; then hook_status=dangling; fi$#:#' queue-dangling-symlink
plant gi-current-quiet      logic $GI 's#^    if \[ "\$block_verdict" = current \]; then$#    if false; then#'                          block-gate-keeps-queue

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

probe plant-wrapper-no-parse "the wrapper the mutant writes does not parse" plant probe-wrapper wrapper $GI 's#^exit "\$rc"$#exit "$rc#' install-enforces
probe plant-block-no-parse   "the block the mutant prints does not parse"   plant probe-block block $QI 's#^\[ "\$sdd_rc" -eq 0 \] || exit 1$#[ "$sdd_rc -eq 0 ] || exit 1#' block-pasted
probe plant-wrapper-empty    "the mutant wrote no wrapper to parse"          plant probe-no-wrapper wrapper $GI 's#^\[ "\$\#" -eq 0 \] || usage$#usage#' install-enforces
probe plant-block-empty      "the mutant printed no block to parse"          plant probe-no-block block $QI 's#^\# --- docs-lint gate and PR queue: pasted by hand#\# --- the gate and the queue: pasted by hand#' block-pasted

P="$WORK/probe-parse-gate"; rm -rf "$P"; mkdir -p "$P"; cp -R "$SRC/hooks" "$SRC/pr-queue" "$P/"
printf 'if then "\n' >> "$P/hooks/pre-push-gate"
probe_run parse-gate "FAIL  scripts/hooks/pre-push-gate does not parse" HOOKS_TEST_SRC="$P" sh "$SELF" gate-empty-stdin
P="$WORK/probe-parse-installer"; rm -rf "$P"; mkdir -p "$P"; cp -R "$SRC/hooks" "$SRC/pr-queue" "$P/"
printf 'if then "\n' >> "$P/hooks/install.sh"
probe_run parse-installer "FAIL  scripts/hooks/install.sh does not parse" HOOKS_TEST_SRC="$P" sh "$SELF" gate-empty-stdin
probe_run filter-no-match "matched no case" sh "$SELF" no-case-is-called-this

# The floor fires on a filtered run held to it, and the same run without the switch passes, so the
# refusal can only have come from the floor.
probe_run floor "against a floor of $CASES_MIN" HOOKS_TEST_FLOOR=1 sh "$SELF" gate-empty-stdin
set +e; env HOOKS_TEST_NO_SWEEP=1 sh "$SELF" gate-empty-stdin > /dev/null 2>&1; frc=$?; set -e
if [ "$frc" -eq 0 ]; then echo "ok    guard floor-unswitched"
else gfail=$((gfail + 1)); echo "FAIL  guard floor-unswitched: the filtered run without HOOKS_TEST_FLOOR exited $frc"; fi

echo "----"
[ "$gfail" -eq 0 ] || { echo "hooks-test: a guard probe failed — a refusal of the sweep's is not firing."; exit 1; }
echo "hooks-test: every guard probe fired for its own reason."
