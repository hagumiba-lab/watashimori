# watashimori.ps1 -- serialized, self-healing git commit+push wrapper (Windows side).
#
# Watashimori (Japanese: the ferryman who takes travelers across one boat at a time).
# Cross-OS coordination: a mkdir-based file lock under <repo>/.locks/ serializes
# ALL writers (Windows processes/cron via this .ps1, and a Linux side -- CI runner,
# sandbox, or second machine -- via watashimori.sh) on the SAME repo, so no two
# writers enter .git concurrently. That prevents stale-lock / index.lock / tmp_obj
# corruption when multiple processes or agents commit to one repo.
#
# ASCII-only. exit codes: 0 ok / 1 lock timeout / 2 not a repo.
param(
    [Parameter(Mandatory=$true)][string]$RepoPath,
    [string]$Message = "",
    [string]$AddSpec = "-A",
    [switch]$Push,
    [string]$Branch = "main",
    [int]$LockTimeoutSec = 120,   # give up acquiring after this
    [int]$StaleLockSec = 180,     # steal a lock older than this (holder presumed dead)
    [switch]$Quiet
)

$ErrorActionPreference = "Continue"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

# log lives inside .locks/ (gitignored) so it never pollutes the repo it commits
$lockBase = Join-Path $RepoPath ".locks"
if (-not (Test-Path $lockBase)) { New-Item -ItemType Directory -Path $lockBase -Force | Out-Null }
$script:LogFile = Join-Path $lockBase "watashimori.log"
function Log($msg) {
    $ts = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    $line = "$ts | [PS pid=$PID] $msg"
    if (-not $Quiet) { Write-Host $line }
    try { Add-Content -Path $script:LogFile -Value $line -Encoding UTF8 } catch {}
}

$lockDir  = Join-Path $RepoPath ".locks\git-write.lockd"
$lockMeta = Join-Path $lockDir "holder.txt"

function Try-AcquireLock {
    $parent = Split-Path $lockDir -Parent
    if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    $deadline = (Get-Date).AddSeconds($LockTimeoutSec)
    $delayMs = 100
    while ($true) {
        try {
            New-Item -ItemType Directory -Path $lockDir -ErrorAction Stop | Out-Null
            Set-Content -Path $lockMeta -Value ("host=$env:COMPUTERNAME pid=$PID os=windows at=" + (Get-Date -Format "o")) -Encoding UTF8 -ErrorAction SilentlyContinue
            return $true
        } catch {
            if (Test-Path $lockDir) {
                $age = ((Get-Date) - (Get-Item $lockDir).LastWriteTime).TotalSeconds
                if ($age -gt $StaleLockSec) {
                    Log ("stealing stale lock (age " + [int]$age + "s > " + $StaleLockSec + "s)")
                    Remove-Item -Path $lockDir -Recurse -Force -ErrorAction SilentlyContinue
                    continue
                }
            }
            if ((Get-Date) -gt $deadline) { Log "lock acquire TIMEOUT"; return $false }
            Start-Sleep -Milliseconds $delayMs
            $delayMs = [Math]::Min($delayMs * 2, 3000)
        }
    }
}

function Release-Lock { Remove-Item -Path $lockDir -Recurse -Force -ErrorAction SilentlyContinue }

function Heal-StaleGitLocks {
    if (Get-Process git -ErrorAction SilentlyContinue) { return }  # only heal when no git running
    $gitDir = Join-Path $RepoPath ".git"
    foreach ($f in @("HEAD.lock","index.lock")) {
        $p = Join-Path $gitDir $f
        if (Test-Path $p) {
            $age = ((Get-Date) - (Get-Item $p).LastWriteTime).TotalSeconds
            if ($age -gt 60) { Remove-Item $p -Force -ErrorAction SilentlyContinue; Log ("healed stale $f (age " + [int]$age + "s)") }
        }
    }
    $ml = Join-Path $gitDir "objects\maintenance.lock"
    if (Test-Path $ml) { Remove-Item $ml -Force -ErrorAction SilentlyContinue }
}

# --- main ---
if (-not (Test-Path (Join-Path $RepoPath ".git"))) { Log "ERROR: not a git repo: $RepoPath"; exit 2 }

# skip if a rebase/merge is in progress (committing mid-operation would corrupt the operation)
$gd = Join-Path $RepoPath ".git"
if ((Test-Path (Join-Path $gd "rebase-merge")) -or (Test-Path (Join-Path $gd "rebase-apply")) -or (Test-Path (Join-Path $gd "MERGE_HEAD"))) {
    Log "rebase/merge in progress, skipping watashimori"; exit 0
}

$exitCode = 0
if (-not (Try-AcquireLock)) { Log "ABORT: could not acquire write lock"; exit 1 }
try {
    Heal-StaleGitLocks
    Push-Location $RepoPath
    try {
        $status = & git status --porcelain 2>$null
        if (-not $status) {
            Log "clean, nothing to commit"
        } else {
            if ($AddSpec -eq "-A") { & git add -A 2>&1 | Out-Null }
            else {
                # split on whitespace so multiple paths (e.g. "post.mdx topic-pool.md") each get staged
                # (PowerShell would otherwise pass "a b" as a single literal filename)
                $specs = $AddSpec -split '\s+' | Where-Object { $_ -ne '' }
                & git add @specs 2>&1 | Out-Null
            }
            # defensive: never commit our own lock/log artifacts even if the repo forgot to gitignore .locks/
            & git reset -q -- .locks 2>&1 | Out-Null

            $msg = $Message
            if (-not $msg) {
                $count = (($status -split "`r?`n" | Where-Object { $_ -ne '' }) | Measure-Object).Count
                $msg = "watashimori: $count files (" + (Get-Date -Format 'yyyy-MM-dd HH:mm') + ")"
            }
            & git commit -m $msg 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Log "commit failed or nothing staged"
            } else {
                Log "committed: $msg"
                if ($Push) {
                    $cur = (& git symbolic-ref --short HEAD 2>$null)
                    if ($cur) { $cur = $cur.Trim() }
                    if ($cur -eq $Branch) {
                        & git push origin $Branch 2>&1 | Out-Null
                        if ($LASTEXITCODE -eq 0) { Log "pushed to origin/$Branch" } else { Log "push FAILED (committed locally)" }
                    } else { Log "not on $Branch (on $cur), skip push" }
                }
            }
        }
    } finally { Pop-Location }
} finally {
    Release-Lock
}
exit $exitCode
