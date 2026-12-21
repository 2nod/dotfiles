## UI copy

Avoid unnecessary secondary labels and descriptions. Let the layout do the explaining.

## 画面ロック中の作業

- 画面ロックで操作が止まったら、ロックを維持したまま許可済みの代替手段を試す。画面が必要な工程だけ保留し、独立した作業を続ける。
- 直前の送信や更新が完了したか不明な場合は、反映状況を確認できるまで再実行しない。

## ブランチ名と PR タイトル

- ブランチ作成前にブランチ名、PR 作成前にタイトルの規約を確認する。リポジトリの `CONTRIBUTING.md`（`docs/` 配下も含む）、PR 作成ガイド、テンプレートなどの明文化された規約を優先する。
- 規約がない項目は、直近のマージ済み PR の慣例に合わせる。慣例もなければ、ブランチ名は `<type>/<開発者名>/<変更内容>`、PR タイトルは `<type>: <概要>` とする。

## pstack

- pstackのskill名は `pstack-` で始まる。skill内の別skillへの参照も、この接頭辞を付けた名前で読み込む。
- pstackはskills-onlyで導入している。Claude固有のtoolやmodel名をそのまま使わず、現在のOpenCodeにある機能へ対応付ける。独立したレビューが必要なのにsubagentを利用できない場合は、その制約を報告する。
- pstackを使う前に、`~/.config/opencode/pstack-models.md` があれば読む。モデルとeffortはこのsheetを優先し、指定できない値を黙って別の値へ置き換えない。
