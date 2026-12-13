{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.alwaysOn;
in
{
  # 常駐機（エージェント実行環境）向けの opt-in モジュール。
  # 既定では無効。personal のように常駐運用するプロファイルの extraModules から
  # `dotfiles.alwaysOn.enable = true;` で有効化する。
  #
  # 方針:
  # - AC 電源接続時（pmset -c）のみスリープを抑止し、バッテリー駆動時（pmset -b）は
  #   変更しない（メイン機として持ち出したときの通常スリープを保つ）。
  # - 充電上限は Apple Silicon SMC を制御する batt の root LaunchDaemon で管理する。
  #   macOS 標準の「最適化されたバッテリー充電」は batt と競合するため初回のみ手動で OFF にする。
  # - Tailscale・FileVault は既存系統を尊重し、ここでは二重登録・自動変更しない。
  #   FileVault ON のまま計画再起動で無人復帰したいときは `sudo fdesetup authrestart` を使う。
  options.dotfiles.alwaysOn = {
    enable = lib.mkEnableOption "always-on agent host power and battery settings";

    acSleep = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 0;
      description = "AC 電源接続時の本体スリープまでの分数（0 で無効）。";
    };

    acDisplaySleep = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 10;
      description = "AC 電源接続時のディスプレイ消灯までの分数（0 で常時点灯）。";
    };

    wakeOnLan = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "AC 電源接続時に Wake on LAN (womp) を有効にするか。";
    };

    tcpKeepAlive = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "AC 電源接続時に tcpkeepalive を有効にするか。";
    };

    restartAfterFreeze = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "システムフリーズ後に自動再起動するか。";
    };

    batteryChargeLimit = lib.mkOption {
      type = lib.types.nullOr (lib.types.ints.between 20 100);
      default = 80;
      description = "Apple Silicon MacBook の充電上限（%）。null で batt を導入しない。";
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        power.restartAfterFreeze = cfg.restartAfterFreeze;

        system.activationScripts.postActivation.text = lib.mkAfter ''
          /usr/bin/pmset -c \
            sleep ${toString cfg.acSleep} \
            displaysleep ${toString cfg.acDisplaySleep} \
            womp ${if cfg.wakeOnLan then "1" else "0"} \
            tcpkeepalive ${if cfg.tcpKeepAlive then "1" else "0"}
        '';
      }
      (lib.mkIf (cfg.batteryChargeLimit != null && pkgs.stdenv.hostPlatform.isAarch64) {
        homebrew.brews = [ "batt" ];

        # Homebrew の `brew services start batt` とは併用せず、nix-darwin の
        # root LaunchDaemon 一本で管理する。
        launchd.daemons.batt = {
          serviceConfig = {
            ProgramArguments = [
              "/opt/homebrew/opt/batt/bin/batt"
              "daemon"
              "--always-allow-non-root-access"
              "--config=/opt/homebrew/etc/batt.json"
            ];
            RunAtLoad = true;
            KeepAlive = true;
            ProcessType = "Interactive";
            StandardOutPath = "/opt/homebrew/var/log/batt.log";
            StandardErrorPath = "/opt/homebrew/var/log/batt.log";
          };
        };

        # homebrew の実行後に batt デーモン起動と充電上限を冪等反映する。
        system.activationScripts.postActivation.text = lib.mkAfter ''
          if [ -x /opt/homebrew/opt/batt/bin/batt ]; then
            mkdir -p /opt/homebrew/etc /opt/homebrew/var/log
            /bin/launchctl kickstart system/org.nixos.batt 2>/dev/null || true
            batt_applied=0
            for _ in 1 2 3 4 5; do
              if /opt/homebrew/opt/batt/bin/batt limit ${toString cfg.batteryChargeLimit} >/dev/null 2>&1; then
                batt_applied=1
                break
              fi
              sleep 1
            done
            if [ "$batt_applied" -ne 1 ]; then
              echo "Warning: batt limit ${toString cfg.batteryChargeLimit} failed (daemon may still be starting)." >&2
            fi
          fi
        '';
      })
    ]
  );
}
