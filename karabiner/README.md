# Karabiner の設定

TypeScript から Karabiner-Elements の `Default profile` を生成します。Home Manager がこのディレクトリを `~/.config/karabiner` へリンクします。

## 編集するファイル

| ファイル | 役割 |
| --- | --- |
| [karabiner.ts](karabiner.ts) | キー変換ルール。Caps Lock / Ctrl / Esc、入力切替、アプリ別 Enter など |
| [devices.ts](devices.ts) | キーボードの識別と適用条件 |
| [utils.ts](utils.ts) | アプリ識別子の取得などの補助処理 |
| [deno.json](deno.json) / [deno.lock](deno.lock) | ビルドタスクと依存 |
| [karabiner.json](karabiner.json) | Karabiner が読む設定 |

## 生成する

リポジトリのルートから実行します。

```sh
cd karabiner
deno task build       # 1 回生成
deno task watch       # 編集を監視して再生成
```

生成処理は `writeToProfile("Default profile", ...)` で実際の Karabiner 設定へ書き込みます。Home Manager のリンクが有効なら作業ツリーの `karabiner.json` にも反映されるため、変更前に設定を退避し、生成後は `git diff -- karabiner.json` を確認してください。Nix の再ビルドは不要です。

アプリ本体は [darwin/homebrew.nix](../nix/modules/darwin/homebrew.nix)、ログイン時の起動は [darwin/launchd.nix](../nix/modules/darwin/launchd.nix)、設定ディレクトリのリンクは [home/dotfiles.nix](../nix/modules/home/dotfiles.nix) が管理します。
