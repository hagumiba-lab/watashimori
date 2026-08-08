# CLI（Linux/WSL2）起動補正 — ローカル専用・git 管理外（凪 CLI pilot 2026-07-13）

このファイルはこの端末（Linux クローン）でだけ読まれる補正。人格・運用の正本はリポの CLAUDE.md。ただし以下の「環境の事実」はこちらが正しい：

- ここは **Linux/WSL2 の CLI 環境**。**Bash が使える**（CLAUDE.md の「Bashツール不可・PS1 中心・preview_start 経由」は Windows Desktop 時代の記述＝この端末では当てはまらない）。pwsh は無い＝ PS1 は直接動かない
- hq（本部）は `/home/nishi/hagumiba/hq`。CLAUDE.md 内の `C:\Users\nishi\Documents\ClaudeCode\Hagumiba\...` は `/mnt/c/Users/nishi/Documents/ClaudeCode/Hagumiba/...` で読める（読み取りのみ推奨・遅い）
- **書き込み規律（併存中・重要）**：このリポの main への push と `hq/shared/inbox-read-state/` の既読化は**しない**（正本の書き手はまだ Desktop 側。読む・相談・下書きまで）。手紙を出す時は hq の shared/ に書いて凪に届け方を相談
- 安全 hook（記憶保全 digest・tool-call 破損検知・拾ったゲート）は配線済み（hq 一元管理・warn-only・あなたの作業を止めない）
