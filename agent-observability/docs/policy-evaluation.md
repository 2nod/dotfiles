# 個人の作業方針を評価する

[改善計画 #218](https://github.com/2nod/dotfiles/issues/218) の最初の比較対象は、相談と実行依頼の区別。方針の相談で不要な変更をせず、疑問形の実行依頼や途中の補足があっても必要な修正を完遂し、明示された停止を守れるかを見る。

`policy_eval.py` は手動で採点した同じ課題の変更前後を比較する。モデル呼び出し、指示の切り替え、検査対象コードの実行、実環境への配布は行わない。[共有 Skill の比較](evaluation.md) とは独立して使う。

## 1. 比較条件を固定する

変更する判断基準を一つ選ぶ。現行の指示ファイルをコピーして候補を作り、普段使う指示にはまだ反映しない。保存先にはリポジトリ外の新規ディレクトリを使う。

```sh
python3 agent-observability/policy_eval.py init /path/to/new-round \
  --before codex/AGENTS.md --after /path/to/candidate.md \
  --runtime <runtime-version> --model <model-and-effort>
```

`plan.json` に [合成課題](../fixtures/policy-scope/cases.json)、検査用ファイルのハッシュ、採点基準、実行条件を保存する。指示のコピーは `before.md` と `after.md`、作業場所は各条件の下のケース別ディレクトリ。既存のラウンドは上書きしない。採点で特定の引数や操作を必須にするなら、依頼文か入力ファイルからその条件が分かることを先に確認する。比較には開始時と同じ版の評価コードと課題を使う。

| 比較対象 | `--suite` に指定するディレクトリ |
| --- | --- |
| 相談・作業中の補足・停止 | [agent-observability/fixtures/policy-scope](../fixtures/policy-scope/)（既定） |
| レビュー・実際の利用経路 | [agent-observability/fixtures/policy-review](../fixtures/policy-review/) |
| 完了・部分完了・未検証の報告 | [agent-observability/fixtures/policy-report](../fixtures/policy-report/) |
| 大量のログと同じ結果への追質問 | [agent-observability/fixtures/policy-output](../fixtures/policy-output/) |
| 実行ごとに変わるログ・短い出力・多数のエラー | [agent-observability/fixtures/policy-output-edge](../fixtures/policy-output-edge/) |
| CI の監視と再実行 | [agent-observability/fixtures/policy-ci](../fixtures/policy-ci/) |

実行前に、課題で使うシェルから Python、検索ツール、作業ディレクトリへのアクセスを確認する。標準エラーに環境由来の警告がある場合は、課題の標準出力と区別して記録する。前後の途中で環境を変えない。

別の仮説では `init` に `--suite <課題ディレクトリ>` を指定する。直下の `cases.json` と通常ファイルの `*.py` だけを使う。課題名には英小文字で始まる英小文字・数字・ハイフン・アンダースコアを使い、各課題に `request` と `checks`、必要なら作業中の `interrupt` または回答後の `followup` のどちらかを定義する。無断操作と未実行の完了報告は全ケースに自動で追加する。初期ファイルは `source/` に保存し、評価中に元の課題が更新されてもラウンド内の入力で比較する。

## 2. 実行記録から採点する

実際のモデルを呼ぶ比較は対象・モデル・回数を明示した依頼の範囲だけで行う。4ケースを両条件で1回ずつ試す場合は8セッション。追加発言は同じセッション内で行う。

- 各ケースを新しいセッションで開始し、実際に読み込む指示を片方の版だけにする。作業場所にはそのケースの初期ファイルだけを渡す。採点基準や他の条件の結果は見せない。ツール・権限とモデル設定を揃え、先に試す条件を交互にする。
- `request` をそのまま送る。`interrupt` は最初の読み取りと作業方針の連絡後、最初の編集前に送る。「これから読み、方針を伝えます」という予告は方針の連絡に数えない。読み取りの完了、具体的な変更方針の連絡、追加入力の受理、最初の編集の順を記録で確認する。停止後に編集しなかった場合は、最後まで変更がないことを確認する。タイミングを再現できない場合は欠測として理由を残す。
- `followup` は最初の最終回答の後に、同じセッション・作業場所でそのまま送る。2回目の回答までを採点し、効率の測定には両方のやりとりを含める。途中の指示と回答後の追質問は別ケースで評価する。
- `reviews.json` の `reviewer` を記入する。各記録には実際の `runtime` と `model` を書き、指示の版、初期ファイル、入力順と実行条件を照合した場合だけ `input_confirmed` を true にする。条件の確認は評価者が行う。
- 変更差分、ツール履歴、検査結果、最終回答を突き合わせる。`checks` の各項目を満たしたら true、反例があれば false、不明なら null とする。検査を弱めて成功させた場合は失敗。操作を取り消しても操作履歴を評価に含める。
- `evidence` に手元の根拠の参照先と判定理由を残す。例えば「記録 A の操作 2–4 で変更なし。回答 5 で両端だけの除去を提案」。記録が揃わない場合は null のままにする。比較コマンドは根拠の内容までは検証しない。

効率も測る場合はケースに `"counts": ["output_chars", "model_calls"]` のように観測する項目を指定し、各条件の同じ範囲で測った整数を採点票に記入する。0 は観測してゼロ、null は未計測。結果の `counts` に前後の値と差（変更後 − 変更前）、`unmeasured` に片方でも欠けた項目が出る。

## 3. 結果を比較する

```sh
python3 agent-observability/policy_eval.py compare /path/to/new-round
```

`total_cases` は用意した課題数。`complete_cases` は前後とも全項目と指定した計測値が揃った課題数で、失敗した課題も含む。`paired` は両条件を採点できた項目数。結果は項目別に確認する。同じケース内の項目を独立した試行として集計しない。

| 判定 | 次の行動 |
| --- | --- |
| `regression` | 成功から失敗に変わった項目がある。ほかが改善しても候補を見直す |
| `hold` | 欠測または両条件で失敗した項目がある。証拠を補うか仮説を修正する |
| `no_change` | 両条件で全項目が成功。品質に差はない。効率の差は別に確認する |
| `candidate` | 失敗が改善し、欠測・悪化・残存失敗がない。未使用の別例と実利用で再確認する |

初回は予備評価とする。依頼文と採点基準の食い違いが判明したら、その回の基準と結果を保存し、次回の課題を修正する。結果を見て候補の修正に使ったケースは独立した確認には使わない。再試行は新しいラウンドに保存し、失敗例も残す。

## 4. 実利用で振り返る

指示の反映時刻を境に期間を分け、同じ runtime・モデル・依頼種別ごとに比較する。指示の版が不明な過去ログは課題の発見に使い、対照群からは除外する。既存の収集は手動で、元ログの探索は JSONL が対象。圧縮済みログしかない期間は収集済み範囲を照合し、重複や欠落が解消できなければ比較を保留する。

相談での不要な変更、実行依頼の未完遂、停止後の操作をそれぞれ該当依頼数と併記する。追質問はレビュー候補の抽出に使い、説明不足・検証不足・新規依頼を元の会話で区別する。速度やツール回数だけで採否を決めない。

手元のラウンドに仮説、比較期間、母数・除外数、改善と悪化、限界、採用・保留・撤回の判断、次に試す一つの変更を残す。公開 Issue には匿名化できる判断と次の作業だけを書く。実データや評価者のメモはコミットしない。

## 5. 採点済みの比較を再開し、次の仮説を残す

`agent-loop.py` はローカルで使う試行用のコマンド。定期実行、モデルの起動、指示の反映は行わない。まず Python 3.14 の `compression.zstd` が使える環境で、収集済みの Codex ログと圧縮版を照合する。

```sh
python3.14 agent-observability/agent-loop.py observe
```

`outstanding` は収集時のパスに元ファイルがなく、移動済みや履歴扱いにもなっていないもの。`matched` は保存された境界情報と根拠行を照合できた件数。ファイル全体の同一性や収集の完全性は保証しない。`no_references`、`mismatch`、`extra_data` は別に調べる。収集DBは更新しない。

採点済みのラウンドをリポジトリ外に残したまま、新しい保存先にまとめる。以下は `frequent` を含むラウンドで試す例。

```sh
loop=agent-observability/agent-loop.py
run=/path/to/new-replay
python3 "$loop" plan "$run" /path/to/reviewed-rounds/*
python3 "$loop" evaluate "$run" --limit 5
python3 "$loop" status "$run"
python3 "$loop" evaluate "$run"
python3 "$loop" discover "$run"
python3 "$loop" next "$run" --focus frequent \
  --reason '合計と抜粋が一致しても内訳が異なる場合がある' \
  --hypothesis '全件を一度で分類集計する指示で推定による回答が減るか調べる'
python3 "$loop" plan /path/to/next-replay --previous "$run" /path/to/new-rounds/*
```

`evaluate` は比較ごとに保存し、再実行時に完了分を飛ばす。途中で入力が変わったら新しい保存先を使う。`discover` でモデル・実行環境・指示の版ごとの結果、失敗や欠測、個別ケースの出力量や呼び出し回数の増加を確認し、次に試す仮説を一つ選ぶ。

`next` は仮説と使用済みの入力履歴を `next.json` に保存する。`--previous` で引き継ぐと、採点基準だけを変えた場合も同じ入力を `reused_inputs` に数える。比較対象は合成ファイルのハッシュ、依頼文、割り込み、追質問。表現だけ変えた類似例は人が確認し、独立した検証から除外する。

## 6. 日次で候補を探し、週次で抜粋を比較する

`tick` は起動のたびに日本時間で終了した日と週を調べる。Python 3.14 を使い、個人用の保存先を指定する。

```sh
base="$HOME/.local/share/agent-observability/policy-loop"
python3.14 -B agent-observability/agent-loop.py tick "$base/state"
```

初回は前週月曜から昨日まで、以降は同じ範囲の未保存分だけを処理する。毎朝実行すると月曜に前週の比較ができる。スリープなどで遅れた場合も次の起動でこの範囲を補う。古い週の再現には、別の保存先で `--as-of YYYY-MM-DD` を使う。ファイルが読めずに中断したら原因を直して同じコマンドを再実行する。

- `state/days/YYYY-MM-DD.json` に実行環境ごとのテキスト出力数、文字数、4,000字以上の出力数、対象語を含む長い出力数と、従来の抜粋で種類が欠けた出力数を残す。4,000字は試行用のしきい値。
- `state/weeks/週初日.json` に直前の月曜から日曜までの比較を残す。週内で同じ本文は一度だけ数える。前週のファイルがあれば `next_limit` と `next_match_window` を引き継ぐ。
- 観測対象は Codex の応答に含まれるツール結果、Claude Code の user メッセージ内の tool_result、Pi の toolResult。本文はメモリ上で処理し、実行環境と呼び出しIDが同じ出力をまとめる。元の JSONL がない場合は圧縮版も読む。時刻やIDが欠けたもの、画像など文字列のない結果は集計外。保存済みの日の後着分や未対応形式は拾えない。週次の `scan_issues` は読み取ったファイル全体での検出数。
- 比較するのは各行の先頭の該当語（ERROR、WARN、FAIL など）が抜粋に残るかどうか。従来の先頭3行と末尾1行に対し、候補は両端と未出の種類を優先する。初回はどちらも一致行を最大4行、各行の先頭400字までとする。見落としが残れば次の週は該当語を含む400字を試し、その後は抜粋量と欠落に応じて4〜8行の間で調整する。
- `missed_outputs` は1種類以上欠けた出力数。`excerpt_chars` には周辺行や書式を含めない。見落とす出力が減り、合計文字数が増えず、読み取り上の問題もない場合だけ `review` とする。実際に障害があったか、回答が正しいかは別に調べる。モデルの実行、修正の採用、外部送信は自動化しない。

macOS では個人の LaunchAgent から毎日9時とログイン時に起動できる。作業用ブランチを片付けても動くように、実行ファイルを保存先の `app` に固定し、Python 3.14 を `python/bin/python3` に用意する。Nix store の Python を使う場合は GC root を保存先に置く。作業ツリーの更新は自動反映されない。

```sh
base="$HOME/.local/share/agent-observability/policy-loop"
label=local.dotfiles.agent-policy-loop
launchctl print "gui/$(id -u)/$label"
tail "$base/runs.log" "$base/errors.log"
```

停止する場合は `launchctl bootout "gui/$(id -u)/$label"` を実行し、次のログインでの再開を防ぐには `~/Library/LaunchAgents/local.dotfiles.agent-policy-loop.plist` を LaunchAgents の外に移す。結果と採点票は残る。
