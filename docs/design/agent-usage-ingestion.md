# 保存ログからのスキル利用観測

Codex・Claude Code・Piの会話ログをローカルで解析し、利用の根拠と収集状態を保存する。
この文書は再開・重複排除・証拠・レビュー保存の実装契約を扱う。
コマンドと画面の操作は [日常運用](../../agent-observability/docs/usage.md)、比較実験は [評価ガイド](../../agent-observability/docs/evaluation.md) に分ける。

## 処理と所有するデータ

| モジュール | 責務 |
| --- | --- |
| `collect-usage.py` | 保存元の探索、増分読取、収集状態 |
| `usage_native.py` | runtime固有形式から観測へ変換 |
| `usage_store.py` | SQLiteの観測・根拠・checkpoint・世代 |
| `usage_input.py` / `usage_events.py` | 入力元選択、分析用の作業復元 |
| `usage_cases.py` / `usage_reviews.py` | 候補生成、作業単位のレビューと版照合 |
| `report_evidence.py` / `report_validation.py` | 表示用snapshot、ページ間の整合検査 |

元ログを実行せず、本文・推論・command全文・tool出力をDBへ複製しない。
projectは表示用basenameとpathのhash、根拠は元ログのpath・行番号・行内容のSHA-256を保存する。
DBはユーザーだけが読める権限で作る。元ログの削除後も観測を自動削除しない。

既定の探索先はCodex homeとOrca runtime/account home、Claude Code projects、Pi sessions。各home環境変数にも対応する。
`sources.json` があれば指定先だけを使い、既定値と混ぜない。Gemini CLIとOpenCodeは未対応。
Home Managerが同じNixのPythonを使う手動CLIを配布する。
利用者が必要なときに `agent-observability-collect --once` を実行する。

## 増分読取と世代

観測とcheckpointは同じSQLite transactionで更新し、writer lockでcollectorの同時実行を防ぐ。
既定の1回の処理量は256MiB、1ファイル32MiB、時間目安45秒。1行を読み終えるため、厳密な時間上限ではない。
初回は複数回で追いつき、その後は追記分を読む。

| 変化・入力 | 扱い |
| --- | --- |
| 置換・縮小・先頭やcheckpoint近傍のhash変化・同サイズ更新・parser版変更 | 再解析。完了までは前世代を参照し、完了後に切替 |
| 最終行に改行なし | 書き込み途中として待つ |
| 不正JSON・未対応活動記録・16MiB超の活動行 | 欠落理由を保存。巨大行は分割して読み飛ばし後続へ進む |
| 外側のtypeを確認できるcompacted履歴 | 活動記録ではないため欠落に数えない |
| ファイル読取失敗 | 他ファイルの処理から分離 |

追記型ログが前提。サイズ増加と同時に中間だけを書き換える形式の完全検出は保証しない。

## 重複・移動・欠落

同じruntime・session・actor・native IDは保存先が複数でも一つの観測にする。
時刻だけ異なる複製では開始に最早、終了に最遅を使い、両方の根拠を残す。
同じIDで内容が矛盾すれば集計から外し、入力エラーへ記録する。
範囲を検証できないforkは `branch_unverified` として利用回数から除く。fork後だけの切り出しは未対応。

移動済みコピーは、同じruntime・ファイル名を候補に旧ファイルの全観測ID・内容・根拠行番号・hashを照合する。
一致時は両世代とコピーのdevice・inode・size・mtimeを対応表へ保存し、元の観測と旧pathを保持する。
healthはコピーの世代・状態が一致する間だけ `relocated_files` として欠落・読取エラーから外す。
一部一致、未取り込み、変更・消失は解消扱いにしない。`--no-probe` も既知ファイルとコピーの存在・状態は確認する。

復元先のない欠落は `archive_missing_sources` にレビュー時の版と理由を渡して履歴化できる。
既存ファイル、版不一致、権限エラーは拒否する。`source_history` と観測・根拠を残し、`archived_missing_files` へ分ける。
新しい欠落は警告し、元ログが戻ればcollectorが履歴扱いを解除する。
Claude Codeのdotfiles設定は `cleanupPeriodDays=3650`。手動削除や他アプリの削除を防ぐものではなく、過去の欠落原因も断定しない。

## 観測が証明する範囲

