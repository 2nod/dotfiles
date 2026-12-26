# nix-darwin dotfiles

[![CI](https://github.com/2nod/dotfiles/actions/workflows/ci.yml/badge.svg)](https://github.com/2nod/dotfiles/actions/workflows/ci.yml)

macOS のシステム設定を nix-darwin、ユーザー設定と CLI を Home Manager、GUI アプリを主に Homebrew で管理します。[flake.nix](flake.nix) が `personal` / `work` / `agent-host-darwin` の構成を組み立てます。

## セットアップ

1. このリポジトリを Mac に clone します。
2. [プロファイル設定](nix/modules/profiles/README.md) に沿って、ユーザー名と dotfiles の保存先を合わせます。
3. [配置と上書きのルール](INSTALLS.md) を確認し、既存の設定をバックアップします。
4. リポジトリのルートで実行します。

```sh
./bootstrap.sh personal  # work など、適用先のプロファイルを指定
```

[bootstrap.sh](bootstrap.sh) は Nix がなければ導入し、ビルド後にシステムへ反映します。途中で sudo を使います。反映せず確認したい場合は、Nix の導入後に次の `build` を使ってください。

## 日常のコマンド

リポジトリのルートで実行します。`<profile>` は `personal` / `work` / `agent-host-darwin` のいずれかに置き換えます。

| 目的 | コマンド |
| --- | --- |
| プロファイル一覧 | `nix run .#list-profiles` |
| ビルドだけ行う | `nix run .#build -- <profile>` |
| 実環境へ反映する | `nix run .#switch -- <profile>` |
| 依存の固定バージョンを更新する | `nix run .#update` |
| 整形する | `nix fmt` |
| CI と同じチェックを行う | `nix flake check` |
| システムのビルド予定を確認する | `nix build .#darwinConfigurations.<profile>.system --dry-run` |

`build` / `switch` は引数がなければ `NIX_DARWIN_PROFILE` を使います。ローカル設定は [.envrc.local.example](.envrc.local.example) を参考に `.envrc.local` へ置き、`direnv allow` で読み込みます。秘密情報は追跡ファイルへ書きません。

## 設定の地図

| 変更したいもの | 正本 |
| --- | --- |
| flake の入力、overlay、モジュール配線、チェック | [flake.nix](flake.nix) / [flake.lock](flake.lock) |
| Mac ごとの差分 | [nix/modules/profiles/local.nix](nix/modules/profiles/local.nix) |
| macOS 基本設定、Homebrew、defaults、常駐起動、常駐機設定 | [nix/modules/darwin/](nix/modules/darwin) |
| 共通 CLI パッケージ | [nix/modules/home/packages.nix](nix/modules/home/packages.nix) |
| AI CLI、pstack、利用ログの手動 CLI | [programs/agents/](nix/modules/home/programs/agents) |
| Neovim、Cursor IDE | [programs/editors/](nix/modules/home/programs/editors) |
| fish、starship、direnv | [programs/shell/](nix/modules/home/programs/shell) |
| Git、mise、Colima、herdr | [programs/dev/](nix/modules/home/programs/dev) |
| Ghostty、cmux、メニューバーアプリ | [programs/desktop/](nix/modules/home/programs/desktop) |
| 共通 dotfiles のリンク | [nix/modules/home/dotfiles.nix](nix/modules/home/dotfiles.nix) |
| 共通スキルの配布 | [nix/modules/home/agent-skills.nix](nix/modules/home/agent-skills.nix) |

プログラムを追加するときは用途別フォルダへ置き、[programs/default.nix](nix/modules/home/programs/default.nix) の `imports` にモジュールパスを追加します。`dotfilesDir` / `profile` / `local-skills` は `home-manager.extraSpecialArgs`、共通の `helpers` は [home/default.nix](nix/modules/home/default.nix) の `_module.args` から渡します。

## 詳細を読む

| 知りたいこと | 文書 |
| --- | --- |
| 配置先、上書き、初回の手動設定 | [INSTALLS.md](INSTALLS.md) |
| キーバインド、開発ツールの操作、運用上の判断 | [NOTES.md](NOTES.md) |
| プロファイルの構造と優先順位 | [profiles/README.md](nix/modules/profiles/README.md) |
| Agent の共通指示と個別設定 | [docs/design/agent-instructions.md](docs/design/agent-instructions.md) |
| エージェントのコマンド制限 | [codex/rules/README.md](codex/rules/README.md) |
| pstack の取得と配布 | [docs/design/pstack.md](docs/design/pstack.md) |
| Karabiner の編集と生成 | [karabiner/README.md](karabiner/README.md) |
| SlimBlade Pro のジェスチャー設定と使い方 | [scripts/slimblade/README.md](scripts/slimblade/README.md) |
| 共有スキルの管理 | [.agents/README.md](.agents/README.md) |
| エージェント利用ログ | [agent-observability/README.md](agent-observability/README.md) |

チェックの定義は `flake.nix`、CI の実行条件は [.github/workflows/ci.yml](.github/workflows/ci.yml) にあります。依存更新は [update-flake-lock.yml](.github/workflows/update-flake-lock.yml) でも実行します。
