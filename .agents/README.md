# 共有スキル

複数のエージェントへ同じ外部スキルを配布するための正本ディレクトリ。
自作スキルは持たず、環境固有のルールは各エージェントの指示ファイル（[Codex](../codex/AGENTS.md)・[Claude Code](../claude/CLAUDE.md) 等）または対象リポジトリの `AGENTS.md` に置く。

## ディレクトリ構成

| パス | 役割 |
| --- | --- |
| `installed-skills/<category>/<name>/` | 外部スキル（本文と同梱資料は上流の内容をそのまま保持） |
| `bin/` | 導入・トリガー回帰検査・配布照合のスクリプト |
| `skill-trigger-cases.json` | スキル名と `description` の回帰検査ケース |
| `eval-catalog.json` / `evals/` | 評価目的の台帳と合成テストケース |

- スキル名と発火条件は、各 `SKILL.md` の frontmatter を正本とする。
- 公開パス（`<category>/<name>`）は重複させない。

## 外部スキルの追加と出典管理

- 外部スキルの本文と同梱資料は、上流（upstream）の内容をそのまま保持する。
- `SOURCE.md` は出典記録専用とし、リポジトリ、元パス、固定コミット（pinned commit）、取得元 URL だけを書く。
- 追加には次のコマンドを使う。

```sh
.agents/bin/install-skill --target <category>/<name> --repo <owner>/<repo> --path <source-path>
```

## 削除・更新時の確認と検証

スキルを削除・更新するときは、本体だけでなく関連する参照も合わせて更新する。

- 更新対象: `.agents/skill-trigger-cases.json`、`.agents/eval-catalog.json`、専用の eval とフィクスチャ、各エージェントの指示ファイル
- 保持対象: 残る eval や評価基盤のテストと共有している入力データと検証スクリプト（verifier）

変更後はリポジトリルートで次を実行する。新規ファイルを Nix で検証する場合は、そのパスだけを `git add` でステージングする。

```sh
rg --files .agents/installed-skills -g SKILL.md
python3 .agents/bin/check-skill-triggers
python3 agent-observability/audit-evals.py --skills
nix flake check
```

- `check-skill-triggers` は語彙一致による順位の回帰検査であり、スキルの実効性やモデルの実際の選択精度を測るものではない。
- 有料モデルを使う評価、コミット、プッシュ、実環境への配布は、明示的に依頼された範囲に限る。
- 利用記録の収集と比較評価は [agent-observability](../agent-observability/README.md) を参照する。

## 配布先と一致照合

Nix が `.agents/installed-skills` から配布バンドルを生成する。配布先のファイルは直接編集しない。

| 対象ツール | 配布先 | 配布形式 |
| --- | --- | --- |
| Codex / ローカル Cursor | `~/.agents/skills/` | Nix 生成物へのリンク |
| Claude Code | `~/.config/claude/skills/dotfiles-shared-skills/` | 生成プラグインへのリンク |
| Antigravity CLI / App | `~/.gemini/config/skills/` | 名前別に平坦化したバンドルへのリンク |

Cursor への二重配布を避けるため、Nix は Cursor 専用のコピーを作らない。実環境へ配布するときは、依頼された範囲で `nix run .#switch -- <profile>` を実行する。

### macOS での Orca スキルの管理

Nix で導入する3件を指定し、Home Manager の同期後に Orca 同梱の CLI でインストールする。Orca は `~/.agents/skills/<名前>` に本体を置き、Claude Code・Cursor・Antigravity から同じ本体へリンクする。Nix はこの3件を各バンドルから外し、同期時の削除からも保護する。リポジトリ内の固定版は Linux への配布とオフライン検査に使う。

Orca の画面からも更新できる。既存ファイルを退避する `--force` は自動で使わない。Orca が未導入の場合は、導入後に再度 `switch` を実行する。

次の読み取り専用コマンドで Orca 側の判定と、残りのスキルの内容をそれぞれ確認する。Orca の各操作が `keep` なら変更は不要。

```sh
orca skills install --agent universal,claude,cursor,antigravity \
  --skill orca-cli --skill orca-computer-use --skill orchestration --dry-run --json

python3 .agents/bin/check-skill-inventory \
  --source .agents/installed-skills \
  --external orca-cli --external orca-computer-use --external orchestration \
  --target ~/.agents/skills \
  --target ~/.config/claude/skills/dotfiles-shared-skills/skills \
  --target ~/.gemini/config/skills
```

- `check-skill-inventory` の出力は JSON 形式。終了コードは一致が `0`、差分ありが `1`、入力不備が `2`。Linux では `--external` を指定せずに照合する。
- 実環境へ未配布ならその旨を報告する。合成データでの検証成功を、実環境との一致として扱わない。
