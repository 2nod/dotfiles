# 個人固有のプロファイル定義
# このファイルはリポジトリ管理のため、秘密情報は入れないでください

let
  sshKeys = import ./ssh-keys.nix;
  agentHosts = import ./agent-hosts.nix;

  mkDarwinAgentHost =
    hostName:
    let
      host = agentHosts.${hostName};
    in
    {
      user = host.user;
      system = host.system;
      dotfilesDir = "/Users/${host.user}/dotfiles";
      # 連絡・個人メモ・重複端末・メニューバー補助を外し、エージェント実行と最低限の操作に絞る
      desktop = false;

      extraModules = [
        {
          dotfiles.security.sshHardening.enable = true;
          dotfiles.alwaysOn = {
            enable = true;
            acDisplaySleep = 5;
            batteryChargeLimit = 80;
            autoSwitch.enable = true;
          };
        }
      ];

      configOverrides = _: {
        dotfiles.ssh.agentHosts = {
          selfHost = hostName;
          hosts = agentHosts;
          extraAuthorizedKeys = [ sshKeys.museAgent ];
        };
      };
    };

  mkOmarchyAgentHost =
    hostName:
    let
      host = agentHosts.${hostName};
    in
    {
      system = host.system;
      user = host.user;
      githubUser = host.githubUser or host.user;
      dotfilesDir = "/home/${host.user}/dotfiles";
      desktop = false;
      # Omarchy manages the OS, agent CLI binaries (omarchy-agent-accounts), and
      # ~/.bashrc; Nix Home Manager owns agent configs, shared skills, and dev tools.
      omarchy = true;

      extraModules = [
        {
          dotfiles.homeAutoSwitch.enable = true;
          dotfiles.ssh.agentHosts = {
            selfHost = hostName;
            hosts = agentHosts;
            extraAuthorizedKeys = [ sshKeys.museAgent ];
          };
        }
      ];
    };
in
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

  # 個体名ベースの常駐エージェント機プロファイル（2号機以降は agent-hosts.nix へ追加してここに1行足す）
  "darwin-01" = mkDarwinAgentHost "darwin-01";
  "omarchy-01" = mkOmarchyAgentHost "omarchy-01";

  # 稼働中 autoSwitch との後方互換エイリアス（1号機を指す）
  "agent-host-darwin" = mkDarwinAgentHost "darwin-01";
  "agent-host-omarchy" = mkOmarchyAgentHost "omarchy-01";
}