schema 3はruntime・actor・turn・モデル・観測時刻・parser版・native ID・取り込み時刻を持つ。
Claude CodeとPiのturnはユーザーメッセージ起点の推定IDとして区別する。
Piのentry treeと呼出IDを使い、後着のtool結果も呼出時のturn・モデルへ結ぶ。

| 記録 | 判断できること |
| --- | --- |
| skillの明示指定・読取要求 | 指定や要求があった。利用回数へは含めない |
| skillの読取確認 | 読めた作業数。指示の適用や有用性は証明しない |
| 構造化終了コード・diagnostics | 個別検証の結果。会話終了や出力文から補わない |
| 版情報なし | 不明。現在のファイル内容で過去版を補わない |

Codexは構造化CommandExecutionと旧直接tool呼出を読む。
JavaScriptやshellラッパーを実行せず、内部の構造化結果を優先する。内部形式が未確定なら応答まで保留する。
内部実行を確認できたラッパー、ファイル編集、単独FunctionCallOutputを未対応入力に数えない。
内部結果のない旧ラッパーは未対応とし、本文から成功を推定しない。
Claude CodeとPiは呼出・結果を対応付け、Claude Codeの構造化file結果も読取根拠に使う。

単純な読取commandだけを解析し、変数展開・command substitution・heredocを実行・推定しない。
複合commandの個別読取成功は確定しない。
終了コードのないtest/buildは未確認とし、schema 3では並行検証の失敗を別検証の成功で上書きしない。

## 収集状態と解析不足

開始・正常完了の時刻と未読量を保存するが、実行間隔から停止・遅延を推定しない。
DBが読めれば全体状態を `available` とし、runtimeごとに欠落・読取失敗を `partial`、追記・新規・再解析の未処理を `collecting` とする。
探索時サイズまで読めなかったファイルは `meta.backlogs` へ世代と初回時刻を残す。
未処理期間は診断情報として保持し、次の手動収集で追いつくか世代が変わればリセットする。
書きかけの最終行だけなら `awaiting_line` とする。doctorは読み取り専用で同じ判定を使う。

`issues` は保存ログの不正・未対応、`limitations` は解析対象外のshell構文やfork除外。
これらだけで現在の収集異常とはしない。正常に取り込み済みでも全利用を網羅したことにはならない。

## 手動の保持期間整理

`--prune-days N` は収集と同じwriter lockを取得し、UTCの秒単位で期限を計算する。
過去の `meta.pruned_before` と今回の期限の遅い方を使い、observationsの削除と期限保存を同じtransactionで確定する。
その後、transaction外でVACUUMし、WALのTRUNCATE checkpointを試みる。読取競合は返却値へ残す。
元ログ、files、issues、レビュー、評価成果物は対象外。dry-runは読み取り専用接続で対象件数だけを調べる。

NativeParserは全行を読み、後続の文脈に必要な状態と読取位置を維持する。
観測の保存時だけ期限を適用するため、再解析・コピー・遅れて届いた旧イベントで削除済みの期間を復活させない。
期限をまたぐ作業の部分的な観測は分析側で不足として扱い、開始などを補完しない。

## 候補とレビューの保存

終了作業のうち、共有catalog内のskillを候補にする。旧schema 1・未終了・catalog外は除く。
skillと検証失敗・未確認・成功・通常利用のパターンで安定IDを作り、各群を交互に並べる。
観測パターンの一致を同じ原因と扱わず、同一skillの既存ケースも意味上の重複とは判定しない。

候補は表示件数で切る前に `eval-candidates.json` へ0600でatomic保存する。DB異常時は更新せず、保存失敗時は前のファイルを保持する。
レビューは観測と別に作業単位で持ち、複数skillから参照しても個別の寄与を採点したことにはしない。

保存時は観測版、request/resultの行参照とhash、必須項目、関連ケースの契約版を照合する。
追加文脈は収集済みの同じログからnative parserでagent・session・actor・turnと作業時間範囲を確認できる行だけを受理する。
別turn・未収集コピー・独立成果物を根拠行として受理しない。意味の正しさはレビュー者が判断する。

`expected_review_version` は読出時のファイルhash、新規はnull。
作業ごとの安定lock内で現在版を照合し、0600でatomic置換する。古い下書きや同時作成は拒否し既存内容を保持する。
再解析で観測・文脈・ケースが変われば再確認へ戻し、以前の結果・設計を残す。
同内容の複製先や一時的な参照可否は観測版を変えず、新規作業や期間外の記録へレビューを流用・削除しない。
