#!/bin/sh
# install.sh — put the PR queue where several agent sessions can share it, and make it
# enforceable. Run once per checkout, before launching the agents.
#
#   sh scripts/pr-queue/install.sh [branch-regex]
#
# The queue must live OUTSIDE the repo and outside every worktree: a lock inside a worktree is
# invisible to peers, and a lock inside the repo is a file that itself conflicts. So this copies
# queue.sh, pre-push and PROTOCOL.md to a directory under $HOME and writes a .git/hooks/pre-push
# wrapper that runs the copy there, after the docs-lint gate of the worktree a push is made from.
#
# The default location is keyed on the ORIGIN URL, not the directory name, because the invariant
# is about the remote: two checkouts of the same repo must share one queue, and two different
# repos that happen to share a directory name must not. Override with PR_QUEUE_DIR.
#
# THERE IS NO DRY RUN. PR_QUEUE_DIR relocates the queue but not the hook: this still writes
# .git/hooks/pre-push in the checkout it is run from, pointed at whichever queue it just built. A
# scratch run therefore takes the live hook with it — measured by doing exactly that to a live
# repo — so try it in a throwaway clone (`install-test.sh` beside this file does exactly that) and
# read the `hook:` line below to see what was touched. The one guard is below: a wrapper that
# already names a DIFFERENT queue is left alone rather than repointed.
#
# [branch-regex] is the ERE for branches the hook enforces against, and the default is '.' —
# every branch. Narrowing it to a few branch prefixes is the tempting setting and the one that
# breaks: it fails OPEN and says nothing, so the day branch naming moves on the hook stops
# enforcing and still looks installed. The template's previous default, '^spec-', did exactly that
# in both repos that took it: it matched neither `spec/…` nor `docs/…`, installed cleanly, printed
# its pattern, and enforced nothing on any branch anyone pushed. pre-push exempts what cannot open
# a pull request anyway (a non-origin remote, a tag, the trunk from the lock, a deletion from the
# freshness check), which is what makes 'every branch' the honest default rather than a blunt one.
#
# AN EXISTING SETTING IS KEPT when no argument is given, so a widened default does not reach a
# queue that already has one: pass the ERE to re-point it, and the summary says which of the two
# happened. The summary also reports how many of this repo's branches the pattern matches,
# because a narrowed pattern that matches none of them installs cleanly and enforces nothing.
#
# EXIT: 0 installed · 1 could not install (including: a lock is held, or the pattern is blank or
#       not a compilable ERE — refused BEFORE anything is copied, so nothing changed) · 3 queue
#       installed but the hook was NOT — something foreign occupies .git/hooks/pre-push, it points
#       at a different queue and was left alone, the hooks directory could not be written, or
#       core.hooksPath is relative (a wrapper there would not fire in linked worktrees).

set -eu

SRC="$(cd "$(dirname "$0")" && pwd)"

git rev-parse --git-dir >/dev/null 2>&1 || { echo "error: run this from inside the checkout" >&2; exit 1; }

# The MAIN worktree, not whichever linked worktree this was run from: the queue records one
# checkout for its remote checks, and it has to be the one that will still be there tomorrow.
REPO="$(git worktree list --porcelain | sed -n '1s/^worktree //p')"
[ -n "$REPO" ] && [ -d "$REPO" ] || { echo "error: could not locate the main worktree" >&2; exit 1; }

