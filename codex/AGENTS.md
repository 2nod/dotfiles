## UI copy

Avoid unnecessary secondary labels and descriptions. Let the layout do the explaining.

## 画面ロック中の作業

- 同じ結果を確認できる場合は、許可済みの CLI・API・MCP を優先する。Web の動作確認には、利用できれば Playwright などのヘッドレスブラウザを使う。
- `screen_locked` などで画面操作が止まったら、ロックやセキュリティ設定を変えずに代替手段を探す。送信や更新の成否が不明なときは、反映状況を確認できるまで再実行しない。
- 画面操作や本人認証が必要な工程だけを保留し、独立した作業を続ける。最後に、未完了の工程と再開に必要な操作を伝える。

## スキル

- runtimeの一覧とproject docsにある名前・description・pathを使う。明示指定または用途が明確に合う場合だけ、そのturnで適用する。
- 公開名は一覧どおりに使い、plugin namespaceを推測で付けない。本文を読めなければ短く伝え、利用可能な方法で続ける。
- 適用時はスキル名と用途を一行で伝える。複数ある場合は最小限を選び、使用順を示す。
- まず `SKILL.md`、次に作業に必要な参照だけを読む。関連資料を一括で読み込まない。
- 同梱script・template・assetを再利用する。環境別の資料は対象のものだけを選ぶ。
- 適用範囲が判断できない場合だけ確認する。前turnの適用を自動継続しない。

## pstack model overrides

Before using a pstack plugin skill, read `${CODEX_HOME:-$HOME/.codex}/pstack-models.md` if it exists. Use that sheet's role models and `default effort` for pstack agent dispatch. These overrides apply only to pstack; if AGENTS.md also contains pstack model rows, the sheet takes precedence.

Official pstack skills use Cursor tool names and model paths. Map them to the tools available in this Codex session and use the model sheet above. Report unsupported Cursor features instead of passing unsupported fields or model names to tools.

## skill eval case の継続追加

共有 skill を使った実作業の完了時に、その skill の効果または弱点を客観的に再現できる新しいパターンが見つかったら、`~/dotfiles/.agents/evals/` の既存 case を確認する。同等の case がなく、skill の有無で結果が変わり得る決定的 verifier を作れる場合は、ユーザーへの追加確認なしで最小の eval case を追加する。

- 実案件の code、prompt、固有名詞、秘密情報はコピーせず、匿名化した合成 fixture にする。
- network、credential、時刻に依存させない。
- verifier は未修正 fixture で失敗し、期待する最小修正で成功することを確認する。
- `agent-observability-eval <case> --runs 1 --dry-run` まで実行する。有料の比較評価は自動実行しない。
- 安全に縮約できない、客観的 verifier がない、既存 case と重複する場合は追加しない。
- `agent-observability-eval` が起動した評価 run では追加しない。

## 実装・実験レポート

HTMLまたはSite形式の実装・比較実験レポートは、ユーザーが明示的に依頼した場合だけ作る。

- 通常の実装・修正・テスト・実験の依頼だけではHTMLレポートを作らない。
- 必要な検証を行い、結果と未検証事項をチャットで簡潔に伝える。再確認に必要なログを残す。
- 明示依頼で作るレポートと画像は製品リポジトリ外へ保存し、stage・commit・push・PRへ含めない。最終回答に保存先を示す。

## Git のブランチ作成・push・PR 作成

- ブランチ作成前にブランチ名、PR 作成前にタイトルの規約を確認する。リポジトリの `CONTRIBUTING.md`（`docs/` 配下も含む）、PR 作成ガイド、テンプレートなどの明文化された規約を優先する。
- 規約がない項目は、直近のマージ済み PR の慣例に合わせる。慣例もなければ、ブランチ名は `<type>/<開発者名>/<変更内容>`、PR タイトルは `<type>: <概要>` とする。

push・PR 作成はユーザーが明示依頼または承認した範囲で行う。PR 作成の依頼は必要な commit・push の承認を含む。force push・remote branch 削除には、対象と操作への別途明示承認が必要。

## クラウド・外部環境

クラウド・外部環境への書き込みは dev 環境なら可、stg と prod は禁止。どの環境か判断できないときは実行しない。読み取りは可だが Secret・トークンは表示しない。

### Terraform の反映・破棄

- `terraform apply` / `terraform destroy` は、dev と確認できても、実行前に対象と plan の差分をチャットで提示し、その内容へのユーザーの明示承認を待つ。destroy では `terraform plan -destroy` を使う。Secret・トークンを含む値は提示しない。
- backend、provider の接続先 project/account、workspace、適用する変数を照合して対象環境を確認する。workspace 名だけで dev と判断しない。stg/prod・環境不明時は、承認があっても実行しない。
- 承認は提示した対象と plan に限る。対象や plan が変わったら再確認する。一般的な作業依頼やコマンド許可設定の変更を、反映・破棄への承認と解釈しない。
- この手順は保存済み plan の適用、`-auto-approve`、`-chdir`、ラッパーや別の実行ツール経由でも省略しない。コマンドルールの allow は実行承認の代わりにならない。
