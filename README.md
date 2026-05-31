# 🌊 Watashimori (渡し守)

**A tiny, cross-OS git lock that serializes concurrent writers — so multiple processes, machines, or AI agents never deadlock or corrupt the same repository.**

> *Watashimori* (渡し守) is the Japanese ferryman who takes travelers across a river **one boat at a time**. That is exactly what this tool does for your `.git`.

No daemon, no dependencies. Two small scripts (PowerShell + Bash) that share one atomic lock.

---

## The problem

When more than one writer commits to the **same git repository** at the same time, git's own index/HEAD locks were never meant to coordinate across *separate processes on different operating systems*. You get:

- `fatal: Unable to create '.git/index.lock': File exists` — a crashed writer left a stale lock and everything wedges.
- Half-written objects (`tmp_obj_*`), `HEAD.lock`, corrupted refs.
- Silent deadlocks that only surface hours later.

This is increasingly common with:

- **AI coding agents** committing on their own schedule (Claude Code, Cursor, etc.).
- **Cron / scheduled jobs** auto-committing while you're also working.
- **A Windows machine + a Linux CI runner / sandbox** writing one mounted repo.

`git worktree` solves *branch* isolation, not *same-branch concurrent writers*. Watashimori does the latter.

## What it does

All writers funnel through one **atomic `mkdir` lock** (`<repo>/.locks/git-write.lockd`). Whoever holds it commits; everyone else waits their turn. Because both scripts use the **same lock directory** on a shared/mounted filesystem, a Windows writer and a Linux writer are mutually excluded too.

- 🔒 **Serializes** all `add` / `commit` / `push` so no two writers enter `.git` at once.
- 🩹 **Self-heals** stale locks (a holder that died is stolen after a timeout) and stale `index.lock` / `HEAD.lock` (only when no `git` process is running).
- ⏭️ **Skips safely** during an in-progress `rebase` / `merge` (never commits mid-operation).
- ⬆️ **Push is opt-in** and only pushes when you're actually on the expected branch.
- 🧹 Never commits its own lock/log artifacts (defensive `reset` on `.locks/`).

## Install

Copy the script(s) into your repo (or anywhere on PATH). Add `.locks/` to your `.gitignore`.

```
your-repo/
  .locks/            # gitignored — lock + log live here
  watashimori.ps1    # Windows side
  watashimori.sh     # Linux / macOS side
```

## Usage

**Windows (PowerShell):**

```powershell
# commit everything, no push
.\watashimori.ps1 -RepoPath C:\path\to\repo -Message "my commit"

# stage specific paths and push
.\watashimori.ps1 -RepoPath C:\path\to\repo -AddSpec "src/a.txt src/b.txt" -Message "update" -Push
```

**Linux / macOS (Bash):**

```bash
# commit everything, no push
bash watashimori.sh --repo /path/to/repo -m "my commit"

# stage specific paths and push
bash watashimori.sh --repo /path/to/repo --add "src/a.txt src/b.txt" -m "update" --push
```

The two scripts are interoperable: point both at the same repo and they take turns through the same lock.

### Options

| PowerShell | Bash | default | meaning |
|---|---|---|---|
| `-RepoPath` | `--repo` | (required) | path to the git repo |
| `-Message` | `-m` / `--message` | auto | commit message (auto-generated if omitted) |
| `-AddSpec` | `--add` | `-A` | `-A` for everything, or space-separated paths |
| `-Push` | `--push` | off | push to origin after committing |
| `-Branch` | `--branch` | `main` | only push when HEAD is on this branch |
| `-LockTimeoutSec` | — | 120 | give up acquiring the lock after N seconds |
| `-StaleLockSec` | — | 180 | steal a lock older than N seconds (holder presumed dead) |

Exit codes: `0` ok · `1` lock timeout · `2` not a git repo.

## How it works

1. **Acquire** — `mkdir .locks/git-write.lockd` is atomic on every OS and on shared/mounted filesystems, so exactly one writer wins. Losers retry with backoff until `LockTimeout`.
2. **Steal-if-stale** — if the lock dir is older than `StaleLock` seconds, the holder is presumed dead and the lock is reclaimed (prevents permanent wedging from a crash).
3. **Heal** — clears leftover `index.lock` / `HEAD.lock` / `maintenance.lock`, but only when no `git` process is running.
4. **Commit (and optionally push)** inside the lock, then **release** (release is guaranteed via `finally` / `trap EXIT`).

## Provenance

Watashimori runs in production on **Hagumiba's `hq` automation** (an hourly auto-commit task plus several writers) since 2026-05 — it's the lock that keeps that repo from deadlocking when chats, cron, and a Linux sandbox all touch it. We built it because we kept corrupting our own repos; we're sharing the part that fixed it.

## License

[MIT](./LICENSE) © 2026 Hagumiba (Yasuhiro Nishimoto)

---

🌊 **A Hagumiba tool** — [Hagumiba（育み場）](https://hagumiba.com) is a research circle exploring what humans and AI can create and run together.
