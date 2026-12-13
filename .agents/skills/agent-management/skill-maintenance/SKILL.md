---
name: skill-maintenance
description: dotfilesの共有skillを作成・削除・更新・installするとき、SOURCE.mdの出典やCodex・Claude Codeへの配布を検証するときに使う。
---

# 共有スキルの保守

dotfilesのrepo rootを確認し、配置と配布先は `.agents/README.md` を読む。
自作は `.agents/skills/<category>/<name>/SKILL.md`、外部由来は `.agents/installed-skills/<category>/<name>/SKILL.md` に置く。
frontmatterには `name` と用途を限定した短い `description` を書き、公開pathを重複させない。

外部スキルの本文・同梱資料はupstreamの内容を保持する。
`SOURCE.md` はrepository、source path、pinned commit、取得元URLの出典専用とする。
追加は `.agents/bin/install-skill --target <category>/<name> --repo <owner>/<repo> --path <source-path>` を使う。

削除・統合時はtrigger cases、eval catalog、専用evalとfixture、agent指示の参照を更新する。
残るevalや評価基盤のテストが共有する入力・verifierは保持する。
repo rootで次を実行する。

```sh
python3 .agents/bin/check-skill-triggers
python3 agent-observability/audit-evals.py --skills
nix flake check
```

新規ファイルをNixで検証する場合は、そのpathだけをstageする。
有料評価・commit・push・runtime配布は依頼された範囲に限る。
比較評価を行う場合だけ `agent-observability/docs/evaluation.md` を読む。

配布する場合は `nix run .#switch -- <profile>` の後、次で名前と同梱内容を照合する。

```sh
python3 .agents/skills/agent-management/skill-maintenance/scripts/check_inventory.py \
  --source .agents/skills --source .agents/installed-skills \
  --target ~/.agents/skills \
  --target ~/.config/claude/skills/dotfiles-shared-skills/skills \
  --target ~/.gemini/config/skills
```

JSONを返す読み取り専用検査。終了コードは一致0、差分1、入力不備2。
未配布ならその旨を報告し、合成入力の成功を実環境の一致と扱わない。
