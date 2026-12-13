# pstack の取得と配布

Home Manager の activation は [agents/pstack.nix](../../nix/modules/home/programs/agents/pstack.nix) で上流の `cursor/plugins` の main を取得し、各エージェントへ配布します。pstack は flake.lock で固定せず、switch のたびに更新します。

## 更新の流れ

1. Git の bare cache に上流 main を取得する。
2. 一時ディレクトリで native plugin 用・portable 用・Cursor 用の配布物を作る。
3. `${XDG_DATA_HOME:-$HOME/.local/share}/pstack` の `marketplace` / `portable` / `cursor` へ同期する。
4. 各エージェントのモジュールが登録・リンク・コピーする。

取得に失敗した場合は、既存の配布内容を残して activation が失敗します。更新には GitHub への接続が必要です。反映後は新しいセッションを開きます。

## 配布先

| 環境 | 方式・対象 |
| --- | --- |
| Codex | `~/.codex` へ native plugin を登録 |
| Orca の Codex | activation 時に存在する `~/Library/Application Support/orca/codex-accounts/*/home` へ登録 |
| Claude Code | `~/.config/claude` へ native plugin を登録 |
| Pi | `~/.pi/agent/skills/pstack` から portable 版を参照 |
| OpenCode | `~/.config/opencode/skills/pstack` から portable 版を参照 |
| Cursor | `~/.cursor/plugins/local/pstack` へ Cursor 用の実ファイルをコピー |

配布処理の正本は [agents/](../../nix/modules/home/programs/agents) の各モジュールです。任意の独自 `CODEX_HOME` / `PI_CODING_AGENT_DIR` は自動配布の対象外です。Orca の新規アカウントは次回の switch で対象になります。

## 配布時に加工するもの

| 配布物 | 加工と理由 |
| --- | --- |
| Native plugin | 上流 manifest から Codex / Claude 用の登録情報を生成。既存登録を引き継ぐため marketplace 名 `pstack-claude` を維持 |
| Native plugin の version | `-dotfiles.<commit短縮形>` を付け、上流 version が据え置きでもキャッシュを更新 |
| Portable 版 | skill の frontmatter の name に `pstack-` を付け、名前の衝突を避ける。本文と相対パスは保持 |
| Cursor 版 | 上流の pstack を実ディレクトリへ同期。`.dotfiles-managed` のない既存ディレクトリや symlink は上書きせず失敗 |

Cursor への反映後は再起動または Reload Window を行います。Pi / OpenCode の導入範囲は skill の検出までで、委譲・複数モデルの実行は未検証です。fork 由来の Pi extension や SessionStart hook はこの構成で追加しません。

## モデル設定と呼び出し

`pstack-models.md` は初回だけ配置し、以後はローカルで編集した内容を保持します。モデル名の一覧はこの文書へ複製しません。

| 環境 | 実行時の設定 | 初期値の正本 |
| --- | --- | --- |
| Codex / Orca | 各 Codex home の `pstack-models.md` | [codex/pstack-models.md](../../codex/pstack-models.md) |
| Claude Code | `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/pstack-models.md` | [claude/pstack-models.md](../../claude/pstack-models.md) |
| Pi | `${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/pstack-models.md` | [claude/pstack-models.md](../../claude/pstack-models.md) |
| OpenCode | 作成済みの sheet があれば指示に従って読む | 自動配置しない |
| Cursor | 公式の `setup-pstack` で設定 | この構成では sheet を配布しない |

Codex / Claude / Cursor では実行時カタログの skill 名を使います。Pi / OpenCode は `pstack-interrogate` のように接頭辞付きの名前を使います。公式 skill 内の Cursor 用 tool・model 名は、各環境で使える機能とモデル sheet に対応付けます。

Orca では既存設定・認証情報を保持し、plugin 登録と初期 sheet を追加します。独自の AGENTS.md を使う場合は、そのアカウント home の sheet を読む指示も用意します。