# VALIDATE THE ARGUMENT FIRST, before a directory is made or a file is copied, so that a refusal
# can honestly say nothing changed. A pattern grep cannot compile exempts EVERY branch at runtime
# unless something catches it, and `spec-[` is enough to do it. The hook fails closed on the same
# condition; this refuses to write one at all. It is not a full validation — grep answers "no
# match" rather than "invalid" for a lookaround or a `\d`, and a pattern that matches nothing is
# indistinguishable from a narrow one — which is why `acquire` warns when the branch it is locking
# is outside the pattern, and why the summary below counts. An empty or blank pattern is accepted
# by grep and turns the hook off at its first line, while a later bare install reports it back as
# a deliberate KEPT choice. Refuse it here: "enforce nothing" is a real setting, but it should be
# reached by emptying the file, not by an argument that looks like a pattern.
if [ "$#" -ge 1 ]; then
  if [ -z "$(printf '%s' "$1" | tr -d ' \t')" ]; then
    echo "error: an empty or blank pattern turns the hook off at its first line, and a later" >&2
    echo "       install would report it back as a deliberate choice. Pass '.' for every branch," >&2
    echo "       or empty the queue's enforce-branches by hand if you really mean to enforce nothing." >&2
    echo "       Nothing was changed." >&2
    exit 1
  fi
  probe_rc=0
  printf 'probe\n' | grep -qE "$1" >/dev/null 2>&1 || probe_rc=$?
  if [ "$probe_rc" -gt 1 ]; then
    echo "error: '$1' is not an ERE grep can compile, and a pattern that cannot be evaluated" >&2
    echo "       would exempt every branch. Nothing was changed." >&2
    exit 1
  fi
fi

if [ -n "${PR_QUEUE_DIR:-}" ]; then
  Q="$PR_QUEUE_DIR"
else
  url="$(git -C "$REPO" remote get-url origin 2>/dev/null || echo '')"
  if [ -n "$url" ]; then
    slug="$(printf '%s' "$url" | sed -e 's#^[a-zA-Z+]*://##' -e 's#^[^@/]*@##' -e 's#\.git$##' \
                                     -e 's#[^A-Za-z0-9._-]#-#g')"
  else
    slug="$(basename "$REPO")"
  fi
  Q="$HOME/.claude/pr-queue/$slug"
fi

# Absolutise before anything is compared or written: the guard below is a prefix test, which a
# relative path silently passes, and the same string goes into the hook wrapper — where a
# relative path resolves against whatever directory git happens to run the hook from, leaving a
# healthy-looking queue with no enforcement at all.
mkdir -p "$Q" || { echo "error: could not create $Q" >&2; exit 1; }
Q="$(cd "$Q" && pwd)"

