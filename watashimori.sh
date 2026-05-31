#!/usr/bin/env bash
# watashimori.sh -- serialized git commit+push wrapper (Linux side).
#
# Watashimori (Japanese: the ferryman who takes travelers across one boat at a time).
# Uses the SAME mkdir-based lock dir as watashimori.ps1 (<repo>/.locks/git-write.lockd),
# so the Linux side and Windows writers serialize on the same repo.
# mkdir is atomic on a shared/mounted filesystem -> cross-OS mutual exclusion.
#
# Usage: watashimori.sh --repo <path> [-m "msg"] [--add "-A"|paths] [--push] [--branch main]
# exit: 0 ok / 1 lock timeout / 2 not a repo

set -u
REPO=""; MSG=""; ADDSPEC="-A"; PUSH=0; BRANCH="main"
LOCK_TIMEOUT=120; STALE_LOCK=180

while [ $# -gt 0 ]; do
  case "$1" in
    --repo)    REPO="$2"; shift 2;;
    -m|--message) MSG="$2"; shift 2;;
    --add)     ADDSPEC="$2"; shift 2;;
    --push)    PUSH=1; shift;;
    --branch)  BRANCH="$2"; shift 2;;
    *) shift;;
  esac
done

[ -z "$REPO" ] && { echo "ERROR: --repo required"; exit 2; }
[ -d "$REPO/.git" ] || { echo "ERROR: not a git repo: $REPO"; exit 2; }

LOCKDIR="$REPO/.locks/git-write.lockd"
# log lives inside .locks/ (gitignored) so it never pollutes the repo it commits
LOG="$REPO/.locks/watashimori.log"
log(){ echo "$(date '+%Y-%m-%d %H:%M:%S') | [sh pid=$$] $1" | tee -a "$LOG" >/dev/null; echo "$1"; }

mkdir -p "$REPO/.locks" 2>/dev/null

acquire(){
  local deadline=$(( $(date +%s) + LOCK_TIMEOUT ))
  local delay=1
  while true; do
    if mkdir "$LOCKDIR" 2>/dev/null; then
      echo "host=$(hostname) pid=$$ os=linux at=$(date -Iseconds)" > "$LOCKDIR/holder.txt" 2>/dev/null
      return 0
    fi
    if [ -d "$LOCKDIR" ]; then
      local mt; mt=$(stat -c %Y "$LOCKDIR" 2>/dev/null || echo 0)
      local age=$(( $(date +%s) - mt ))
      if [ "$age" -gt "$STALE_LOCK" ]; then
        log "stealing stale lock (age ${age}s)"
        rm -rf "$LOCKDIR"; continue
      fi
    fi
    [ "$(date +%s)" -gt "$deadline" ] && { log "lock acquire TIMEOUT"; return 1; }
    sleep "$delay"; [ "$delay" -lt 3 ] && delay=$((delay+1))
  done
}
release(){ rm -rf "$LOCKDIR" 2>/dev/null; }

# skip if a rebase/merge is in progress (committing mid-operation would corrupt it)
if [ -d "$REPO/.git/rebase-merge" ] || [ -d "$REPO/.git/rebase-apply" ] || [ -f "$REPO/.git/MERGE_HEAD" ]; then
  log "rebase/merge in progress, skipping watashimori"; exit 0
fi

acquire || { log "ABORT: could not acquire write lock"; exit 1; }
trap release EXIT

cd "$REPO" || { log "cd failed"; exit 2; }

# heal stale git locks only if no git process running
if ! pgrep -x git >/dev/null 2>&1; then
  for f in HEAD.lock index.lock; do
    if [ -f "$REPO/.git/$f" ]; then
      find "$REPO/.git/$f" -mmin +1 -delete 2>/dev/null && log "healed stale $f"
    fi
  done
  rm -f "$REPO/.git/objects/maintenance.lock" 2>/dev/null
fi

if [ -z "$(git status --porcelain 2>/dev/null)" ]; then
  log "clean, nothing to commit"; exit 0
fi

if [ "$ADDSPEC" = "-A" ]; then git add -A; else git add $ADDSPEC; fi
# defensive: never commit our own lock/log artifacts even if the repo forgot to gitignore .locks/
git reset -q -- .locks >/dev/null 2>&1
[ -z "$MSG" ] && MSG="watashimori: $(date '+%Y-%m-%d %H:%M')"
if git commit -m "$MSG" >/dev/null 2>&1; then
  log "committed: $MSG"
  if [ "$PUSH" = "1" ]; then
    cur=$(git symbolic-ref --short HEAD 2>/dev/null)
    if [ "$cur" = "$BRANCH" ]; then
      if git push origin "$BRANCH" >/dev/null 2>&1; then log "pushed origin/$BRANCH"; else log "push FAILED (local commit kept)"; fi
    else
      log "not on $BRANCH (on $cur), skip push"
    fi
  fi
else
  log "commit failed or nothing staged"
fi
exit 0
