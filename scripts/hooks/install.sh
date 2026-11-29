#!/bin/sh
# install.sh — install the docs-lint pre-push gate in this clone. Run by a person, once per clone,
# from anywhere inside the checkout:
#
#   sh scripts/hooks/install.sh
#
# It writes one file, the hooks directory's `pre-push`: a small wrapper that runs
# scripts/hooks/pre-push-gate from the worktree a push is made from (when that tree has one), and
# then the PR queue's hook when a queue is installed and still present. Linked worktrees share the
# common git directory's hooks, so one install covers every worktree of the clone. The wrapper is
# the same text whichever installer wrote it (scripts/pr-queue/install.sh writes it too, from its
# own copy), so installing the gate over a queue keeps the queue, installing the queue over the
# gate keeps the gate, and the order does not matter.
#
# WHOSE HOOK IS THIS? A `pre-push` is this template's wrapper when its SECOND line begins with
# `# PR_QUEUE_WRAPPER`, and only then. The marker anywhere else does not make a file ours: the
# queue installer once advised a line ending in that marker for a hook of the user's own, and a
# rule that found the marker anywhere took such a hook for a wrapper and replaced it, the user's
# own lines with it. A hook that is not ours is LEFT ALONE (exit 3), and the installer prints a
# block for a person to paste into it instead.
#
# This installer never sets or clears a queue. A wrapper it upgrades keeps the queue it names, in
# whichever generation of wrapper that queue was written: a single-quoted Q= line, a bare Q= line,
# or, in the oldest, only the exec line. It does not consult the queue's lock, because it replaces
# only the wrapper, by rename, and a push already running keeps the file it started with.
#
# A RELATIVE core.hooksPath is refused: git resolves it against whichever worktree the hook runs
# from, so a wrapper written under the main worktree fires there and nowhere else, and every linked
# worktree pushes unchecked while the install looks healthy. The remedy is an absolute path.
#
# The wrapper is written BESIDE its destination and renamed into place: a truncating write leaves a
# zero-byte hook for a moment, and a zero-byte hook exits 0. An installer stopped between the write
# and the rename can leave that one temporary file behind; git never runs it. This script sets no
# signal handler on purpose: scripts/signal-test.sh would then run its opening lines inside the
# real checkout, and an installer must never run there unasked.
#
# EXIT: 0 the wrapper is in place (written, upgraded, or already current) · 1 could not install,
#       nothing changed: not inside a checkout, core.hooksPath is relative, or the hooks directory
#       could not be written · 2 usage: an argument was given · 3 a pre-push that is not this
#       template's wrapper occupies the path; left alone.
# POSIX sh; needs git.

set -eu

usage() {
  echo "usage: sh scripts/hooks/install.sh   (no arguments; run by a person, once per clone)" >&2
  exit 2
}
[ "$#" -eq 0 ] || usage

git rev-parse --git-dir >/dev/null 2>&1 || { echo "error: run this from inside the checkout" >&2; exit 1; }

# The MAIN worktree, whichever worktree this was run from: core.hooksPath is read from it, and a
# relative common git directory is resolved against it.
REPO="$(git worktree list --porcelain | sed -n '1s/^worktree //p')"
[ -n "$REPO" ] && [ -d "$REPO" ] || { echo "error: could not locate the main worktree" >&2; exit 1; }

