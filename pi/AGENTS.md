## UI copy

Avoid unnecessary secondary labels and descriptions. Let the layout do the explaining.

## ブランチ名と PR タイトル

- ブランチ作成前にブランチ名、PR 作成前にタイトルの規約を確認する。リポジトリの `CONTRIBUTING.md`（`docs/` 配下も含む）、PR 作成ガイド、テンプレートなどの明文化された規約を優先する。
- 規約がない項目は、直近のマージ済み PR の慣例に合わせる。慣例もなければ、ブランチ名は `<type>/<開発者名>/<変更内容>`、PR タイトルは `<type>: <概要>` とする。

## pstack

- pstackの公開名は `pstack-` で始まる。skill内の参照にもこの接頭辞を付ける。
- 使用前に `${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/pstack-models.md` があれば読み、モデルとeffortはその指定を優先する。

公式pstackはCursorのtool名とmodel名を使う。現在のPiで使えるtool・modelへ対応付け、利用できない機能はその制約を報告する。Pi専用のpstack extensionは配布しない。
