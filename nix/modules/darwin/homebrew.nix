{
  config,
  lib,
  user,
  profile ? { },
  ...
}:
let
  desktopEnabled = config.dotfiles.desktop.enable;
in
{
  # Homebrew formulae and casks are managed by nix-darwin.
  homebrew = {
    enable = true;
    taps = [
      "anthropics/tap"
      "stablyai/orca"
    ];
    # nix-darwin's cask options do not expose Homebrew's per-cask trust setting.
    extraConfig = ''
      cask "anthropics/tap/ant", trusted: true
    '';
    onActivation = {
      # Homebrew 7 disables `brew bundle install --cleanup`. Keep the
      # declarative cleanup behaviour through the supported --force-cleanup
      # flag below without emitting the obsolete --cleanup flag.
      cleanup = "none";
      autoUpdate = true;
      upgrade = true;
      extraFlags = [ "--force-cleanup" ];
    };
    brews = [
      "yarn"
      # CLI tools not installable from nixpkgs
      # (hunk: not packaged; herdr: 0.7.1 fails to build on darwin, DarwinSdkNotFound)
      "hunk"
      "herdr"
    ];
    # 自己更新する cask (slack, google-chrome など auto_updates true) は
    # アプリ自身が更新する。最近の Homebrew は auto_updates cask も upgrade
    # しようとするが、これらは root 所有で /Applications への上書きに sudo が
    # 要り、非対話の activation では失敗して中断・ステージング残骸を生む。
    # HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS=1 で upgrade 対象から外す
    # (下の system.activationScripts で brew.env に書き込む)。formulae と
    # 非自己更新 cask は従来どおり onActivation.upgrade で更新される。
    casks = [
      # 全プロファイル共通ベース（エージェント・認証・ブラウザ・基本操作）
      "1password-cli"
      "alt-tab"
      # Antigravity CLI (agy)。自動更新無効ラッパーで Homebrew が更新を管理する。
      "antigravity-cli"
      "claude"
      "codex-app"
      "cursor"
      "cursor-cli"
      "ghostty"
      "google-chrome"
      "karabiner-elements"
      "raycast"
      # tap 名まで書く。homebrew/cask 本体にも同名の orca (plotly) があり、
      # そちらは 2026-09-01 に Gatekeeper 不合格で disabled になった。
      # 短縮名は本体側に解決されるため brew bundle が必ず失敗する。
      "stablyai/orca/orca"
    ]
    ++ lib.optional (profile.onePasswordGui.enable or false) "1password"
    ++ lib.optionals desktopEnabled [
      # フルデスクトップ専用（連絡・個人アプリ・重複端末・メニューバー補助）
      "anki"
      "cmux"
      "discord"
      "grok-bot"
      # menu bar manager。stats / swiftbar でアイコンが増える分をここで畳む。
      "jordanbaird-ice"
      "nani"
      "notion"
      "obsidian"
      "slack"
      "stats"
      "swiftbar"
      "zoom"
    ];
  };

  # 自己更新 cask を activation の brew upgrade 対象から外す (homebrew.casks の
  # コメント参照)。activation の brew bundle は
  #   sudo --preserve-env=PATH --user=... --set-home env brew ...
  # で起動され PATH 以外の環境変数を捨てるため environment.variables では届かない。
  # 代わりに Homebrew が必ず読むグローバル設定 brew.env に書き込む。
  system.activationScripts.extraActivation.text = lib.mkAfter ''
    if [ -x /opt/homebrew/bin/brew ]; then
      mkdir -p /opt/homebrew/etc/homebrew
      printf '%s\n' \
        '# Managed by nix-darwin (dotfiles). 自己更新 cask を brew upgrade 対象から外す。' \
        'HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS=1' \
        '# XDG_CONFIG_HOME 自体は brew.env 経由で渡せない (HOMEBREW_ prefix のみ読む) ため、' \
        '# trust.json 探索用のフォールバック HOMEBREW_XDG_CONFIG_HOME で代替する。' \
        '# 無いと ~/.config/homebrew/trust.json ではなく ~/.homebrew/trust.json を見に行き、' \
        '# 個別に brew trust 済みの非公式 tap/formula が "untrusted" 扱いになる。' \
        'HOMEBREW_XDG_CONFIG_HOME=/Users/${user}/.config' \
        > /opt/homebrew/etc/homebrew/brew.env
    fi
  '';
}
