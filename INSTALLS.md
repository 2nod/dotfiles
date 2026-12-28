# 配置と適用のルール

`switch` はシステム設定、パッケージ、ユーザー設定をまとめて反映します。インストール対象の正本は Nix モジュールです。ここでは配置方法と、既存データに影響する操作を説明します。

## パッケージの管理先

| 対象 | 正本 | 更新方法 |
| --- | --- | --- |
| 共通 CLI | [home/packages.nix](nix/modules/home/packages.nix) | flake.lock の更新と switch |
| ツール固有の CLI・拡張 | [home/programs/](nix/modules/home/programs) の用途別モジュール | flake.lock の更新と switch |
| Homebrew formula/cask | [darwin/homebrew.nix](nix/modules/darwin/homebrew.nix) の `homebrew` | switch 時の Homebrew 更新 |
| pstack | [agents/pstack.nix](nix/modules/home/programs/agents/pstack.nix) | activation 時に上流 main を取得 |

GUI アプリは主に Homebrew で `/Applications` に配置します。Nix で管理するパッケージもあるため、一覧は設定から確認します。次は personal の評価結果です。

```sh
nix eval --json .#darwinConfigurations.personal.config.home-manager.users.tsuno.home.packages --apply 'map (p: p.name)'
nix eval --json .#darwinConfigurations.personal.config.homebrew.brews
nix eval --json .#darwinConfigurations.personal.config.homebrew.casks
```

別のユーザー名・プロファイルでは属性パスを置き換えます。Homebrew の追加記述は `homebrew.extraConfig` も確認してください。

## 設定の配置方法

| 方法 | 主な対象と配置先 | 編集する場所 |
| --- | --- | --- |
| 作業ツリーへのリンク | `~/.config/fish`、`nvim`、`wezterm`、`karabiner`、mise、starship、herdr、シェルの rc | リポジトリ内の各設定ファイル |
| Nix が生成する設定 | Git、lazygit、cmux、Ghostty、Cursor の settings・keybindings | 各用途別 Nix モジュール |
| activation で生成・コピー | `~/.codex/config.toml`、Codex の rules、`~/.config/claude/settings.json` | [agents/](nix/modules/home/programs/agents) と [codex/rules/](codex/rules) |
| アプリが保持する状態 | 認証、履歴、Pi の packages、メニューバーの配置 | アプリ自身の設定・操作 |

作業ツリーへのリンク先を編集すると、リポジトリの内容も変わります。生成された設定を直接編集しても、次回の switch で戻ります。共通リンクは [dotfiles.nix](nix/modules/home/dotfiles.nix)、個別リンクは各モジュールを確認してください。

## 適用前に確認すること

- `link_force` は既存ファイルやディレクトリを削除してからリンクを張ります。共通 dotfiles、Neovim、Cursor の settings・keybindings、Ghostty の macOS 側設定が対象です。初回は手元の設定を別の場所へ退避します。
- Homebrew は `--force-cleanup` を指定しています。宣言から外れた formula/cask は削除対象です。Brewfile は nix-darwin が生成するため、このリポジトリでは手動の `brew bundle` と併用しません。
- pstack は switch 時にネットワークへ接続して更新します。取得失敗時の扱いと配布先は [pstack の設計](docs/design/pstack.md) を参照してください。

Git の `core.hooksPath` も Home Manager が設定します。[pre-push](nix/modules/home/programs/dev/git/pre-push) は allowlist 以外での main / master への直接 push を拒否します。既存の個人用 hook がある場合は、[Git モジュール](nix/modules/home/programs/dev/git/default.nix) と合わせて確認してください。

## 利用ログの手動収集

`~/.local/bin/agent-observability-*` を配置します。launchd による定期収集は登録しません。必要なときに `agent-observability-collect --once` を実行します。レポートなどの使い方は [agent-observability/README.md](agent-observability/README.md) を参照してください。

SwiftBar は Colima の状態表示に使うため維持します。プラグインの配置先は [desktop/swiftbar.nix](nix/modules/home/programs/desktop/swiftbar.nix)、Colima の表示スクリプトは [colima.30s.sh](swiftbar/plugins/colima.30s.sh) です。

