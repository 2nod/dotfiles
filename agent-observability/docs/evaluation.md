# 比較評価

スキルなし・現行・必要なら修正版を同じ合成入力で比較する。
共有台帳は目的と評価設計、ローカルの各ラウンドは実測と判断を管理する。
文書の整理だけなら新規ラウンドや有料評価を必須にしない。

## ケースを用意する

定義は `.agents/evals/*.json`、目的は `.agents/eval-catalog.json` に置く。
`evaluation.status=ready` のケースは `scenario` と目的別 `rubric` を持つ。
`legacy` は個別契約の回帰資料に限り、採否へ使わない。探索実行には `--allow-legacy` が必要。

実案件のコード・prompt・固有名詞・秘密情報をコピーせず、匿名化したfixtureを作る。
通常・境界・非適用を区別し、未修正での失敗、最小修正と別の正解での成功をverifierで確認する。
変更不要のケースでは、正しい出力と誤指摘を区別する検査を用意する。
効果を再現できる新しいパターンだけを追加し、評価run自身から再帰追加しない。

```sh
python3 agent-observability/evaluate-skill.py .agents/evals/purpose-tdd-red-green.json --runs 1 --dry-run
python3 agent-observability/audit-evals.py --skills
```

機械検査は入力保持・成果物・状態遷移などを確認する。意味品質やスキル全体の有用性はrubricで別に評価する。
外部サービス、画像、複数turnが不可欠な目的を、合成入力だけで検証済みとしない。

## 実行環境

Piの認証はホストに置き、read/write/edit/bashとverifierはDockerへ隔離する。
組み込みtoolと通常の追加指示を無効化し、hostのbind mountを使わずfixtureと対象bundleだけをコピーする。
コンテナはnetworkなし、root filesystem読み取り専用、非root、capabilityなし。出力・メモリ・PID・時間に上限を設ける。
verifierは成果物をコピーした別コンテナで実行する。

ローカルDocker、Pi、`isolated_tools.py` に固定されたNodeイメージが必要。自動pullや隔離なしへのfallbackはしない。
固定digestを変更するときは隔離テストを通し、新しい評価条件として扱う。

```sh
SKILL_EVAL_OFFLINE_DOCKER=1 PYTHONPYCACHEPREFIX=/tmp/skill-eval-pycache \
  python3 -m unittest discover -s agent-observability -p 'test_*.py'
```

テストはモデルを呼ばない。通常実行ではDocker隔離テストをskipする。
readはUTF-8テキスト、editは一意な完全一致。skillディレクトリ外の資料は自動コピーしない。

## 計画から判断まで

実験の入口は `skill-loop.py`。新しい保存先で始め、モデル・runtime・変更仮説・測れない範囲を固定する。
以下の例はrepo rootで実行する。`run` はモデルを使うため、対象・モデル・回数が依頼された範囲だけで実行する。

```sh
python3 agent-observability/skill-loop.py init /path/to/new-round --skill skill-maintenance --model <provider/model>
# plan.jsonを記入する
python3 agent-observability/skill-loop.py check /path/to/new-round
python3 agent-observability/skill-loop.py run /path/to/new-round
# 成果物とtraceを採点する
python3 agent-observability/skill-loop.py check /path/to/new-round --stage review
# decision.jsonを記入する
python3 agent-observability/skill-loop.py check /path/to/new-round --stage decision
```

| 計画項目 | 内容 |
| --- | --- |
| `scope` / `reviewer` | 評価範囲と限界、採点者、AI/人、blind/non-blind |
| caseの `alignment` / `verifier_evidence` | 目的との対応、未修正・最小修正・別解の検証証拠 |
| `mode` / `runs` / `max_calls` | screenは予備評価。呼出数はケース数×runs×条件数 |
| `candidate` | 参照資料を含む候補の絶対pathと `tree_version` |
| `diagnosis` | 原因・証拠・変更内容 |
| `script_review` | extract/deferと理由。extract時だけ入出力・失敗・再実行・検証方法 |

初期値はscreen、1反復。screenをkeep/adopt/disableの根拠にしない。
validateには通常・境界・非適用、各3反復以上、独立holdoutを含める。3反復は統計的確証ではない。
結果を見て修正に使ったfixtureはholdoutから外す。
installed skillは利用可否だけを比較し、ローカル候補を付けたり本文を直接修正したりしない。

`max_calls` はその計画の呼出数上限で、金額や他の計画を制御しない。
`started.json` を排他的に作るため同じ保存先の二重実行は拒否する。
中断後も自動再開せず、stderr・部分結果・既消費分を確認して新しい計画に残りを記録する。
開始後に計画を変えるとreview検査は失敗する。

## 入力と証拠

