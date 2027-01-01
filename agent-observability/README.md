# Agent observability

保存済み会話ログから共有スキルの利用を観測し、必要な場合だけ合成ケースで効果を比較する。
日常の集計はローカル処理で、モデルを呼ばない。利用回数や検証成功率だけではスキルの有用性を判断しない。

## 日常コマンド

配布済みCLIを使う。未配布の変更を確認するときは、右列のスクリプトをrepo rootから `python3 agent-observability/<file>` で実行する。

| 目的 | コマンド | スクリプト |
| --- | --- | --- |
| 保存元だけ確認 | `agent-observability-collect --once --dry-run` | `collect-usage.py` |
| 追記を取り込む | `agent-observability-collect --once` | `collect-usage.py` |
| 保存状態を調べる | `agent-observability-doctor` | `doctor.py` |
| 直近の利用を見る | `agent-observability-analyze-usage --days 30` | `analyze-usage.py` |
| レビュー候補を保存 | `agent-observability-analyze-usage --prepare-cases` | `analyze-usage.py` |
| 評価の不足を見る | `agent-observability-audit-evals --skills` | `audit-evals.py` |
| 画面を更新 | `agent-observability-report` | `generate-report.py` |

必要なときに `agent-observability-collect --once` を実行し、Codex・Claude Code・Piのログを増分収集する。
自動収集は行わない。doctorは保存済みDBと元ログの未読・読取失敗・欠落を確認する。
過去の未対応記録は `issues`、解析対象外の構文などは `limitations` に分けて残す。

古い観測を整理する場合は `agent-observability-collect --prune-days 30 --dry-run` で対象を確認する。
削除とVACUUMは `--dry-run` を外して実行する。範囲と再収集の扱いは [保持期間の整理](docs/usage.md#保持期間の整理) を参照する。

## 実行中のログを絞る

`agent-log-summary`（[log-summary.py](log-summary.py)）は標準入力を1回読み、Python の正規表現に一致する行を数える。ログは保存しない。次の例では、エラーの総行数と種類別の行数を同時に集計する。

```sh
agent-log-summary '^ERROR ([^:]+):' < run.log
```

- `matched` は一致行の総数。1行に複数回一致しても1件と数える。種類別の集計は最初のキャプチャを使う。先に現れた8種類までを表示し、残りは `other matches` にまとめる。キャプチャのない分岐や120文字を超える種類名もここに含める。
- `sampled` は抜粋した一致行の数。最初の3件と最後の1件に前後1行を添え、重複する行は1回だけ表示する。行番号は1始まり。1行が400文字を超える場合は末尾の省略を明示する。集計には元の行全体を使う。
- パイプにつなぐ場合は出力元の終了コードも確認する。標準エラーは別に扱う。抜粋に機密情報が含まれる場合は共有前に取り除く。

## 保存先

既定は `~/.local/share/agent-observability/`。`AGENT_OBSERVABILITY_DIR` または対応CLIの `--root` で変更できる。
元ログは各エージェントの保存先に残り、収集DBへ会話本文や秘密情報を複製しない。

| 相対パス | 内容 |
| --- | --- |
| `usage.sqlite3` | 観測・根拠参照・読取位置・収集状態 |
| `eval-candidates.json` | 再生成できるレビュー候補 |
| `case-reviews/` | 作業ごとの結果とケース設計 |
| `usage-reviews/` | 手動で保存する調査票 |
| `eval-loops/` | 比較計画・採点・判断 |
| `eval-results/` / `eval-artifacts/` | 比較結果・合成入力・成果物・trace |
| `report.html` / `usage.html` / `evals.html` | 現行スキルと判断・利用履歴・比較結果 |
| `events/` | 過去のhook記録。native集計と混ぜない |

評価目的は [eval-catalog.json](../.agents/eval-catalog.json)、再利用する合成ケースは [.agents/evals/](../.agents/evals/) が正本。
ローカルの実測・採点・判断を共有台帳へ転記しない。

## 調べたいことから進む

| 調べたいこと | 参照先 |
| --- | --- |
| 収集元の限定、ログの読み方、レビューの保存、画面 | [日常運用](docs/usage.md) |
| 比較計画、隔離環境、実行、採点、採否判断 | [比較評価](docs/evaluation.md) |
| 再開・重複排除・根拠・レビュー競合の実装契約 | [収集設計](../docs/design/agent-usage-ingestion.md) |
| 2026-09-12時点の実験記録 | [過去のチェックポイント](docs/skill-validation-checkpoint.md) |
| スキルの配置・出典・配布 | [共有スキル](../.agents/README.md) |

文書整理、効果の実証、runtime配布は別の完了状態として報告する。
有料評価は対象・モデル・回数を明示した依頼範囲だけで実行する。

## ローカル検証

```sh
python3 .agents/bin/check-skill-triggers
python3 agent-observability/audit-evals.py --skills
python3 -m unittest discover -s agent-observability -p 'test_*.py'
nix flake check
```

通常のテストはモデルを呼ばず、Docker隔離テストをskipする。隔離テストの前提と起動方法は [比較評価](docs/evaluation.md#実行環境) を参照する。