## システム側の例外

Nix デーモンは Determinate Nix が管理し、nix-darwin は `nix.enable = false` としています。numtide のキャッシュ設定は `system.nix` が `/etc/nix/nix.custom.conf` へ書き込みます。

Homebrew の自己更新アプリはアプリ側に更新を任せ、通常の formula/cask は activation で更新します。この区別の設定は [darwin/homebrew.nix](nix/modules/darwin/homebrew.nix) が Homebrew の `brew.env` へ書き込みます。

常駐機プロファイル（`dotfiles.alwaysOn.enable = true`）では、[darwin/always-on.nix](nix/modules/darwin/always-on.nix) が AC 電源接続時のみの `pmset -c` 設定と、Apple Silicon の充電上限を制御する `batt` の root LaunchDaemon を構成します。FileVault と自動ログインは変更しません（計画再起動で無人復帰したいときは `sudo fdesetup authrestart` を利用します）。

専用常駐機プロファイル（`agent-host-darwin`）では `desktop = false` により連絡・個人メモ・重複端末・メニューバー補助（Slack / Discord / Zoom / Notion / Obsidian / Anki / cmux / WezTerm / Ice / Stats / SwiftBar 等）を外し、Orca・エージェント系アプリ・1Password・Chrome・Ghostty・Raycast・Karabiner・AltTab・CLI 群・Colima に絞ります。あわせて `dotfiles.alwaysOn.autoSwitch.enable = true` で、5 分ごとに `origin/main` の fast-forward のみを安全に検証・適用する root LaunchDaemon（`org.nixos.dotfiles-auto-switch`）を動かします（未コミット変更・別ブランチ・ローカル分岐がある場合はスキップ）。

ローカル端末の `sudo` は [darwin/system.nix](nix/modules/darwin/system.nix) で Touch ID（`sudo_local` + `reattach`）を有効化しています。SSH でログインした後の `sudo` には macOS のパスワードを使います。

Colima の起動は launchd が管理します。プロファイルで `vmType = "vz"` かつ `rosetta = true` を指定すると、未導入の Rosetta 2 を activation で導入します。VM の CPU・メモリ設定は [dev/colima.nix](nix/modules/home/programs/dev/colima.nix) から反映します。

## 専用常駐機の OS 設定（`agent-host-omarchy`）

Home Manager は[適用スクリプトと設定](nix/modules/home/omarchy-always-on/)を配布します。5 分ごとの自動 switch は `/etc` や systemd の有効状態を変更しません。初回と設定更新時に常駐機の端末で次を実行します。

```sh
nix run .#switch -- agent-host-omarchy  # 自動 switch 済みなら省略
~/.local/bin/omarchy-apply-always-on --check
~/.local/bin/omarchy-apply-always-on --apply
~/.local/bin/omarchy-apply-always-on --check
```

`--check` は差分のあるパス・未有効ユニット・未設定の linger を表示して終了コード 1 を返します。一致すれば無出力で終了コード 0 です。`--apply` は差分のあるファイルだけを sudo で上書きし、必要な設定の再読み込み・ユニット有効化・ユーザー linger 有効化を行います。既存の独自設定は先に退避してください。

| 配置先・対象 | 常駐機での動作 |
| --- | --- |
| `/etc/systemd/logind.conf.d/40-agent-host-no-suspend.conf` | バッテリー・AC・ドック時の蓋閉じとアイドルを無視。画面ロックは Omarchy が継続 |
| `/etc/systemd/sleep.conf.d/10-agent-host-no-suspend.conf` | 手動操作も含め systemd のサスペンドと休止状態を無効化 |
| `/etc/NetworkManager/conf.d/40-wifi-powersave-off.conf` | Wi-Fi 省電力を既定で無効化。スキャン時の MAC アドレスもランダム化しないため、固定設置機に限定 |
| `/etc/ssh/sshd_config.d/10-omarchy-hardening.conf` | SSH ログインを公開鍵認証のみに限定し、`PermitRootLogin no` を強制（反映時に `sshd -t` で検証し、稼働中なら reload） |
| `/etc/systemd/system/battery-charge-limit.service` | 起動時に `BAT0` の充電上限を 80% に設定（`charge_control_end_threshold` がない機種では条件スキップ） |
| `loginctl enable-linger <user>` | 再起動後デスクトップ未ログイン時でも `dotfiles-auto-switch.timer` などのユーザーサービスを起動 |

