# Agent の指示をどこで管理するか

どのプロジェクトでも適用したい個人の方針は、対象 runtime の指示ファイルに短く書く。プロジェクトの操作手順はそのリポジトリの規約・運用資料を参照する。外部 Skill の本文と pstack の配布物には書き足さない。

| 対象 | 正本 | 読み込み先と反映 |
| --- | --- | --- |
| Codex | [codex/AGENTS.md](../../codex/AGENTS.md) | [Home Manager](../../nix/modules/home/programs/agents/codex.nix) が `~/.codex/AGENTS.md` を正本にリンクする |
| Orca | アカウントごとの Codex home | 上記と同じファイルを参照するか個別に確認する。rules の配布だけでは指示の一致は分からない |
| Claude Code | [claude/CLAUDE.md](../../claude/CLAUDE.md) | [配布設定](../../nix/modules/home/programs/agents/claude-code/default.nix) で Omarchy は `~/.claude/CLAUDE.md`、それ以外は `$XDG_CONFIG_HOME/claude/CLAUDE.md`（通常は `~/.config/claude/CLAUDE.md`）を正本にリンクする。アカウント切り替え時は参照先を確認する |
| Pi | [pi/AGENTS.md](../../pi/AGENTS.md)・[pi/system-append.md](../../pi/system-append.md) | [配布設定](../../nix/modules/home/programs/agents/pi.nix) で `~/.pi/agent/` にリンクする。後者は [fish ラッパー](../../fish/functions/pi.fish) が通常の起動時に追加する |
| OpenCode | [opencode/AGENTS.md](../../opencode/AGENTS.md) | [Home Manager](../../nix/modules/home/programs/agents/opencode.nix) が Nix ストア経由で配置する。正本を変更したら次の反映後に `~/.config/opencode/AGENTS.md` を確認する |

## 変更と確認

1. 個人の指示を試すときは、普段のリンク先に影響しない worktree で候補を作る。
2. 共有する章は対象ファイルに同じ本文を置く。既存のリンクを保つため、配布時の連結や自動上書きは行わない。対象の組み合わせは [一致検査](../../agent-observability/test_instructions.py) で指定する。
3. `python3 -m unittest discover -s agent-observability -p test_instructions.py` を実行する。既存 CI の unittest 探索でも実行する。承認条件・モデル・Skill の呼び方など、指定外の章の差は許容する。
4. 実行時の確認では新しいセッションで対象の版が読み込まれたかを記録する。リポジトリの章の一致、配置先の内容、実際の挙動は別々に判定する。

[実行制限](../../codex/rules/README.md) と [共有 Skill の配布](../../.agents/README.md) はそれぞれの正本で管理する。

試行中の章は一つでも対象に現れたら、対象すべてでの一致を検査する。相談・レビュー・報告の試行対象は表の4種類の指示ファイル、出力量の試行対象は Codex と Claude Code。採用した章は `test_shared_sections` へ移して、全ファイルからの欠落も検出する。