relative_hooks_path() {
  echo "error: core.hooksPath is relative ($HOOKS_CFG), so the gate was NOT installed." >&2
  echo "       git resolves a relative hooks path against the root of whichever worktree the hook" >&2
  echo "       runs from, so a wrapper there would fire in the main worktree only and every linked" >&2
  echo "       worktree would push unchecked. Nothing was written. Make the path absolute and re-run:" >&2
  echo >&2
  echo "         git config core.hooksPath \"$REPO/$HOOKS_CFG\"" >&2
  echo >&2
  exit 1
}
# Read as a PATH, the way git itself reads this key: a value written `~/hooks` is expanded to the
# home directory. Read raw it looks relative, and the refusal below would advise a path under the
# checkout that does not exist. (`--type` needs git 2.18 or later.)
HOOKS_CFG="$(git -C "$REPO" config --type=path --get core.hooksPath || true)"
if [ -n "$HOOKS_CFG" ]; then
  case "$HOOKS_CFG" in
    /*) HOOKS="$HOOKS_CFG" ;;
    *) relative_hooks_path ;;
  esac
else
  HOOKS="$(git -C "$REPO" rev-parse --git-common-dir)/hooks"
  case "$HOOKS" in /*) ;; *) HOOKS="$REPO/$HOOKS" ;; esac
fi
HOOK="$HOOKS/pre-push"

unwritable() {
  echo "error: $HOOK could not be written, so the gate was NOT installed." >&2
  echo "       Fix the permissions on $HOOKS and re-run. Nothing was changed." >&2
  exit 1
}

# write_wrapper <queue directory, or empty> <destination> — the wrapper, byte for byte the text
# scripts/pr-queue/install.sh writes. Each installer carries its own copy, because the queue
# corpus's sweep runs a copy of that installer with no neighbouring file to read; what holds the
# two equal is the corpus case that compares the wrappers they write. The second, third and fourth
# lines are contract: the marker is the file's identity, Q= names the queue (SINGLE quotes, so a
# path with a space stays one word), and GATE= says this generation runs the gate. The gate is
# tested with -f and run with sh, so a tree that lost the file's mode bit still runs it; the
# queue's hook keeps its -x test, which is what lets a push through once the queue is gone. Both
# read the pushed refs from standard input, so the wrapper reads them once and gives each the whole
# list, and both always run, so one attempt shows every reason for a refusal.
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
# byte for byte the text scripts/pr-queue/install.sh prints. It reads standard input once, gives
# the gate and the queue's hook the whole ref list each, and fails the push when either refuses.
# Then it gives the same refs back on standard input, so the hook's own lines after it (git-lfs's
# `git lfs pre-push`, say) read them as git gave them instead of reading nothing and doing nothing.
# It carries no marker, so the identity rule never takes a hook carrying it for a wrapper.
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

# read_queue <wrapper> — the queue a wrapper of ours names, empty for none. The value is
# single-quoted in the current and previous generations and was bare before that, so either quote
# is stripped; the oldest generation named its queue only on its exec line.
read_queue() {
  rq="$(sed -n 's/^Q=//p' "$1" 2>/dev/null | head -1)"
  rq="${rq#\'}"; rq="${rq%\'}"
  rq="${rq#\"}"; rq="${rq%\"}"
  if [ -z "$rq" ]; then
    rq="$(sed -n 's/^\[ -x "\(.*\)\/pre-push" \] && exec .*/\1/p' "$1" 2>/dev/null | head -1)"
  fi
  printf '%s' "$rq"
}

# Whose hook, in three answers: absent, ours, or foreign (an empty file included).
existing_q=""
hook_state=foreign
if [ ! -e "$HOOK" ] && [ ! -L "$HOOK" ]; then
  hook_state=absent
else
  if sed -n '2p' "$HOOK" 2>/dev/null | grep -q '^# PR_QUEUE_WRAPPER'; then
    hook_state=ours
    existing_q="$(read_queue "$HOOK")"
  fi
fi
# A symbolic link to a file that does not exist is left alone too, but saying so is what helps: it
# is not a hook to paste into (appending to it creates the target without its executable bit).
if [ "$hook_state" = foreign ] && [ -L "$HOOK" ] && [ ! -e "$HOOK" ]; then hook_state=dangling; fi