# Outside the repo AND outside every worktree, not just the main one: a queue inside a linked
# worktree is invisible to that worktree's peers, which is the whole failure this avoids.
worktrees="$(git -C "$REPO" worktree list --porcelain | sed -n 's/^worktree //p')"
oldifs="$IFS"; IFS='
'
for wt in $worktrees; do
  case "$Q/" in
    "$wt"/*) echo "error: the queue may not live inside a worktree ($wt)" >&2
             rmdir "$Q" 2>/dev/null || true
             exit 1 ;;
  esac
done
IFS="$oldifs"

MAIN="$(git -C "$REPO" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')"
# origin/HEAD does not exist in a checkout made by `git init` + `git remote add`, and it goes stale
# when the remote renames its default branch. Ask the remote before falling back to a guess: a
# wrong trunk name here is what makes pre-push refuse every push in the repo it was installed for.
# Asked of origin, or of the checkout's only remote when there is no origin — a fork kept as
# `upstream`, say — because a guessed `main` against a `master` remote makes the hook refuse
# every push in that repo with "no branch named main".
if [ -z "$MAIN" ]; then
  if git -C "$REPO" remote get-url origin >/dev/null 2>&1; then ask=origin
  else ask="$(git -C "$REPO" remote | head -1)"; fi
  if [ -n "$ask" ]; then
    MAIN="$(git -C "$REPO" ls-remote --symref "$ask" HEAD 2>/dev/null |
              awk '$1 == "ref:" { sub("^refs/heads/", "", $2); print $2; exit }')"
  fi
fi
[ -n "$MAIN" ] || MAIN=main

# REFUSE TO UPGRADE UNDER A HELD LOCK, before anything is copied. This is the one operation that
# can strand a session with no recovery: the scripts are swapped mid-protocol, and across a change
# to the holder-file format the new ones read every field of the old holder as empty. Measured in
# a consumer, on a generation whose holder format did change under a held lock — the holder's own
# push was refused with `Lock holder: (free)`, its `acquire` said the lock was held by nobody, its
# `release` exited 0 while leaving the lock in place and dropping its ticket, every waiter polled
# forever, and `reap` could not clear it while a PR was open, which a lock holder by definition
# has. The holder format has not changed here, but the swap itself is the hazard (see below):
# waiting is free; that state cost 90 minutes.
if [ -d "$Q/lock" ]; then
  echo "error: the queue at $Q has a lock held:" >&2
  # `>&2` has to come BEFORE `2>/dev/null`, or it duplicates the already-nulled descriptor and the
  # holder — the one fact the operator needs — is printed into nowhere. An `if` rather than
  # `[ -f … ] && …`, because a false test is a non-zero statement and `set -e` would exit on it.
  # `|| true` because sed is the LAST command of this branch: an unreadable holder makes it exit
  # non-zero, `set -e` takes the script out there, and the two lines that say what to do next —
  # the whole point of the refusal — are never printed. BSD sed returns 1 and GNU 2, so the exit
  # code also stops meaning what the header says it means.
  if [ -f "$Q/lock/holder" ]; then sed 's/^/         /' "$Q/lock/holder" >&2 || true; fi
  echo "       Installing now can strand it with no recovery. Wait for the holder to release." >&2
  echo "       If that lock is known dead, remove $Q/lock by hand and say so." >&2
  exit 1
fi

# STAGE, THEN RENAME — never `cp` over a file a peer may be executing. `cp` truncates and rewrites
# the SAME inode, and a shell reads a script incrementally: a peer part-way through `queue.sh` or
# `pre-push` carries on reading at its byte offset into whatever is there now. Measured on this
# script: a peer cut mid-file exits 0 having run only its first half, or dies on a syntax error in
# a line that does not exist in either version. `acquire` between its `mkdir` and its holder write
# leaves a lock directory with no holder — the very "held by nobody" state the check above refuses
# to create. `rename(2)` is atomic and leaves a running process on its old inode, so a peer either
# gets the whole previous file or the whole new one.
#
# The previous copies are kept beside the queue first. A generation that was hand-edited after it
# was deployed exists in no commit, so without this a bad upgrade has nothing to go back to.
STAGE="$Q/.staged.$$"
PREV="$Q/.previous"
rm -rf "$STAGE"; mkdir -p "$STAGE" "$PREV"
for f in queue.sh pre-push PROTOCOL.md; do
  if [ -f "$Q/$f" ]; then cp "$Q/$f" "$PREV/$f"; fi
  cp "$SRC/$f" "$STAGE/$f"
done
if [ -f "$Q/enforce-branches" ]; then cp "$Q/enforce-branches" "$PREV/enforce-branches"; fi
chmod +x "$STAGE/queue.sh" "$STAGE/pre-push"
for f in queue.sh pre-push PROTOCOL.md; do mv -f "$STAGE/$f" "$Q/$f"; done
# `rm -rf`, not `rmdir`: anything left in the staging directory means a move did not happen, and
# failing here under `set -e` would abort AFTER the files were already in place — a half-install
# reported as an error. Clean up unconditionally and let the install stand or fall on its own.
rm -rf "$STAGE"
printf '%s\n' "$REPO" > "$Q/repo"
printf '%s\n' "$MAIN" > "$Q/main-branch"

# An existing pattern is KEPT, never overwritten — a project may have narrowed it deliberately.
# That makes an upgrade the one case where the default does not apply, so the summary below has
# to say which of the two happened: an install that reports "enforcing: <stale pattern>" under the
# word "installed" reads exactly like an install that chose it. (The argument was validated at the
# top, before anything was copied.)
pattern_source=written
if [ "$#" -ge 1 ]; then
  printf '%s\n' "$1" > "$Q/enforce-branches"
elif [ ! -s "$Q/enforce-branches" ]; then
  printf '%s\n' '.' > "$Q/enforce-branches"
else
  pattern_source=kept
fi

# --- the hook wrapper -------------------------------------------------------------------------
# Linked worktrees share the common git dir's hooks, so installing here covers every session on
# the checkout — which is the point, and also why the hook it runs fails open.
#
# The wrapper is also the ONLY place the missing-queue fail-open can live. pre-push sits inside
# the queue directory, so a deleted queue deletes it too and no guard of its own can run; the
# wrapper's `[ -x "$Q/pre-push" ]` test is what actually lets the push through afterwards.
#
# It is ONE wrapper with two things to run: the docs-lint gate (scripts/hooks/pre-push-gate in the
# worktree a push is made from, when that tree has one), then the queue's hook.
# scripts/hooks/install.sh writes the same text from its own copy, so either installer can go first
# and neither loses the other's half. Each installer carries the text itself, because the queue
# corpus's sweep runs a copy of this installer with no neighbouring file to read.
# A RELATIVE core.hooksPath is refused. git resolves it against the root of the worktree the
# hook runs from, so a wrapper written under the main worktree fires there and nowhere else: every
# linked worktree — the agent sessions this queue exists for — pushes unenforced, while the summary
# reports a hook installed. That is the configuration husky and lefthook write, and it was measured
# on a linked worktree: push accepted, no output from the hook at all. The remedy is an absolute
# path, which every worktree resolves to the same file. The value is read as a PATH, the way git
# itself reads this key, so `~/hooks` is expanded to the home directory rather than refused as
# relative with a remedy under the checkout that does not exist. (`--type` needs git 2.18 or later.)
HOOKS_CFG="$(git -C "$REPO" config --type=path --get core.hooksPath || true)"
hooks_relative=0
if [ -n "$HOOKS_CFG" ]; then
  HOOKS="$HOOKS_CFG"
  case "$HOOKS" in /*) ;; *) hooks_relative=1; HOOKS="$REPO/$HOOKS" ;; esac
else
  HOOKS="$(git -C "$REPO" rev-parse --git-common-dir)/hooks"
  case "$HOOKS" in /*) ;; *) HOOKS="$REPO/$HOOKS" ;; esac
fi
HOOK="$HOOKS/pre-push"

# WHOSE HOOK IS THIS? Three answers, and they are not interchangeable.
#
# A file is this template's wrapper when its SECOND line begins with `# PR_QUEUE_WRAPPER`, and only
# then; every generation of wrapper in this repository's history carries the marker there. The
# marker ANYWHERE was the previous rule, and it took a foreign hook for a wrapper once the user had
# added the line this installer used to advise (it ended in the marker), then replaced that hook,
# the user's own lines with it. scripts/hooks/install.sh decides by the same rule.
#
# Only for a wrapper of ours is the queue read, from its `Q=` line rather than by searching for a
# path: searching is wrong in the dangerous direction twice, since a foreign hook that merely
# mentions the directory matches, and so does any queue whose path merely starts with this one.
# A wrapper with an empty `Q=` (the gate alone) is ours with no queue, and is upgraded.
#
# The third answer is the one that matters after an upgrade. Once a wrapper carries the marker, a
# BARE run of this script — which picks its own path from the origin slug — would happily repoint
# the hook at a brand-new empty queue while every session went on using the old one: every push
# refused, against a lock nobody holds, with the real queue's line and log orphaned. So a wrapper
# naming a different queue is REFUSED, not replaced.
existing_q=""
hook_status=installed
[ "$hooks_relative" -eq 0 ] || hook_status=relhooks
if [ "$hook_status" = installed ]; then mkdir -p "$HOOKS"; fi
# A dangling symlink at the path counts as a file that is there: it is not this template's wrapper,
# so it is left alone like any other foreign hook, as scripts/hooks/install.sh leaves it.
if [ "$hook_status" = installed ] && { [ -e "$HOOK" ] || [ -L "$HOOK" ]; }; then
  if sed -n '2p' "$HOOK" 2>/dev/null | grep -q '^# PR_QUEUE_WRAPPER'; then
    existing_q="$(sed -n 's/^Q=//p' "$HOOK" 2>/dev/null | head -1)"
    # The value is single-quoted by the wrapper below and was bare in an earlier generation, so
    # strip either. Reading the quotes as part of the path would make this queue's own wrapper look
    # like a stranger's and refuse to upgrade it.
    existing_q="${existing_q#\'}"; existing_q="${existing_q%\'}"
    existing_q="${existing_q#\"}"; existing_q="${existing_q%\"}"
    # The generation before the Q= line named its queue only on the exec line. Read it from there,
    # or a bare re-install over one of those wrappers — a consumer installed under PR_QUEUE_DIR, say
    # — would pass as "ours" and be repointed at the slug path, orphaning the live queue.
    if [ -z "$existing_q" ]; then
      existing_q="$(sed -n 's/^\[ -x "\(.*\)\/pre-push" \] && exec .*/\1/p' "$HOOK" 2>/dev/null | head -1)"
    fi
    if [ -n "$existing_q" ] && [ "$existing_q" != "$Q" ]; then
      hook_status=other
    fi
  else
    hook_status=blocked
  fi
