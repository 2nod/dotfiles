# 日常運用

[コマンド早見表と保存先](../README.md) を入口に、必要なときに `agent-observability-collect --once` を実行し、収集状態、利用の根拠、レビュー候補の順に確認する。

## 収集元を限定する

`~/.config/agent-observability/sources.json` に対象を書けば、指定した保存先だけを読む。
省略したruntimeと空配列は未設定になり、既定の探索先とは混ざらない。

```json
{"codex":["~/.codex/sessions"],"claude-code":["~/.config/claude/projects"],"pi":["~/.pi/agent/sessions"]}
```

`--source auto` はDBがあればnative、なければ旧hook記録を選ぶ。
`--source native` / `--source legacy` で固定できる。DB異常時に旧記録へ自動で切り替えない。

## 収集状態を読む

| 表示 | 意味・対処 |
| --- | --- |
| `available` | 保存済みDBを参照可能。最終収集時刻を確認 |
| `collecting` | 追記・新規ログ・再解析が残っている。手動収集を実行 |
| `partial` | 元ファイルの欠落または読取失敗。対象パスを調べる |
| `issues` / `limitations` | 過去の解析不足。現在の収集異常とは別に根拠を確認 |

収集間隔は利用者が決める。経過時間だけで停止や遅延とは判定しない。
書きかけの最終行は、元ログへの書き込み完了後に再収集する。
元ログを移動しても、取り込み済みコピーの全観測と根拠が一致すれば「別の保存先で根拠を確認」と表示する。
復元不能と調査済みの欠落は、版と理由を明示して履歴化できるが、復旧済みとは扱わない。
条件と保存契約は [収集設計](../../docs/design/agent-usage-ingestion.md) を参照する。

## 保持期間の整理

```sh
agent-observability-collect --prune-days 30 --dry-run
agent-observability-collect --prune-days 30
```

実行時刻から30日前（UTC・秒単位）より古いobservationsを削除し、VACUUMとWAL checkpointで空き領域を回収する。
この操作はログを収集しない。`--once` / `--sources` との併用は拒否する。
JSONには適用期限、対象件数、実行後は削除件数とDB・WALの合計bytesを返す。
読取中の別プロセスがあればWALの縮小が保留され、`wal_checkpoint_busy` がtrueになる。読取終了後に再実行できる。

元ログ、filesの読取位置・parser状態、issues、レビュー、評価成果物は削除しない。
整理済み期限をDBへ保存し、以後の追記・新規ログ・再解析でも期限より古い観測は保存しない。
期限は戻さないため、後から大きい日数を指定しても削除済み観測は復元されない。期限を進めるには再度整理を実行する。
期間をまたぐ作業は開始記録などが欠ける場合がある。

収集と同じwriter lockを使い、競合時は変更せず失敗する。`--dry-run` はDBを変更・作成しない。
削除はtransactionで確定してからVACUUMする。容量不足などでVACUUMが失敗しても削除は確定済みで、同じ操作を再実行できる。
保持するparser状態などの容量は残るため、DB全体が指定日数に比例して縮むとは限らない。

## 利用の根拠を読む

```sh
agent-observability-analyze-usage --days 30 --limit 10
agent-observability-analyze-usage --days 30 --skill skill-maintenance --limit 5
```

`collection` で稼働、`coverage` で観測期間、`data_quality` で版や検証根拠の不足を確認する。
新形式の利用回数は読取を確認できた作業だけを数え、指定・要求だけの記録を分ける。
未観測を未使用と断定せず、catalog外の名前は過去名・runtime固有名・誤検出を確認する。

`cohorts` はskill・runtime・モデル・観測版別の集計。欠けた版を現在のファイルから補わない。
複数skillの併用成果を一つへ帰属させず、`work_verification` をタスク完了やskill効果へ読み替えない。
`review_candidates` は失敗・未確認を優先する。`--limit` は表示件数だけに適用される。
エラーと制限は理由別の全件数・先頭50件を返し、`--all-errors` で全参照を出す。
根拠は元ログのpath・行・SHA-256から確認する。期間外に開始した作業にも `missing_turn_start` が付き得る。

## レビューとケース設計を保存する

```sh
agent-observability-analyze-usage --days 30 --prepare-cases
agent-observability-analyze-usage --days 30 --case-proposal CANDIDATE_ID
agent-observability-analyze-usage --review-template WORK_ID > /tmp/work-review.json
# 元の依頼・成果物・traceを読み、レビュー票を記入する
agent-observability-analyze-usage --save-review /tmp/work-review.json
```

候補はskillと観測パターンごとにまとめる。同じ原因や既存ケースとの重複を自動判定したものではない。
未確認・再確認の最新3作業と、確認済みの最新3作業を分けて表示する。
保存後に開き直すと次の未確認作業へ進み、全件確認済みなら `observations` は空になる。
`missing_scenarios` はreadyな定義の不足だけを示す。ケース読取失敗時は `null` とする。

| 項目 | 記入内容 |
| --- | --- |
| `reviewer` | AIか人か、レビュー者名 |
| `conversation_evidence` | request / resultの根拠。絶対path・line・sha256 |
| `assessment` | 実作業か評価準備か、適用の妥当性、寄与と代替説明 |
| `result` | 終了時の成果と未完了。復旧はrecovered、外部待ちはblocked、根拠不足はinsufficient_evidence |
| `design` | reuse_case / add_case / no_case / needs_evidence、理由と次の作業 |

本文や秘密情報を転記しない。追加の文脈行は、収集済みログの同じ作業に帰属するものだけを使う。
別作業や独立した成果物ファイルは `conversation_evidence` へ入れない。
ケースの再利用・新設には問題、期待挙動、`case.path`、`case.contract_version`、`case.verification_evidence` を記入する。
verifierは未修正の失敗、最小修正と別解の成功、dry-runを確認する。

`expected_review_version` は編集しない。競合で保存を拒否されたら新しい票を別ファイルへ出し、訂正内容を統合する。
観測・引用文脈・ケースが変わると再確認に戻るが、元のレビューは保持される。
`--prepare-cases` は候補一覧だけを更新し、記入済みレビューを上書きしない。
候補作成・レビュー保存は有料比較、品質採点、採否変更を起動しない。

## 画面を読む

`agent-observability-report --page usage|evals|skills` は3ページを更新し、選んだページを開く。

| ページ | 内容 |
| --- | --- |
| `report.html` | 現行スキルの区分・配置・有効な判断、全期間のラウンド状態と次の作業 |
| `usage.html` | 直近30日の利用履歴と作業検証（`--days` で変更） |
| `evals.html` | 全期間の検証レポートと、指定期間のケース比較・参考検証 |

未採点を失敗へ、未計測を0へ変換しない。参考検証を比較判定・採否へ混ぜない。
削除済みスキルのラウンドは表示対象外だが、元記録は削除しない。
採否はdecidedの判断だけを根拠とし、競合する判断は要確認とする。
配置のhash一致は全エージェントの読み込み成功を保証しない。

3ページは同じ証拠snapshotから生成し、件数・区分・内部リンク・集計の一致を検査してから保存する。
不整合時は既存HTMLを更新しない。保存はファイル単位の置換で、3ページ全体のtransactionではない。
`--preview-dir <directory>` で同じ検証済みページをプレビューへ保存できる。
