# Mac ごとのプロファイル

[local.nix](local.nix) の属性名がプロファイル名です。[flake.nix](../../../flake.nix) はそれぞれを `darwinConfigurations.<profile>` として公開します。`local.nix` は Git 管理対象なので、秘密情報は入れません。

## 最小例

```nix
{
  personal = {
    user = "your-username";
    dotfilesDir = "/Users/your-username/dotfiles";
  };
}
```

別の Mac を追加するときは、同じ属性セットに `work` などの名前で定義を追加します。新しいファイルを import する場合は、Nix の flake から読めるよう Git の追跡対象に含めます。

## 指定できる項目

| 項目 | 省略時 | 用途 |
| --- | --- | --- |
| `user` | 必須 | macOS のユーザー名。ホームは `/Users/<user>` |
| `system` | `aarch64-darwin` | Intel Mac は `x86_64-darwin` を指定 |
| `hostName` | 変更しない | hostName / computerName / localHostName をまとめて設定 |
| `dotfilesDir` | `/Users/<user>/dotfiles` | 作業ツリーへのリンク元 |
| `desktop` | `true` | `false` で連絡・個人アプリ・重複端末（cmux / WezTerm）・メニューバー補助を外す |
| `colima` | 下記の既定値 | VM の設定 |
| `configOverrides` | なし | Home Manager の追加モジュールを返す関数 |
| `extraModules` | `[]` | nix-darwin に追加するモジュールのリスト |

Colima の既定値は CPU 2、メモリ 8 GiB、`vmType = "vz"`、`rosetta = false` です。work の差分は [work-colima.nix](work-colima.nix) に分離しています。

常駐機として運用するプロファイルでは、`extraModules` で [darwin/always-on.nix](../darwin/always-on.nix) の `dotfiles.alwaysOn` を有効化します（既定は無効）。`personal` は個人 Mac（`desktop = true`・通常電源）、`work` は仕事 Mac（`desktop = true`・Colima 強化）、`agent-host-darwin` は専用常駐機（`desktop = false`・`acDisplaySleep = 5`・`batt` 80%・5 分間隔の Pull 型 `autoSwitch` 有効）です。

## 設定を追加・上書きする

次を対象プロファイルの中に追加します。

```nix
configOverrides = { lib, pkgs, ... }: {
  home.packages = [ pkgs.jq ];
  programs.git.settings.user.email = lib.mkForce "work@example.com";
};
extraModules = [ ./work-darwin.nix ];
```

`configOverrides` はユーザー設定、`extraModules` は `system.*` や `environment.*` などのシステム設定に使います。`./work-darwin.nix` は必要に応じて作成する nix-darwin モジュールです。Home Manager の設定を別ファイルへ分けるなら、`configOverrides = { ... }: { imports = [ ./work-home.nix ]; };` とします。

これらは読み込み順で「後勝ち」にはなりません。Nix モジュールの規則でリストは連結され、属性はマージされます。同じ優先度の異なる単一値は競合するため、意図して置き換える値に `lib.mkForce`、既定値に `lib.mkDefault` を使います。

`configOverrides` 関数には `pkgs` / `config` / `lib` / `profile` / `profileName` が渡ります。この関数の `profile` は `local.nix` の定義そのものです。通常の Home Manager モジュールには、`extraSpecialArgs` から既定値を補完した `profile` と `dotfilesDir` も渡ります。

## 選択と検証

```sh
nix run .#list-profiles
nix build .#darwinConfigurations.work.system --dry-run
nix run .#build -- work
nix run .#switch -- work  # 実環境へ反映
```

`build` / `switch` はコマンド引数、環境変数 `NIX_DARWIN_PROFILE` の順で選択します。両方とも未指定ならエラーになり、一覧を表示します。ローカルの既定値はルートの `.envrc.local` に置けます。