各runでcontrol/treatment/candidateの順序を交代する。
標準入力はDEVNULLとし、課題文・追加システム指示・コマンド・fixtureとbundleのhashを `input.json` へ保存する。
プロバイダ既定のシステム指示全文は保存対象外。
traceの終了済みユーザーメッセージが課題文1件と完全一致しなければ `input_mismatch` とする。

モデル、Pi、bundle、fixture、case、verifier、runnerの版を記録し、条件混在・欠けたペア・重複run・環境エラーを除外する。
依存資料はcaseの `skill_dependencies` に名前とcase基準のディレクトリを明示する。
対象と依存を読み取り専用の兄弟ディレクトリへ置き、controlには両方とも渡さない。依存の変更も条件hashへ含める。

`eval-artifacts/<experiment>/<run>-<variant>/` にbefore/after、changes.diff、trace.jsonl、stderr.txt、case.json、index.html、review.jsonを残す。
verifierより先に成果物を保存し、検査自身の変更をagentの成果として数えない。
生成HTMLはindex上でエスケープして表示する。合成入力の成果物だけを保存し、実案件を持ち込まない。

## 採点とレポート

```sh
python3 agent-observability/skill-loop.py report <round>
python3 agent-observability/skill-loop.py review-template <round> --case <case-id> --run 1 --variant treatment > /tmp/skill-review.json
# reviewer・criterionごとのpass・evidenceを記入する
python3 agent-observability/skill-loop.py review <round> --case <case-id> --run 1 --variant treatment --review-file /tmp/skill-review.json
python3 agent-observability/skill-loop.py check <round> --stage review
```

実際の成果物とtraceを読み、各criterionの真偽と箇所を記す。可能なら条件を伏せて独立に採点する。
未記入・証拠なし・成果物改変・hash不一致は採点待ち。失敗した実行を採点で成功に上書きしない。
レビュー目的なら問題発見・誤指摘・見逃し・不要変更・必要提案を分け、平均で相殺しない。

`review` は空の票を完成させ、記入済み採点を上書きしない。
訂正時は既存review.jsonを明示編集し、理由をevidenceに残してcheckとreportを再実行する。
report.md/html/jsonは保存済みデータから生成し、直接編集しない。plan・review・decisionを直して再生成する。
文章が非空であることや機械ゲート通過は、証拠の意味品質を保証しない。

## 採否と次のラウンド

`decision.json` は `action`（keep/revise/disable/hold/adopt）、reason、evidence、reviewer、limitations、next_checkを持つ。
disableにはalternative、exceptions、rollbackも必要。
adoptには全候補結果の品質合格と現行の失敗改善、または事前指定した効率改善が必要。
`human_review_required` のkeep/adopt/disableは、人のreviewer・evidence・conclusion・action・全artifact_versionsを含む `human_review` を必要とし、AIが代筆しない。

効率だけの改善を採用根拠にする場合は、実行前のplanへ `efficiency` を記録する。
metricはtotal_tokensまたはduration_seconds、minimum_reductionは0より大きく1未満、quality_evidenceとrationaleも記入する。
独立holdoutを含むvalidateで、全比較ペアの現行・候補が品質合格し、各ペアで削減率を達成する必要がある。
平均だけの改善や欠損計測では採用しない。時間はrunner・verifierを含み、tokenは請求額ではない。

```sh
python3 agent-observability/skill-loop.py status <round>
python3 agent-observability/skill-loop.py next <previous-round> --to <new-round> --candidate <candidate/SKILL.md>
```

statusは証拠からneeds-plan / ready / execution-incomplete / needs-review / needs-decision / decidedを返す読み取り専用操作。
execution-incompleteからプロセスの稼働を推測しない。checkは条件充足0、不足1を返す。
nextはreview・decision通過後に新しい保存先を作る。候補なしなら `--candidate` を省く。
親の判断と既使用fixtureのhashを継承し、実測・採点は継承しない。祖先で使ったfixtureをholdoutにできない。
いずれもスキル配置・共有台帳・runtime配布を自動変更しない。

## カタログ選択の評価

`invocation: catalog` は名前・description・pathだけを提示し、本文を読んだか、編集・検証・最終状態を記録する。
explicitの本文注入とは別計画にし、`init --invocation catalog --case <case-id>` で選ぶ。
CodexやPiのnative discovery、description短縮、複数turnはこの隔離実験では測らない。

`behavior` は全条件に同じ期待読取・禁止読取・検証command・最終ファイル内容を適用する。
対象skillの読取自体をcontrolの失敗条件にしない。
検証成功にはPiのtool_execution_start/endを必要とし、変更があるのにtraceがなければ不合格とする。
読取計測を迂回するbashは課題で指定した検証だけに限定する。通常作業のtool制約ではない。
意味品質・質問の妥当性はrubricで別に採点し、未対応traceを推測で成功扱いにしない。
