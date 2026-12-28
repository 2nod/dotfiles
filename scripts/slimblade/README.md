# SlimBlade Pro のジェスチャー

macOS で Kensington SlimBlade Pro の上側のボタンを押しながらボールを転がすと、デスクトップを切り替えたり、ブラウザの履歴を移動したりできます。USB 有線接続と 2.4 GHz レシーバーに対応しています。Bluetooth 接続は対象外です。

## 使い方

| 押すボタン | 左に転がす | 右に転がす | 上に転がす | 下に転がす |
| --- | --- | --- | --- | --- |
| 右上 | 左のデスクトップ | 右のデスクトップ | Mission Control | アプリのウインドウ一覧 |
| 左上 | 戻る | 進む | なし | なし |

**右上は押したまま、上下左右に続けて操作できます。** たとえばデスクトップが 2 つある場合は、左側のデスクトップから次の操作を試してください。

1. 右上を押し、上に転がして Mission Control を開きます。
2. ボタンを押したまま右に転がすと隣のデスクトップへ移り、左に転がすと元に戻ります。
3. 下に転がして一覧を閉じ、ボタンを離します。

切り替え直後の 0.3 秒間はボールの余勢を無視します。その後はボールを止めずに方向を変えられます。同じ方向に続けて進むときは、いったん 0.1 秒以上止めてから、もう一度転がしてください。

**左上は 1 回押すごとに履歴を 1 つ移動します。** Finder、Safari、Chrome、Firefox、Edge、Brave が対象です。続けて戻るときはボタンを離してから押し直します。

上側のボタンはどちらも単押しでは何も起きません。下側の左右クリックと、ボールをひねるスクロールはそのまま使えます。

## 初回設定

1. KensingtonWorks で SlimBlade Pro を開き、「すべてのアプリケーション」の「ボタン」で、元の割り当てを控えてから左上と右上を両方とも「何もしない」にします。ショートカットを残すと、ボールを転がす前に保存や音声入力などが始まることがあります。
2. macOS の「システム設定」→「キーボード」→「キーボードショートカット」→「Mission Control」で、Control と上下左右の矢印キーが上の表の右上ボタンと同じ操作に割り当てられていることを確認します。
3. Swift コンパイラ（`swiftc`）が使える Mac で、リポジトリのルートから次のコマンドを実行します。

   ```sh
   ./scripts/slimblade/install.sh
   ```

4. 「システム設定」→「プライバシーとセキュリティ」→「アクセシビリティ」で「SlimBlade Gestures」をオンにします。カーソルの固定とショートカットの送信に必要です。

[install.sh](install.sh) はテストとビルドを実行し、`~/Applications/SlimBlade Gestures.app` を起動します。ユーザーの LaunchAgent に登録するので、次回のログイン時にも起動します。KensingtonWorks と macOS のショートカット設定は手動で行います。

## 動かないときの確認

次のコマンドで、常駐アプリの起動状態と直近のログを確認できます。

```sh
launchctl print "gui/$(id -u)/local.dotfiles.slimblade-gestures" | grep 'state ='
tail -n 3 "$HOME/Library/Logs/local.dotfiles.slimblade-gestures.log"
```

- **起動済み** — `state = running` で、ログの末尾が `Ready` なら、右上を押しながら上に転がしてみてください。左右の移動には、移動先のデスクトップが必要です。
- **許可待ち** — 末尾が `Waiting for Accessibility` の場合は、アクセシビリティの許可を確認します。すでにオンなら一度オフにしてからオンにします。
- **カーソルが動かない** — 上のボタンを押している間は、ほかのマウスやトラックパッドを含めてカーソルを固定します。操作が成立した場合はボタンを離してから 0.12 秒後に解除します。ボタンを離した信号が届かない場合も、押下または最後の切り替えから 8 秒で解除します。

アプリはローカルで署名するため、再ビルド後に旧版の許可が使えなくなることがあります。オンにし直しても許可待ちが続く場合は、次のコマンドでこのアプリの許可だけをリセットして再起動し、改めてオンにしてください。

```sh
tccutil reset Accessibility local.dotfiles.slimblade-gestures
launchctl kickstart -k "gui/$(id -u)/local.dotfiles.slimblade-gestures"
```

## 元に戻す

常駐アプリを停止し、ログイン時の自動起動を解除します。

```sh
launchctl bootout "gui/$(id -u)/local.dotfiles.slimblade-gestures"
rm "$HOME/Library/LaunchAgents/local.dotfiles.slimblade-gestures.plist"
```

アクセシビリティの一覧から「SlimBlade Gestures」を削除し、Finder で `~/Applications/SlimBlade Gestures.app` をゴミ箱に移します。KensingtonWorks で上側の 2 ボタンを元の割り当てに戻します。

## 開発時のテスト

リポジトリのルートから実行します。最初のテストはショートカットを画面に送らずに、方向の判定、連続操作の全 16 通り、送信するキーと修飾キーを確認します。

```sh
cd scripts/slimblade
tmpdir=$(mktemp -d)
swiftc -warnings-as-errors Gesture.swift Shortcut.swift Tests.swift -o "$tmpdir/tests"
"$tmpdir/tests"
```

実機テストは同じシェルで、SlimBlade Pro を接続して実行します。ボタン操作を模擬し、カーソルを 18 ポイントずらして元に戻ることと、ボタンを離すと固定が解除されることを確認します。テスト中はマウスとトラックパッドに触れないでください。

```sh
swiftc -D HARDWARE_TEST Gesture.swift Shortcut.swift main.swift CursorTests.swift -o "$tmpdir/cursor-test"
"$tmpdir/cursor-test"
```
