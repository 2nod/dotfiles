# 操作リファレンス

日常のキー操作と、この構成で採用している運用をまとめます。セットアップは [README](README.md)、配置と上書きは [INSTALLS](INSTALLS.md) を参照してください。

## fish とリポジトリ移動

初期化は [fish/config.fish](fish/config.fish)、alias / abbreviation は [abbrs_aliases.fish](fish/config/abbrs_aliases.fish)、プラグインとセッション変数の読み込みは [shell/fish.nix](nix/modules/home/programs/shell/fish.nix) が管理します。

| キー・コマンド | 操作 |
| --- | --- |
| `Ctrl+G` | ghq のリポジトリを roots と fzf で選んで移動 |
| `Ctrl+B` | Git ブランチを選んで切り替え |
| `Ctrl+T` / `Ctrl+R` / `Alt+C` | ファイル選択 / 履歴検索 / ディレクトリ移動 |
| `Ctrl+X Ctrl+K` | プロセスを選んで終了 |
| `ghq get github.com/<owner>/<repo>` | リポジトリを取得 |
| `z <keyword>` | zoxide の訪問履歴から移動 |

キーの正本は [fish_user_key_bindings.fish](fish/functions/fish_user_key_bindings.fish) と [fzf_key_bindings.fish](fish/functions/fzf_key_bindings.fish) です。ghq の検索ルートは [dev/git/default.nix](nix/modules/home/programs/dev/git/default.nix) にあります。

30 秒を超えるコマンドの完了通知は [notify-long-command.fish](fish/config/notify-long-command.fish) が担当します。TUI の除外対象もここで指定します。

## WezTerm

Leader は `Ctrl+Q`。全キーは [keymaps.lua](wezterm/keymaps.lua)、コピーモードは [copy-mode.lua](wezterm/copy-mode.lua) にあります。

| キー | 操作 |
| --- | --- |
| `Cmd+D` / `Cmd+Shift+D` | 左右 / 上下に分割 |
| `Cmd+H/J/K/L` | ペインを移動 |
| `Cmd+Shift+H/J/K/L` | ペインの大きさを変更 |
| `Cmd+Z` / `Cmd+W` | ズーム / ペインを閉じる |
| `Cmd+T` / `Leader+1..9` | 新規タブ / タブ選択 |
| `Cmd+Shift+S` / `Cmd+S` | workspace を作成 / 選択 |
| `Leader+[` | コピーモードへ入る |
| コピーモードの `v` / `V` / `Ctrl+V` | セル / 行 / 矩形を選択 |
| コピーモードの `y` / `Esc` | コピーして終了 / 終了 |

macOS 全体のキー変更は [Karabiner](karabiner/README.md) を参照してください。Ghostty と cmux の設定は [desktop/](nix/modules/home/programs/desktop) にあります。

## Neovim

Leader は Space。基本キーは [config/keymaps.lua](nvim/lua/config/keymaps.lua)、LSP は [config/lsp.lua](nvim/lua/config/lsp.lua)、プラグイン固有の設定は [lua/plugin/](nvim/lua/plugin) にあります。

| キー | 操作 |
| --- | --- |
| `<leader>e` | Oil でディレクトリを開く |
| `<leader>ff` / `fg` / `fb` / `fh` | ファイル / grep / バッファ / ヘルプを検索 |
| `<leader>fG` / `fz` | ghq / zoxide の一覧 |
| `gd` / `gt` / `gI` / `gr` | 定義 / 型定義 / 実装 / 参照 |
| `K` / `<leader>rn` / `<leader>ca` | ホバー / リネーム / コードアクション |
| `<leader>f` | フォーマット。接続中なら oxfmt を優先 |
| `<leader>de` / `[d` / `]d` | 診断を表示 / 前へ / 次へ |
| `<leader>mp` | Markdown / MDX のプレビューを切り替え |
| `md` / `mh` / `ms` / `mu` | Git 差分 / hunk 表示 / stage / stage の取り消し |
| `ss` / `sv` / `sh/sj/sk/sl` | 上下分割 / 左右分割 / ウィンドウ移動 |

