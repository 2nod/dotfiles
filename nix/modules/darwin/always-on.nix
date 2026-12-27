{
  config,
  lib,
  pkgs,
  user,
  profile ? { },
  profileName,
  ...
}:
let
  cfg = config.dotfiles.alwaysOn;
  autoSwitch = cfg.autoSwitch;
  dotfilesDir = profile.dotfilesDir or "/Users/${user}/dotfiles";

  autoSwitchScript = pkgs.writeShellScript "dotfiles-auto-switch" ''
    set -euo pipefail

    # root LaunchDaemon 実行時は環境変数による上書きを無効化し、Nix 宣言値に固定する。
    # 非 root 実行（nix/tests/auto-switch.py による回帰テスト）時のみテスト用の上書きを許す。
    if [ "$(/usr/bin/id -u)" -eq 0 ]; then
      DOTFILES_DIR=${lib.escapeShellArg dotfilesDir}
      REMOTE_URL=${lib.escapeShellArg autoSwitch.remoteUrl}
      BRANCH=${lib.escapeShellArg autoSwitch.branch}
      PROFILE_NAME=${lib.escapeShellArg profileName}
      TARGET_USER=${lib.escapeShellArg user}
      STATE_DIR=${lib.escapeShellArg autoSwitch.stateDir}
      LOCK_DIR="/var/run/dotfiles-auto-switch.lock"
      RUN_AS_USER_MODE="sudo"
      BUILD_CMD=""
      SWITCH_CMD=""
    else
      DOTFILES_DIR="''${DOTFILES_AUTO_SWITCH_REPO:-${dotfilesDir}}"
      REMOTE_URL="''${DOTFILES_AUTO_SWITCH_REMOTE:-${autoSwitch.remoteUrl}}"
      BRANCH="''${DOTFILES_AUTO_SWITCH_BRANCH:-${autoSwitch.branch}}"
      PROFILE_NAME="''${DOTFILES_AUTO_SWITCH_PROFILE:-${profileName}}"
      TARGET_USER="''${DOTFILES_AUTO_SWITCH_USER:-${user}}"
      STATE_DIR="''${DOTFILES_AUTO_SWITCH_STATE_DIR:-${autoSwitch.stateDir}}"
      LOCK_DIR="''${DOTFILES_AUTO_SWITCH_LOCK_DIR:-$STATE_DIR/lock}"
      RUN_AS_USER_MODE="''${DOTFILES_AUTO_SWITCH_RUN_AS_USER:-direct}"
      BUILD_CMD="''${DOTFILES_AUTO_SWITCH_BUILD_CMD:-}"
      SWITCH_CMD="''${DOTFILES_AUTO_SWITCH_SWITCH_CMD:-}"
    fi

    GIT="${pkgs.git}/bin/git"
    if [ -x /nix/var/nix/profiles/default/bin/nix ]; then
      NIX="/nix/var/nix/profiles/default/bin/nix"
    else
      NIX="${pkgs.nix}/bin/nix"
    fi
    if [ -x /nix/var/nix/profiles/default/bin/nix-env ]; then
      NIX_ENV="/nix/var/nix/profiles/default/bin/nix-env"
    else
      NIX_ENV="${pkgs.nix}/bin/nix-env"
    fi
    STATE_FILE="$STATE_DIR/applied-rev"

    log() {
      printf '%s [dotfiles-auto-switch] %s\n' "$(/bin/date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*"
    }

    run_as_user() {
      if [ "$RUN_AS_USER_MODE" = "sudo" ]; then
        /usr/bin/sudo --preserve-env=PATH -u "$TARGET_USER" -H "$@"
      else
        "$@"
      fi
    }

    /bin/mkdir -p "$STATE_DIR" "$(/usr/bin/dirname "$LOCK_DIR")"

    acquire_lock() {
      if /bin/mkdir "$LOCK_DIR" 2>/dev/null; then
        printf '%s\n' "$$" > "$LOCK_DIR/pid"
        return 0
      fi
      if [ -f "$LOCK_DIR/pid" ]; then
        existing_pid="$(/bin/cat "$LOCK_DIR/pid" 2>/dev/null || true)"
        if [ -n "$existing_pid" ] && /bin/kill -0 "$existing_pid" 2>/dev/null; then
          log "skip: already running (pid $existing_pid)"
          return 1
        fi
      fi
      log "removing stale lock: $LOCK_DIR"
      /bin/rm -rf "$LOCK_DIR"
      if /bin/mkdir "$LOCK_DIR" 2>/dev/null; then
        printf '%s\n' "$$" > "$LOCK_DIR/pid"
        return 0
      fi
      log "skip: lock contention"
      return 1
    }

    if ! acquire_lock; then
      exit 0
    fi
    trap '/bin/rm -rf "$LOCK_DIR"' EXIT

    if [ ! -d "$DOTFILES_DIR/.git" ]; then
      log "skip: dotfiles git repo not found at $DOTFILES_DIR"
      exit 0
    fi

    current_branch="$(run_as_user "$GIT" -C "$DOTFILES_DIR" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
    if [ "$current_branch" != "$BRANCH" ]; then
      log "skip: current branch is '$current_branch' (expected '$BRANCH')"
      exit 0
    fi

    is_clean() {
      [ -z "$(run_as_user "$GIT" -C "$DOTFILES_DIR" status --porcelain --untracked-files=normal)" ]
    }

    if ! is_clean; then
      log "skip: working tree has uncommitted changes"
      exit 0
    fi

    run_as_user "$GIT" -C "$DOTFILES_DIR" fetch --quiet --no-tags "$REMOTE_URL" "refs/heads/$BRANCH"

    local_rev="$(run_as_user "$GIT" -C "$DOTFILES_DIR" rev-parse HEAD)"
    remote_rev="$(run_as_user "$GIT" -C "$DOTFILES_DIR" rev-parse FETCH_HEAD)"
    applied_rev=""
    if [ -f "$STATE_FILE" ]; then
      applied_rev="$(/bin/cat "$STATE_FILE" 2>/dev/null || true)"
    fi

    if [ "$local_rev" = "$remote_rev" ] && [ "$applied_rev" = "$remote_rev" ]; then
      exit 0
    fi

    if [ "$local_rev" != "$remote_rev" ]; then
      if ! run_as_user "$GIT" -C "$DOTFILES_DIR" merge-base --is-ancestor "$local_rev" "$remote_rev"; then
        log "skip: local $BRANCH ($local_rev) diverged from remote ($remote_rev)"
        exit 0
      fi
      if ! is_clean; then
        log "skip: working tree became dirty before fast-forward"
        exit 0
      fi
      log "fast-forwarding $BRANCH: $local_rev -> $remote_rev"
      run_as_user "$GIT" -C "$DOTFILES_DIR" merge --ff-only --quiet FETCH_HEAD
    fi

    head_after="$(run_as_user "$GIT" -C "$DOTFILES_DIR" rev-parse HEAD)"
    if [ "$head_after" != "$remote_rev" ] || ! is_clean; then
      log "skip: repo state changed before switch"
      exit 0
    fi

    log "building profile=$PROFILE_NAME rev=$remote_rev"
    if [ -n "$BUILD_CMD" ]; then
      system_out="$("$BUILD_CMD" "$DOTFILES_DIR" "$PROFILE_NAME" "$remote_rev")"
    else
      system_out="$(run_as_user "$NIX" build --no-link --print-out-paths --accept-flake-config "$DOTFILES_DIR#darwinConfigurations.$PROFILE_NAME.system")"
    fi

    if [ -z "$system_out" ]; then
      log "error: build returned empty system path"
      exit 1
    fi

    if ! is_clean; then
      log "skip: working tree became dirty during build"
      exit 0
    fi

    log "switching profile=$PROFILE_NAME rev=$remote_rev system=$system_out"
    if [ -n "$SWITCH_CMD" ]; then
      "$SWITCH_CMD" "$DOTFILES_DIR" "$PROFILE_NAME" "$remote_rev" "$system_out"
    else
      case "$system_out" in
        /nix/store/*) ;;
        *)
          log "error: unexpected system store path: $system_out"
          exit 1
          ;;
      esac
      if [ ! -x "$system_out/activate" ]; then
        log "error: built system path is missing executable activate: $system_out"
        exit 1
      fi
      export HOME=~root
      export NIX_REMOTE="''${NIX_REMOTE:-daemon}"
      "$NIX_ENV" -p /nix/var/nix/profiles/system --set "$system_out"
      "$system_out/activate"
    fi

    printf '%s\n' "$remote_rev" > "$STATE_FILE.tmp"
    /bin/mv "$STATE_FILE.tmp" "$STATE_FILE"
    log "applied profile=$PROFILE_NAME rev=$remote_rev"
  '';
in
{
  # 常駐機（エージェント実行環境）向けの opt-in モジュール。
  # 既定では無効。personal / agent-host-darwin のように常駐運用するプロファイルの extraModules から
  # `dotfiles.alwaysOn.enable = true;` で有効化する。
  #
  # 方針:
  # - AC 電源接続時（pmset -c）のみスリープを抑止し、バッテリー駆動時（pmset -b）は
  #   変更しない（持ち出したときの通常スリープを保つ）。
  # - 充電上限は Apple Silicon SMC を制御する batt の root LaunchDaemon で管理する。
  #   macOS 標準の「最適化されたバッテリー充電」は batt と競合するため初回のみ手動で OFF にする。
  # - autoSwitch は Pull 型（GitOps）で、固定の remoteUrl / branch（既定は origin/main）の
  #   fast-forward のみを root LaunchDaemon で適用する。未コミット変更や分岐があれば安全にスキップする。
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

    autoSwitch = {
      enable = lib.mkEnableOption "periodic pull-based darwin-rebuild switch from remote main";

      intervalSeconds = lib.mkOption {
        type = lib.types.ints.positive;
        default = 300;
        description = "origin/main の更新を確認する間隔（秒）。";
      };

      remoteUrl = lib.mkOption {
        type = lib.types.str;
        default = "https://github.com/2nod/dotfiles.git";
        description = "自動反映で取得する固定のリモート URL。";
      };

      branch = lib.mkOption {
        type = lib.types.str;
        default = "main";
        description = "自動反映の対象ブランチ名。";
      };

      stateDir = lib.mkOption {
        type = lib.types.str;
        default = "/var/db/dotfiles-auto-switch";
        description = "適用済み revision を保存するディレクトリ。";
      };

      logPath = lib.mkOption {
        type = lib.types.str;
        default = "/var/log/dotfiles-auto-switch.log";
        description = "自動反映デーモンの標準出力・エラーログの保存先。";
      };

      package = lib.mkOption {
        type = lib.types.package;
        readOnly = true;
        default = autoSwitchScript;
        description = "生成される auto-switch スクリプト（テスト・検査用）。";
      };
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
      (lib.mkIf autoSwitch.enable {
        # nix-darwin は plist 差分時に当該 daemon を unload するため、依存更新で
        # store パスが変わるたびに自身を停止させないよう固定の /etc 経由で起動する。
        environment.etc."dotfiles-auto-switch".source = autoSwitchScript;

        # switch 中の再帰起動を避けるため RunAtLoad = false とし、StartInterval のみで定期実行する。
        launchd.daemons.dotfiles-auto-switch = {
          serviceConfig = {
            ProgramArguments = [ "/etc/dotfiles-auto-switch" ];
            StartInterval = autoSwitch.intervalSeconds;
            RunAtLoad = false;
            ProcessType = "Background";
            LowPriorityIO = true;
            StandardOutPath = autoSwitch.logPath;
            StandardErrorPath = autoSwitch.logPath;
            EnvironmentVariables = {
              PATH = "/run/current-system/sw/bin:/nix/var/nix/profiles/default/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
            };
          };
        };
      })
    ]
  );
}