fi

# A symbolic link to a file that does not exist is left alone too, but saying so is what helps: it
# is not a hook to paste into (appending to it creates the target without its executable bit).
if [ "$hook_status" = blocked ] && [ -L "$HOOK" ] && [ ! -e "$HOOK" ]; then hook_status=dangling; fi

# write_wrapper <queue directory, or empty> <destination> — the wrapper, byte for byte the text
# scripts/hooks/install.sh writes. The second, third and fourth lines are contract: the marker is
# the file's identity, Q= names the queue (SINGLE quotes: a path with a space would otherwise parse
# as an assignment plus a command, and the wrapper would install cleanly and enforce nothing), and
# GATE= says this generation runs the gate. Both the gate and the queue's hook read the pushed refs
# from standard input, so the wrapper reads them once and gives each the whole list, and both
# always run, so one attempt shows every reason for a refusal.
write_wrapper() {
  {
    printf '%s\n' '#!/bin/sh' '# PR_QUEUE_WRAPPER — written by scripts/hooks/install.sh or scripts/pr-queue/install.sh.'
    printf "Q='%s'\n" "$1"
    cat <<'WRAPPER'
GATE='scripts/hooks/pre-push-gate'
refs="$(cat)"
rc=0
top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [ -n "$top" ] && [ -f "$top/$GATE" ]; then
  printf '%s\n' "$refs" | sh "$top/$GATE" "$@" || rc=1
fi
if [ -n "$Q" ] && [ -x "$Q/pre-push" ]; then
  printf '%s\n' "$refs" | "$Q/pre-push" "$@" || rc=1
fi
exit "$rc"
WRAPPER
  } > "$2"
}

