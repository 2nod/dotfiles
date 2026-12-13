# 個人固有のプロファイル定義
# このファイルはリポジトリ管理のため、秘密情報は入れないでください

{
  "personal" = {
    user = "tsuno";
    # system = "aarch64-darwin"; # Apple Silicon / Intel を切り替える場合に明示
    # hostName = "tsuno-air"; # 任意。未指定なら変更しない
    # dotfilesディレクトリのパス（オプション、デフォルト: /Users/${user}/dotfiles）
    dotfilesDir = "/Users/tsuno/dotfiles";

    # home-manager側の設定を追加/上書きする場合（オプション）
    # configOverrides = { pkgs, ... }: { ... };

    # nix-darwin側の設定を追加/上書きする場合（オプション）
    # extraModules = [ ../../profiles/personal-darwin.nix ];
  };

  "work" = {
    user = "tsuno";
    # system = "aarch64-darwin"; # Apple Silicon / Intel を切り替える場合に明示
    # hostName = "tsuno-pro"; # 任意。未指定なら変更しない
    # dotfilesディレクトリのパス（オプション、デフォルト: /Users/${user}/dotfiles）
    dotfilesDir = "/Users/tsuno/dotfiles";
    colima = if builtins.pathExists ./work-colima.nix then import ./work-colima.nix else null;

    # home-manager側の設定を追加/上書きする場合（オプション）
    # configOverrides = { pkgs, ... }: { ... };

    # nix-darwin側の設定を追加/上書きする場合（オプション）
    # extraModules = [ ../../profiles/your-darwin.nix ];
  };

  "agent-host-darwin" = {
    user = "tsuno";
    dotfilesDir = "/Users/tsuno/dotfiles";
    # 連絡・個人メモ・重複端末・メニューバー補助を外し、エージェント実行と最低限の操作に絞る
    desktop = false;

    extraModules = [
      {
        dotfiles.security.sshHardening.enable = true;
        dotfiles.security.firewall.enable = true;
        dotfiles.alwaysOn = {
          enable = true;
          acDisplaySleep = 5;
          batteryChargeLimit = 80;
          autoSwitch.enable = true;
        };
      }
    ];

    configOverrides = _: {
      dotfiles.ssh.authorizedKeys = [
        (import ./ssh-keys.nix).museAgent
        (import ./ssh-keys.nix).omarchyAgent
      ];
    };
  };

  "agent-host-omarchy" = {
    system = "x86_64-linux";
    user = "twonod";
    githubUser = "2nod";
    dotfilesDir = "/home/twonod/dotfiles";
    desktop = false;
    # Omarchy manages the OS, agent CLI binaries (omarchy-agent-accounts), and
    # ~/.bashrc; Nix Home Manager owns agent configs, shared skills, and dev tools.
    omarchy = true;
    extraModules = [
      {
        dotfiles.homeAutoSwitch.enable = true;
        dotfiles.ssh.authorizedKeys = [
          (import ./ssh-keys.nix).museAgent
        ];
      }
    ];
  };
  # 新しい環境を追加する場合は、ここに追加してください
  # "新しいマシン名" = {
  #   user = "ユーザー名";
  #   # dotfilesDir = "/path/to/dotfiles";  # オプション
  #   configOverrides = { pkgs, ... }: { ... };
  # };
}