logind・NetworkManager・sshd は変更時に設定だけを再読み込みします（`sshd` 自体は停止中なら起動しません）。Wi-Fi の省電力設定は次の接続時に反映されます。Broadcom BCM43602 のドライバー設定（Omarchy の `/etc/modprobe.d/brcmfmac.conf`）や機種固有の補正データは変更しません。SSH 経由では再起動やドライバーの抜き差しを避け、有線接続か本体操作を確保してから確認してください。

```sh
busctl introspect org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager | grep -E 'HandleLidSwitch|IdleAction '
NetworkManager --print-config | grep wifi.powersave
iw dev wlp2s0 get power_save  # インターフェース名は iw dev で確認
nmcli -f DEVICE,TYPE,STATE device
sudo sshd -T | grep -E '^(pubkeyauthentication|passwordauthentication|kbdinteractiveauthentication|permitrootlogin)'
systemctl is-enabled battery-charge-limit.service
loginctl show-user "$USER" -p Linger
```

蓋の 3 項目と `IdleAction` が `ignore`、省電力が `2`（実測 `off`）、SSH が鍵専用・`permitrootlogin no`、`battery-charge-limit.service` が `enabled`、`Linger=yes` であることを確認します。接続プロファイル固有の省電力設定は既定値より優先されます。無線が接続済みの状態で、別端末から Wi-Fi 側の IP に SSH 接続し、蓋を閉じた後も既存接続で操作でき、新規接続も通ることを AC・バッテリーの両方で確認します。

## 専用常駐機の SSH（`agent-host-darwin`）

[darwin/security.nix](nix/modules/darwin/security.nix) の `dotfiles.security.sshHardening.enable` で、SSH ログインを `tsuno` の公開鍵認証に限定します。Tailscale は GUI 版と CLI 版で管理方法が異なるため、既存の導入方法を維持します。macOS の「リモートログイン」も手動で管理し、Nix からは起動・停止しません。

1. 本体で操作できる状態で、利用する Tailscale をセットアップし、接続元と同じ Tailnet に参加します。接続元からの SSH を許可するアクセスルールを確認します。
2. 初回は本体で `nix run .#switch -- agent-host-darwin` を実行し、`ssh-keygen -lf ~/.ssh/authorized_keys` で接続元の公開鍵の指紋を照合します。既存機では切り替え前に鍵で接続できることを確認し、確認が終わるまで現在のセッションを残します。
3. `sudo /usr/sbin/sshd -t` が成功し、`sudo /usr/sbin/sshd -T` で `pubkeyauthentication yes`、`passwordauthentication no`、`kbdinteractiveauthentication no`、`permitrootlogin no`、`allowusers tsuno` になっていることを確認します。
4. 「システム設定 → 一般 → 共有 → リモートログイン」をオンにし、アクセスを `tsuno` に許可します。接続元から `ssh -S none -o PreferredAuthentications=publickey tsuno@<常駐機のTailscale名>` で新規接続を確認します。