# print_block <queue directory, or empty> — the block for a hook of the user's own, at column 0,
# byte for byte the text scripts/hooks/install.sh prints. The line this installer used to advise
# cannot be extended: it ended in `exec`, so nothing after it ran, and anything before it that read
# standard input left the queue's hook with no refs, enforcing nothing and saying nothing. The
# block reads standard input once, gives the gate and the queue's hook the whole ref list each,
# and fails the push when either refuses. Then it gives the same refs back on standard input, so
# the hook's own lines after it (git-lfs's `git lfs pre-push`, say) read them as git gave them. It
# carries no marker, so the rule above never takes a hook carrying it for a wrapper.
BLOCK_FIRST="# --- docs-lint gate and PR queue: pasted by hand from the installer's advice ---"
print_block() {
  cat <<'BLOCK'
# --- docs-lint gate and PR queue: pasted by hand from the installer's advice ---
sdd_refs="$(cat)"
sdd_rc=0
sdd_top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [ -n "$sdd_top" ] && [ -f "$sdd_top/scripts/hooks/pre-push-gate" ]; then
  printf '%s\n' "$sdd_refs" | sh "$sdd_top/scripts/hooks/pre-push-gate" "$@" || sdd_rc=1
fi
BLOCK
  printf "sdd_q='%s'\n" "$1"
  cat <<'BLOCK'
if [ -n "$sdd_q" ] && [ -x "$sdd_q/pre-push" ]; then
  printf '%s\n' "$sdd_refs" | "$sdd_q/pre-push" "$@" || sdd_rc=1
fi
[ "$sdd_rc" -eq 0 ] || exit 1
[ -z "$sdd_refs" ] || exec 0<<SDD_REFS
$sdd_refs
SDD_REFS
# --- end of the pasted block; the pushed refs are on standard input again, and in $sdd_refs ---
BLOCK
}