プラグインは [config/pack.lua](nvim/lua/config/pack.lua) の Lazy で管理します。未導入分は起動時に取得し、更新・削除は `:Lazy sync` / `:Lazy update` / `:Lazy clean` で行います。

JS/TS の型・補完にはプロジェクトの `node_modules/.bin/tsgo` を優先し、なければ Nix の TypeScript 7 (`tsc --lsp --stdio`) を使います。lint は oxlint、format は oxfmt、Dockerfile は efm と hadolint が担当します。[after/lsp/](nvim/after/lsp) が実行ファイルやルートを選び、[editors/neovim.nix](nix/modules/home/programs/editors/neovim.nix) が共通の CLI を用意します。Nix 側を変更したら switch 後に Neovim を再起動してください。

## herdr と hunk

herdr / hunk 本体は [darwin/homebrew.nix](nix/modules/darwin/homebrew.nix) の Homebrew 管理です。追加プラグインは runtime の registry が管理するため、初回に別途導入します。次はこの設定で使う固定 ref です。

```sh
herdr plugin install edmundmiller/herdr-plugin-hunk --ref 11ba5dcca4358203ca68f160becf6870cf016c18 --yes
herdr plugin install smarzban/herdr-file-viewer --ref 498722e664d351ed5ab168f5afcac5fd4dce839a --yes
herdr plugin list
```

カスタムキーは [herdr/config.toml](herdr/config.toml) にあります。prefix は `Ctrl+B` で、Neovim のページアップと重なります。

| キー | 操作 |
| --- | --- |
| `prefix+d` / `i` / `u` | 作業ツリー / stage 済み / upstream との差分を split で開く |
| 上記に `Alt` を追加 | 差分を tab で開く |
| `prefix+f` | ファイルビューアを popup で開く |
| `prefix+Shift+F` / `prefix+Alt+F` | ファイルビューアを split / tab で開く |

設定変更は `herdr server reload-config` で反映します。カスタムキーの削除を反映するときは `herdr config reset-keys` を使います。配色は [dev/herdr.nix](nix/modules/home/programs/dev/herdr.nix) の `HUNK_THEME` で指定します。

hunk は `hunk diff --watch` で起動し、別ペインの [hks](fish/functions/hks.fish) で表示対象を切り替えられます。

| コマンド | 表示対象 |
| --- | --- |
| `hks` / `hks wt` | 作業ツリー。セッションがなければ起動 |
| `hks staged` | stage 済み |
| `hks main` | main から HEAD への自分の変更（3 点 diff） |
| `hks v1..v2` | 指定範囲の diff |
| `hks HEAD~1` | 指定コミット |
| `hks clean` | 端末を失った hunk セッションを終了 |

同じリポジトリで複数のセッションが動いている場合は fzf で選びます。

## バージョンと管理上の判断

| 対象 | 方針と正本 |
| --- | --- |
| Nix パッケージ | [flake.lock](flake.lock) で固定。基本は 25.11 系、一部は unstable / llm-agents |
| AI CLI のキャッシュ | llm-agents のビルド済みパッケージを使う。キャッシュ設定は [system.nix](nix/modules/darwin/system.nix) |
| Colima / Lima | [flake.nix](flake.nix) の overlay で unstable.colima を使用。Lima 2 形式の Rosetta 設定に合わせる |
| Node.js | ルートの [mise.toml](mise.toml) はこのリポジトリ用、[mise/config.toml](mise/config.toml) はグローバル用 |
| Lean | elan は Nix 管理、Lean 本体はプロジェクトの `lean-toolchain` で選ぶ |
| pstack | flake.lock の固定対象外。[配布設計](docs/design/pstack.md) を参照 |

Nix パッケージのバージョンは `nix eval --raw .#darwinConfigurations.personal.pkgs.<name>.version`、Homebrew は `brew info <name>` または `brew info --cask <name>` で確認します。

Lean のプロジェクトでは `lean --version` / `lake --version` を実行します。`no default toolchain configured` が出たら、まず `lean-toolchain` のあるディレクトリへ移動します。

Pi の設定は [pi/](pi)、共有スキルは [.agents/README.md](.agents/README.md)、利用ログは [agent-observability/README.md](agent-observability/README.md) を参照してください。