`dotfiles.security.sshHardening.tailscaleOnly` は既定で `false` です。Tailnet 経由での接続を確認してから `true` にすると、送信元が [Tailscale のアドレス範囲](https://tailscale.com/docs/reference/reserved-ip-addresses)（`100.64.0.0/10`、`fd7a:115c:a1e0::/48`）の外にある接続を拒否します。LAN や localhost からの直接接続も対象です。送信元 IP だけでは Tailnet への所属を判定できないため、Tailscale 側のアクセス制御も維持してください。

## 専用常駐機のファイアウォール（`agent-host-darwin`）

`dotfiles.security.firewall.enable` で macOS のアプリケーションファイアウォールを有効にします。受信接続の一括拒否はオフにし、内蔵ソフトウェアと署名済みアプリの受信を自動で許可します。`dotfiles.security.firewall.enableStealthMode` は既定で `true` です。

反映後は「システム設定 → ネットワーク → ファイアウォール」で設定を確認し、SSH の新規接続、Colima 内のコンテナからの名前解決、Orca と Tailscale の通信を確認してください。

AirPlay レシーバーは手動で管理します。常駐機で受信しない場合は「システム設定 → 一般 → AirDrop および連係（または AirDrop と Handoff）→ AirPlay レシーバー」をオフにしてください。ファイアウォールを有効にしても、AirPlay や Colima の DNS の待ち受け自体は停止しません。

## 専用常駐機の GitHub 認証（`agent-host-darwin` / `agent-host-omarchy`）

常駐機プロファイルでは [programs/dev/gh.nix](nix/modules/home/programs/dev/gh.nix) の `dotfiles.githubAuth.onePassword.enable = true` により、会社 org に届く OAuth（`gho_*`）ではなく、1Password に保存した個人レポ限定の fine-grained PAT（`github_pat_*`）を `GH_TOKEN` として `gh` 実行時のみ注入します。`git` の HTTPS 認証も [programs/dev/git/default.nix](nix/modules/home/programs/dev/git/default.nix) からこのラッパー経由の `gh auth git-credential` に固定されます（`personal` / `work` プロファイルには影響しません）。

- 1Password CLI (`op`) は `agent-host-darwin` では Homebrew Cask `1password-cli`、非 Omarchy Linux では Home Manager（`pkgs._1password-cli`）から導入されます。Omarchy 常駐機（`profile.omarchy = true`）では Nix 優先 `PATH` 競合を防ぐため `home.packages` には含めず、`nix run .#switch -- <profile>` の Home Manager 成功後に `/usr/local/bin/op`（`root:onepassword-cli`, GID `31002`, `2755`・実体一致）を一般権限で確認し、差分がある場合のみ対話端末から固定 Nix ストア上の適用スクリプトを `sudo` 実行します（一致時は `sudo` を呼ばず、手動 `switch` の非対話時のみ保留を案内し、定期 `auto-switch` は通知・案内せず無権限のまま権限変更を保留します）。
- 無人取得には 1Password Service Account を使います。デスクトップアプリのロックや SSH 経由の生体認証プロンプトに依存しません。
- 取得した PAT は `github_pat_` プレフィックスを検証し、ユーザー専用の一時ディレクトリ（Linux は `$XDG_RUNTIME_DIR/dotfiles-gh-auth` の tmpfs、macOS は `$TMPDIR/dotfiles-gh-auth-<uid>`、権限 `0700` / ファイル `0600`）へ 1 時間キャッシュします。取得失敗時は keyring へフォールバックせず fail-closed で終了します。
- Omarchy は `op://Agents/GitHub/token` を使用。`~/.local/share/hermes-op/hermes-op.cred` は `systemd-creds --user`（名前 `hermes-op`）でこの端末用に暗号化した既存の資格情報。親は 0700、ファイルは 0600。復号失敗時は旧ファイルを自動使用しません。
- macOS の 1Password 参照先は `op://Agent-Hosts/github-agent-pat/token`、Service Account トークン配置先は `~/.config/agent-host/op-service-account-token`（`chmod 600`、Git 管理外）です。

### 初回セットアップ手順（ユーザー実施）

1. **GitHub で fine-grained PAT を発行**
   - GitHub → Settings → Developer settings → Personal access tokens → Fine-grained tokens → Generate new token
   - **Resource owner**: `2nod`（会社 org を選ばない）
   - **Expiration**: 期限付き（例: 90 日）
   - **Repository access**: `Only select repositories` → 常駐機で扱う個人レポのみ選択（例: `2nod/dotfiles` 等）
   - **Permissions**: 必要な最小権限のみ（例: Repository の `Contents: Read and write`、`Pull requests: Read and write`、`Issues: Read and write`、`Metadata: Read-only`、`Workflows` は不要なら付与しない）
2. **1Password の参照先を確認（既存のものは再発行しない）**
   - Omarchy は既存の読み取り専用 SA と `Agents` の `GitHub` 項目を利用。上記の暗号化ファイルを準備して手順4へ。以下は macOS のみ。
   - 常駐機専用の Vault（例: `Agent-Hosts`）を作成（Personal / Work Vault とは分離）
   - `Agent-Hosts` Vault 内に Item 名 `github-agent-pat`（カテゴリ: API Credential 等）を作成し、フィールド `token` に発行した `github_pat_...` を保存（参照先: `op://Agent-Hosts/github-agent-pat/token`）
   - 1Password Developer → Service Accounts で Service Account を作成し、**`Agent-Hosts` Vault のみ Read-only** 権限を付与して `ops_...` トークンを控える
3. **macOS に Service Account トークンを配置（Git 管理外）**
   ```sh
   install -d -m 700 ~/.config/agent-host
   umask 077
   printf '%s\n' '<OP_SERVICE_ACCOUNT_TOKEN>' > ~/.config/agent-host/op-service-account-token
   chmod 600 ~/.config/agent-host/op-service-account-token
   ```
4. **dotfiles を反映し、旧 OAuth 認証を破棄**
   - PR マージ後、`nix run .#switch -- agent-host-darwin` / `nix run .#switch -- agent-host-omarchy`（または 5 分ごとの自動 switch を待つ）
   - 両機で既存の OAuth（`gho_*`）を keyring から削除する（`gh auth logout` はラッパーをバイパスしてそのまま実行可能）:
     ```sh
     gh auth logout -h github.com
     ```
   - **GitHub 登録済みの SSH 鍵を常駐機に残さない**: GitHub のユーザー SSH 鍵は fine-grained PAT のようにレポ・org を絞れず、SAML SSO 非強制の org を含めアカウントの全レポに到達できてしまうため、常駐機の SSH 鍵（例: `~/.ssh/id_ed25519_darwin_agent` / `~/.ssh/id_ed25519_omarchy_agent`）は常駐機ピア間専用（GitHub 未登録）に分離する。GitHub 向けの `git@github.com:` 等は [programs/dev/git/default.nix](nix/modules/home/programs/dev/git/default.nix) の `url."https://github.com/".insteadOf` により自動で HTTPS（fine-grained PAT）へ統一される。

### 切り替え後の検証

```sh
# 1. GH_TOKEN 経由かつ fine-grained PAT (github_pat_*) であること（keyring OAuth が残っていないこと）
gh auth status

# 2. 許可した個人レポにアクセスできること
gh repo view 2nod/dotfiles --json nameWithOwner,viewerPermission

# 3. 会社 org に届かないこと（<COMPANY_ORG> / <COMPANY_REPO> は実際の名前に置換）
gh api user/orgs --jq '.[].login'                         # 会社 org が含まれない（空配列）
gh api "orgs/<COMPANY_ORG>/repos"                         # 404 / 403 または空
gh repo view "<COMPANY_ORG>/<COMPANY_REPO>"               # 失敗（Could not resolve / 404）
git ls-remote "https://github.com/<COMPANY_ORG>/<COMPANY_REPO>.git"  # 認証失敗

# 4. SSH 経路で GitHub に認証できないこと（GitHub 登録済み SSH 鍵が残っていないこと）
ssh -T git@github.com                                     # Permission denied (publickey)

# 5. 対象外の個人プライベートレポにも届かないこと（任意）
gh repo view "2nod/<UNSELECTED_PRIVATE_REPO>"             # 失敗（404）
```

### ローテーション手順・補助コマンド

#### 1. GitHub fine-grained PAT の定期更新（通常のローテーション）

各常駐機へのファイル配布や `switch` は不要で、1Password の 1 箇所を差し替えるだけです。

1. GitHub → Settings → Developer settings → Personal access tokens → Fine-grained tokens で対象 PAT を **Regenerate token**（同じレポ・権限を引き継いで期限延長）または新規発行する。
2. 1Password の `Agent-Hosts` Vault → `github-agent-pat` 項目の **`token` フィールド**（`op://Agent-Hosts/github-agent-pat/token`）を新しい `github_pat_...` に更新する。
3. 各常駐機はキャッシュ TTL（1 時間）以内に自動追従する。即時反映したい場合は各機で次を実行する:
   ```sh
   gh-auth-refresh
   ```
4. 新規発行した場合は、各機で `gh auth status` が通ることを確認したうえで GitHub 側の旧 PAT を削除（Delete）する。

> レポ追加・権限変更のみであれば PAT 文字列は変わらないため、GitHub 側の設定変更のみで即時反映されます（1Password の更新は不要）。

#### 2. 1Password Service Account トークンの更新・常駐機増設

Service Account トークン（`ops_...`）を漏洩対応等でローテーションする場合は次の手順で差し替えます（新規常駐機を増設するだけなら手順 2〜3 のみで `Personal` Vault に控えた既存トークンを配置）。

1. 新しい Service Account を `Agent-Hosts` Vault のみ Read-only 権限で作成し、表示された `ops_...` トークンを `Personal` Vault に控える（`Agent-Hosts` Vault には入れない）:
   ```sh
   op service-account create "agent-hosts-github-v2" --vault "Agent-Hosts:read_items"
   ```
2. 各常駐機（`darwin-01`・`omarchy-01`）のトークンファイルをシェル履歴に残らない形で差し替える:
   ```sh
   install -d -m 700 ~/.config/agent-host
   umask 077
   read -rs OP_SA_TOKEN && printf '%s\n' "$OP_SA_TOKEN" > ~/.config/agent-host/op-service-account-token && unset OP_SA_TOKEN
   chmod 600 ~/.config/agent-host/op-service-account-token
   ```
3. 各機で `gh-auth-refresh` を実行して取得成功を確認する。
4. 1Password.com → Developer → Service Accounts から旧 Service Account を削除（Revoke）する。

#### 3. 補助コマンド

- `gh-auth-refresh`: ローカルのトークンキャッシュを破棄して 1Password から即時再取得する。
- `gh-with-token <command> [args...]`: `gh` 以外のコマンドへ一時的に `GH_TOKEN` を渡して実行する（シェル環境へ常駐エクスポートしない）。

## 初回の手動設定

| 対象 | 行うこと |
| --- | --- |
| バッテリー最適化（常駐機のみ） | `batt` を使うプロファイルでは、システム設定の「バッテリー → 最適化されたバッテリー充電」を初回のみ手動で OFF にする |
| 専用常駐機のクレデンシャル分離（`agent-host-darwin`） | 自動 `switch` を有効にする前に、prod 認証情報や不要な個人鍵を置かず、GitHub トークン・1Password Vault・Tailscale ACL を常駐機向けに絞る |
| Antigravity CLI（移行時） | 手動配置していた `~/.local/bin/agy` がある場合は削除し、Homebrew Cask `antigravity-cli`（`/opt/homebrew/bin/agy`）へ統一する |
| AltTab / Raycast / Ice / SwiftBar / Stats | アプリの設定でログイン時の起動を確認する。独立した launchd agent は作らない |
| Ice / Stats | アイコンの仕分けやウィジェット構成をアプリで設定する。Nix が宣言する項目だけは switch で上書きされる |
| CLI・アプリの認証 | 各ツールでログインする。トークンを Git に保存しない |
| Lean | プロジェクトの `lean-toolchain` を用意する。elan が初回実行時に Lean 本体を取得する |
| herdr の追加プラグイン | [操作リファレンス](NOTES.md#herdr-と-hunk) の手順で導入する |
| agmsg | Claude Code で `/agmsg` を実行して初期化と team 登録を行う。engine と DB は `~/.agents/skills/agmsg/` に作られる |
| Pi / 共有スキル | [Pi の設定](pi) / [共有スキルの説明](.agents/README.md) を確認する |

スキル同期では agmsg のデータを削除しないよう除外しています。エージェントごとの配布先と除外設定は [agent-skills.nix](nix/modules/home/agent-skills.nix)、実行制限は [安全設定](codex/rules/README.md) を確認してください。