# hook_block <hook> — the hook's lines from the block's first line through its end line: what a
# person pasted, to compare with what this installer prints. A block from an earlier revision has a
# different body (one with no give-back, say) and is stale, whatever its sdd_q= line says.
hook_block() {
  awk -v first="$BLOCK_FIRST" 'f == 0 && $0 == first { f = 1 } f { print } f && /^# --- end of the pasted block/ { exit }' "$1" 2>/dev/null
}

# A foreign hook that already carries the block is said out loud, because the block's sdd_q= line
# is the only thing that makes it run this queue's hook: a block pasted with an empty or another
# queue runs the gate and enforces no queue, and no push says so. It is current only when the hook
# has exactly one sdd_q= line, that line names this queue, and the rest is the block this installer
# prints, line for line; otherwise it must be replaced whole.
block_verdict=none; block_n=0; block_line=""
if [ "$hook_status" = blocked ] && grep -qxF "$BLOCK_FIRST" "$HOOK" 2>/dev/null; then
  block_n="$(grep -c '^sdd_q=' "$HOOK" 2>/dev/null || true)"
  block_line="$(grep '^sdd_q=' "$HOOK" 2>/dev/null | head -1 || true)"
  if [ "$block_n" -eq 1 ] && [ "$block_line" = "sdd_q='$Q'" ] && [ "$(hook_block "$HOOK")" = "$(print_block "$Q")" ]; then
    block_verdict=current
  else
    block_verdict=stale
  fi
fi
# Whether to say that nothing enforces the queue: not beside a block that is current, or the
# installer would contradict its own verdict.
unenforced=0
if [ "$block_verdict" != current ]; then unenforced=1; fi
if [ "$hook_status" = installed ]; then
  # Written beside and RENAMED, for the reason the queue's own files are: `cat >` truncates the
  # existing inode, and this hook runs on every push. Measured at 300 installs, it is a zero-byte
  # executable for about 1.25% of each one — and a zero-byte hook exits 0, which is a fail-open.
  #
  # The write is also TESTED rather than left to `set -e`. An unwritable hooks directory made the
  # script exit before its summary, reporting "could not install" (1 on BSD, 2 on GNU) about a
  # queue that was fully installed — where the header promises 3, "installed but the hook was NOT".
  hook_tmp="$HOOK.pr-queue.$$"
  if write_wrapper "$Q" "$hook_tmp" 2>/dev/null; then
    chmod +x "$hook_tmp"
    mv -f "$hook_tmp" "$HOOK"
  else
    rm -f "$hook_tmp"
    hook_status=unwritable
  fi
fi

