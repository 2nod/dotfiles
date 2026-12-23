# SlimBlade Pro のジェスチャー

KensingtonWorks で左上と右上を「何もしない」にする。元のショートカットを残すと、転がす前に保存や音声入力が始まる。下側の左右クリックと、ひねってスクロールする操作は変更しない。

| 押しながら転がす | 左 | 右 | 上 | 下 |
| --- | --- | --- | --- | --- |
| 右上 | 左のデスクトップ | 右のデスクトップ | Mission Control | アプリのウインドウ一覧 |
| 左上 | 戻る | 進む | なし | なし |

右上を押したまま、上下左右の操作を何度でも続けられる。たとえば上で Mission Control を開き、右や左でデスクトップを移動して、下で一覧を閉じる。

切り替え直後の 0.3 秒間は余勢を無視する。方向を変えるときはボールを止めずに切り返せる。同じ方向にもう一度操作するにはボールを 0.1 秒以上止めてから転がす。

左上は Finder、Safari、Chrome、Firefox、Edge、Brave で有効。1 回の押下で 1 回だけ履歴を移動する。どちらのボタンも単押しでは何も送らない。

押し始めの位置にポインタを固定し、方向が決まった場合は離してから 120 ms 後に解除する。ボタンを離した信号が届かなかった場合も、押下または最後の切り替えから 8 秒で解除する。固定中は他のポインティングデバイスでもカーソルが動かない。

## 導入

macOS の有線接続と 2.4 GHz レシーバーに対応する。Bluetooth は対象外。macOS のキーボードショートカットで Control と矢印による Mission Control、アプリケーションウインドウ、左右の操作スペースへの移動を有効にしておく。

このディレクトリで `./install.sh` を実行する。テスト後に Swift でビルドし、`~/Applications/SlimBlade Gestures.app` とユーザー単位の LaunchAgent をインストールする。システム設定の「プライバシーとセキュリティ」→「アクセシビリティ」でこのアプリを許可する。ローカル署名なので再ビルド後は再許可が必要な場合がある。旧版の署名が残り、許可しても起動できない場合は、このアプリだけの許可を次の手順でリセットし、システム設定で改めてオンにする。

```sh
tccutil reset Accessibility local.dotfiles.slimblade-gestures
launchctl kickstart -k "gui/$(id -u)/local.dotfiles.slimblade-gestures"
```

起動ログは `~/Library/Logs/local.dotfiles.slimblade-gestures.log`。末尾が `Ready` なら起動済み。操作内容は通常記録しない。

## 動作確認

```sh
tmpdir=$(mktemp -d)
swiftc Gesture.swift Shortcut.swift Tests.swift -o "$tmpdir/tests"
"$tmpdir/tests"
```

実機テスト中はカーソルを動かさない。18 ポイントずらした座標が元に戻り、ボタンを離した後に固定が解除されるかを調べる。ショートカットは送信しない。

```sh
swiftc -D HARDWARE_TEST Gesture.swift Shortcut.swift main.swift CursorTests.swift -o "$tmpdir/cursor-test"
"$tmpdir/cursor-test"
```

## 元に戻す

```sh
launchctl bootout "gui/$(id -u)/local.dotfiles.slimblade-gestures"
rm "$HOME/Library/LaunchAgents/local.dotfiles.slimblade-gestures.plist"
```

Finder でアプリをゴミ箱に移し、KensingtonWorks で必要なボタンの割り当てを戻す。
