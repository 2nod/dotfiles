## UI copy

Avoid unnecessary secondary labels and descriptions. Let the layout do the explaining.

## pstack

- pstackの公開名は `pstack-` で始まる。skill内の参照にもこの接頭辞を付ける。
- 使用前に `${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/pstack-models.md` があれば読み、モデルとeffortはその指定を優先する。

公式pstackはCursorのtool名とmodel名を使う。現在のPiで使えるtool・modelへ対応付け、利用できない機能はその制約を報告する。Pi専用のpstack extensionは配布しない。