echo "PR queue installed."
echo "  queue:     $Q"
echo "  checkout:  $REPO"
echo "  main:      $MAIN"
# A pattern is only enforcement if it matches the branches this repo actually uses, so say so
# here rather than leaving it to be discovered by a push that should have been refused and was
# not. Counted over local branches other than the trunk; a fresh clone has none of its own, which
# is why the warning is gated on there being some to match.
pat="$(cat "$Q/enforce-branches")"
branches="$(git -C "$REPO" for-each-ref --format='%(refname:short)' refs/heads | grep -vxF "$MAIN" || true)"
total=$(printf '%s' "$branches" | grep -c . || true)
# Three states, and only one of them is a count. An EMPTY pattern is what pre-push tests for
# first and exits on, so it enforces nothing — but an empty ERE matches every line, so counting
# it would report total coverage for the one setting that has none. An INVALID ERE makes grep
# exit 2 with empty output, which would print "( of 12)" and then compare an empty string as an
# integer. Both were live escapes in the first version of this summary. Neither can be WRITTEN by
# this script any more; both can still be KEPT from a file edited by hand, which is why the states
# stay.
# grep exits 2 on an invalid ERE and 1 on a valid one that simply did not match; `|| pat_rc=$?`
# is what keeps `set -e` from aborting on the ordinary no-match case.
pat_rc=0
printf 'x\n' | grep -qE "$pat" >/dev/null 2>&1 || pat_rc=$?
kept_note=""
[ "$pattern_source" = kept ] && kept_note="   <-- KEPT from the previous install, NOT written"
if [ -z "$pat" ]; then
  echo "  enforcing: (empty) — the hook exits before testing any ref, so NOTHING is enforced.$kept_note"
  echo "  WARNING: set a pattern: sh scripts/pr-queue/install.sh '.'   (every branch)"
elif [ "$pat_rc" -gt 1 ]; then
  echo "  enforcing: $pat — NOT A VALID ERE, so the hook refuses every push it judges.$kept_note"
  echo "  WARNING: fix the expression: sh scripts/pr-queue/install.sh '.'   (every branch)"
else
  matched=$(printf '%s' "$branches" | grep -cE "$pat" || true)
  echo "  enforcing: $pat  ($matched of $total local branches besides $MAIN)$kept_note"
  [ "$matched" -eq "$total" ] || echo "             (agent worktree and scratch branches are expected not to match)"
  if [ "$total" -gt 0 ] && [ "$matched" -eq 0 ]; then
    echo "  WARNING: that pattern matches none of them, so the hook will refuse nothing. Re-run with
           the ERE your branches use, or sh scripts/pr-queue/install.sh '.' for every branch."
  fi
fi
[ "$pattern_source" = kept ] && echo "             Pass a regex to change it, e.g.  install.sh '.'  for every branch."
case "$hook_status" in
  installed)  echo "  hook:      $HOOK -> $Q/pre-push"
              echo "  gate:      scripts/hooks/pre-push-gate, run first, from the worktree a push is made from" ;;
  blocked)    if [ "$unenforced" = 1 ]; then
                echo "  hook:      $HOOK — LEFT ALONE, it is not ours; nothing is enforced until the
             block below is added to it by hand"
              else
                echo "  hook:      $HOOK — LEFT ALONE, it is not ours; its block is current"
              fi ;;
  other)      echo "  hook:      $HOOK — LEFT ALONE, it points at a different queue (see below)" ;;
  dangling)   echo "  hook:      $HOOK — LEFT ALONE, it is a symbolic link to a file that does not exist" ;;
  unwritable) echo "  hook:      $HOOK — NOT WRITTEN (see below)" ;;
  relhooks)   echo "  hook:      NOT WRITTEN — core.hooksPath is relative (see below)" ;;
esac
command -v gh >/dev/null 2>&1 || echo "  WARNING: 'gh' not found — the built-in remote checks need it, or install
           your own 'open-prs', 'all-prs' and 'main-green' executables in $Q (see PROTOCOL.md)."
[ -x "$Q/open-prs" ] && echo "  NOTE: an existing 'open-prs' override is in place. It must now exclude DRAFT
        PRs; one written before drafts were exempted will reinstate draft-blocking silently."
