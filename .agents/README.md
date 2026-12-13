# 共有スキル

複数のエージェントへ同じスキルを配布するための正本。
自作は、この環境固有の契約や専用スクリプトが必要なものだけを残す。

## 置き場所

| 場所 | 用途 |
| --- | --- |
| `skills/<category>/<name>/` | 自作スキル |
| `installed-skills/<category>/<name>/` | 外部スキル。本文・同梱資料はupstreamを保持 |
| `bin/` | install・trigger検査コマンド |
| `skill-trigger-cases.json` | 名前・descriptionの回帰検査 |
| `eval-catalog.json` / `evals/` | 評価目的と合成ケース |

名前と発火条件は各 `SKILL.md` のfrontmatterを正本とする。
外部スキルの出典は各 `SOURCE.md` に記録し、自作と同じ公開pathを使わない。
会話中のルールは [Codex](../codex/AGENTS.md) や [Claude Code](../claude/CLAUDE.md) など、各エージェントの指示に置く。

## 配布先

Nixが両方のスキルディレクトリからbundleを作る。配布先は直接編集しない。

| Reader | 配布先 | 形式 |
| --- | --- | --- |
| Codex / ローカルCursor | `~/.agents/skills/` | Nix生成物へのリンク |
| Claude Code | `~/.config/claude/skills/dotfiles-shared-skills/` | 生成pluginへのリンク |
| Antigravity CLI / App | `~/.gemini/config/skills/` | 名前別に平坦化したbundleへのリンク |

Cursorには重複配布しない。Codexのdotfiles内での二重検出は、Nix設定が正本側のスキルを無効化して防ぐ。
編集だけでは通常利用へ反映されず、配布には明示依頼の範囲で `nix run .#switch -- <profile>` を使う。

## 保守コマンド

repo rootで実行する。

```sh
rg --files .agents/skills .agents/installed-skills -g SKILL.md
python3 .agents/bin/check-skill-triggers
python3 agent-observability/audit-evals.py --skills
nix flake check
```

配置・出典・配布後の照合は [skill-maintenance](skills/agent-management/skill-maintenance/SKILL.md)、
利用記録と比較評価は [agent-observability](../agent-observability/README.md) を参照する。
trigger検査は語彙順位の回帰検査であり、スキルの効果や実際の選択精度は測らない。
