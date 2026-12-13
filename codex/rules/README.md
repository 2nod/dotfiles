# エージェントのコマンド制限

このリポジトリでは、コマンドルールとエージェントへの実行指示を併用します。ルールで許可されたコマンドも、ユーザーが依頼・承認した範囲でだけ実行します。

## 正本と配置先

| 対象 | 正本 | 配置先 |
| --- | --- | --- |
| Codex のコマンドルール | [safety.rules](safety.rules) | `~/.codex/rules/dotfiles-safety.rules` と Orca の既存アカウント home |
| Codex の sandbox・確認役・proxy | [agents/codex.nix](../../nix/modules/home/programs/agents/codex.nix) | `~/.codex/config.toml` |
| Claude Code の deny | [agents/claude-code/default.nix](../../nix/modules/home/programs/agents/claude-code/default.nix) の `permissions` | `~/.config/claude/settings.json` |
| 実行範囲と事前承認の手順 | [codex/AGENTS.md](../AGENTS.md) / [claude/CLAUDE.md](../../claude/CLAUDE.md) | 各エージェントのグローバル指示 |

Codex の rules は activation でコピーし、`config.toml` は生成します。Orca のアカウントには rules を配布しますが、既存の `config.toml` は生成しません。Claude の組織設定 `remote-settings.json` はこのリポジトリの管理外です。この README 自体はコマンドルールとして読み込まれません。

## Codex の設定方針

通常設定は `workspace-write`、確認役は `auto_review` です。sandbox 内のネットワークは localhost 向けの proxy に制限しています。実際のセッションが別の sandbox 設定で起動された場合は、その設定が適用されます。

`safety.rules` はコマンドの先頭トークンに一致する `prefix_rule` を定義します。読み込まれたルール間では `forbidden > prompt > allow` の順で厳しい判定を使います。

| 判定 | この構成での用途 |
| --- | --- |
| `allow` | 通常の開発操作、依存取得、列挙したクラウド操作などの sandbox 外実行を許可 |
| `prompt` | sudo などを確認役の判断へ送る |
| `forbidden` | 列挙した破壊操作、Secret・トークンの表示、hook 回避を拒否 |

どのルールにも一致しない場合は sandbox と実行時の承認設定に従います。`allow` は対象環境や出力内容を検査せず、ユーザーの承認を代行しません。

## 実行指示との分担

| 操作 | Codex のルール | Claude のローカル設定 | 実行指示 |
| --- | --- | --- | --- |
| `git push` | allow | deny | push / PR は明示依頼・承認の範囲内。force push と remote branch 削除は対象操作への別途承認 |
| `terraform apply` / `destroy` | allow | deny | dev と確認した対象と plan を提示し、その内容への明示承認を待つ |
| その他のクラウド書き込み | 列挙した操作を allow | 操作ごとの deny に従う | dev のみ。stg / prod / 環境不明では実行しない |
| DB 削除・Secret 表示・hook 回避 | 一致する形式を forbidden | 一致する形式を deny | 具体的な範囲は各正本を確認 |

Terraform は backend、provider の接続先、workspace、変数を照合します。workspace 名だけで dev と判断しません。承認後に対象や plan が変われば再確認します。保存済み plan やラッパー経由でも同じ手順です。

## 変更時の確認

ルールの `match` / `not_match` に、許可・拒否したいコマンドの例を置きます。次のコマンドは判定だけを行い、対象の gcloud コマンドは実行しません。

```sh
codex execpolicy check -r codex/rules/safety.rules -- gcloud run services describe api
```

リポジトリのルートで実行してください。配置済みルールを調べる場合は `-r ~/.codex/rules/dotfiles-safety.rules` に替えます。Claude 側も変える場合は `permissions.deny` と照合し、対応していない形式を明示します。

## 制限

- 先頭一致のルールは、前置フラグ、分割したフラグ、シェルやラッパーに包まれたコマンドを同じようには判定できません。たとえば `kubectl -n ns get secret` は `kubectl get secret` 用のルールに一致しません。
- ファイル内容や環境変数を読む別の方法まで、列挙した Secret 表示ルールで網羅することはできません。
- Claude の wildcard は Codex の先頭一致より広く当たる場合があり、両者の拒否範囲は同一ではありません。
- `AskForApproval=Never` の実行環境では `prompt` に一致する操作が実行できない場合があります。allow や自動審査の通過を、チャットで必要な事前承認とみなしません。
- localhost proxy は experimental な設定です。Orca の独自設定や管理外の組織設定の動作は、この構成だけでは保証しません。