echo
echo "Brief each agent with these four commands:"
echo "  $Q/queue.sh ticket  SPEC-XXX"
echo "  $Q/queue.sh turn    SPEC-XXX"
echo "  $Q/queue.sh acquire SPEC-XXX"
echo "  $Q/queue.sh release SPEC-XXX"
echo "Protocol: $Q/PROTOCOL.md"

if [ "$hook_status" = relhooks ]; then
  echo
  echo "⚠️  THE HOOK WAS NOT WRITTEN — core.hooksPath is relative ($HOOKS_CFG)." >&2
  echo "   git resolves a relative hooks path against the root of whichever worktree the hook" >&2
  echo "   runs from, so a wrapper here would fire in the main worktree only and every linked" >&2
  echo "   worktree would push unenforced. The queue at $Q is installed but NOT wired. Make the" >&2
  echo "   path absolute and re-run:" >&2
  echo >&2
  echo "     git config core.hooksPath \"$REPO/$HOOKS_CFG\"" >&2
  echo >&2
  exit 3
fi

if [ "$hook_status" = unwritable ]; then
  echo
  echo "⚠️  THE HOOK WAS NOT WRITTEN — $HOOK could not be created." >&2
  echo "   The queue at $Q is installed and usable, but nothing enforces it." >&2
  echo "   Fix the permissions on that directory and re-run." >&2
  echo >&2
  exit 3
fi

if [ "$hook_status" = other ]; then
  echo
  echo "⚠️  THE HOOK WAS LEFT ALONE — it already points at a DIFFERENT queue:" >&2
  echo "       $existing_q" >&2
  echo "   Repointing it would hand every session on this checkout a queue with none of the" >&2
  echo "   line, lock or log they are using. This queue at $Q is now installed but NOT wired." >&2
  echo "   If you meant to upgrade the queue in use, re-run with PR_QUEUE_DIR=$existing_q." >&2
  echo >&2
  exit 3
fi

if [ "$hook_status" = dangling ]; then
  echo
  {
    echo "⚠️  THE HOOK WAS NOT INSTALLED — $HOOK is a symbolic link to $(readlink "$HOOK" 2>/dev/null), which does not exist."
    echo "   It was left alone. Remove the link and run this installer again, and it installs the wrapper:"
    echo "       rm \"$HOOK\""
    echo "       sh scripts/pr-queue/install.sh"
  } >&2
  exit 3
fi

if [ "$hook_status" = blocked ]; then
  echo
  {
    if [ "$block_verdict" = current ]; then
      # Nothing to do: the headline and the paste advice would contradict the verdict. Exit 3
      # still says the hook is not this template's.
      echo "The hook at $HOOK is not this template's wrapper and was left alone."
      echo "  The block in that hook is current."
      echo "  It already runs the docs-lint gate, and this queue's hook, through the pasted block."
      echo "  The block this installer prints, for comparison:"
    else
    echo "⚠️  THE HOOK WAS NOT INSTALLED — $HOOK already exists and is not ours."
    echo "   The queue works, but nothing enforces it until the block below is in that hook."
    case "$block_verdict" in
      stale)
        echo "  The block in that hook must be replaced whole with the block printed below."
        if [ "$block_n" -gt 1 ]; then names="more than one queue"
        else
          names="${block_line#sdd_q=}"; names="${names#\'}"; names="${names%\'}"
          [ -n "$names" ] || names="no queue"
        fi
        echo "      It names: $names"
        echo "      This installer's queue: $Q" ;;
    esac
    cat <<'ADVICE'
  Paste the block below into that hook, before anything in that hook that reads standard input.
  It reads standard input once and gives the same refs back on standard input, so the hook's own
  lines after it read them as git gave them; they are also in $sdd_refs.
  It replaces any line ending in "# PR_QUEUE_WRAPPER" that an earlier installer advised.
  A hook that already carries this block is current only if it is the block printed below, line
  for line, its sdd_q= line included; otherwise replace the whole block.
ADVICE
    fi
    echo
    print_block "$Q"
    echo
  } >&2
  exit 3
fi