if [ "$hook_state" = dangling ]; then
  echo "  hook:   $HOOK — LEFT ALONE, it is a symbolic link to a file that does not exist"
  {
    echo
    echo "THE HOOK WAS NOT INSTALLED — $HOOK is a symbolic link to $(readlink "$HOOK" 2>/dev/null), which does not exist."
    echo "  It was left alone. Remove the link and run this installer again, and it installs the wrapper:"
    echo "      rm \"$HOOK\""
    echo "      sh scripts/hooks/install.sh"
  } >&2
  exit 3
fi

if [ "$hook_state" = foreign ]; then
  # What it says about a block already in the hook. This installer has no queue of its own and
  # never sets or clears one, so a block is current when it has exactly one sdd_q= line, whatever
  # queue that line names, and is otherwise the block this installer prints for that queue, line
  # for line. The block printed below carries that same queue.
  block_verdict=none; block_q=""
  if grep -qxF "$BLOCK_FIRST" "$HOOK" 2>/dev/null; then
    block_n="$(grep -c '^sdd_q=' "$HOOK" 2>/dev/null || true)"
    if [ "$block_n" -eq 1 ]; then
      block_q="$(sed -n 's/^sdd_q=//p' "$HOOK")"
      block_q="${block_q#\'}"; block_q="${block_q%\'}"
    fi
    if [ "$block_n" -eq 1 ] && [ "$(hook_block "$HOOK")" = "$(print_block "$block_q")" ]; then
      block_verdict=current
    else
      block_verdict=stale
      if [ "$block_n" -eq 0 ]; then block_names="no queue"; elif [ "$block_n" -gt 1 ]; then block_names="more than one queue"; else block_names="${block_q:-no queue}"; fi
    fi
  fi
  if [ "$block_verdict" = current ]; then
    echo "  hook:   $HOOK — LEFT ALONE, it is not ours; its block is current"
  else
    echo "  hook:   $HOOK — LEFT ALONE, it is not ours"
  fi
  {
    echo
    if [ "$block_verdict" = current ]; then
      # Nothing to do: saying the hook was not installed, and how to paste a block already there,
      # would contradict the verdict. Exit 3 still says the hook is not this template's.
      echo "The hook at $HOOK is not this template's wrapper and was left alone."
      echo "  The block in that hook is current."
      if [ -n "$block_q" ]; then
        echo "  It already runs the docs-lint gate, and the PR queue's hook at $block_q, through the pasted block."
      else
        echo "  It already runs the docs-lint gate through the pasted block."
      fi
      echo "  The block this installer prints, for comparison:"
    else
    echo "THE HOOK WAS NOT INSTALLED — $HOOK already exists and is not this template's wrapper."
    case "$block_verdict" in
      stale)   echo "  The block in that hook must be replaced whole with the block printed below."
               echo "      It names: $block_names" ;;
      none)    echo "  The docs-lint gate does not run for pushes from this clone until the block below is in that hook." ;;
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
    print_block "$block_q"
    echo
  } >&2
  exit 3
fi

# Ours or absent: write beside the destination, then rename. The write always happens, so a wrapper
# that lost its executable bit gets it back, and it is TESTED rather than left to `set -e`, so an
# unwritable hooks directory says so instead of dying mid-way.
mkdir -p "$HOOKS" 2>/dev/null || unwritable
hook_tmp="$HOOK.pre-push-gate.$$"
if write_wrapper "$existing_q" "$hook_tmp" 2>/dev/null; then
  chmod +x "$hook_tmp" || { rm -f "$hook_tmp"; unwritable; }
  mv -f "$hook_tmp" "$HOOK" || { rm -f "$hook_tmp"; unwritable; }
else
  rm -f "$hook_tmp"
  unwritable
fi

echo "Pre-push gate installed."
echo "  hook:   $HOOK"
echo "  gate:   scripts/hooks/pre-push-gate, run from the worktree a push is made from"
if [ -n "$existing_q" ]; then echo "  queue:  $existing_q"; else echo "  queue:  none"; fi
