{
  config,
  lib,
  pkgs,
  dotfilesDir,
  profileName,
  ...
}:
let
  cfg = config.dotfiles.homeAutoSwitch;

  autoSwitchScript = pkgs.writeShellScript "dotfiles-auto-switch" ''
    set -euo pipefail

    DOTFILES_DIR="''${DOTFILES_AUTO_SWITCH_REPO:-${dotfilesDir}}"
    REMOTE_URL="''${DOTFILES_AUTO_SWITCH_REMOTE:-${cfg.remoteUrl}}"
    BRANCH="''${DOTFILES_AUTO_SWITCH_BRANCH:-${cfg.branch}}"
    PROFILE_NAME="''${DOTFILES_AUTO_SWITCH_PROFILE:-${profileName}}"
    STATE_DIR="''${DOTFILES_AUTO_SWITCH_STATE_DIR:-${cfg.stateDir}}"
    LOCK_DIR="''${DOTFILES_AUTO_SWITCH_LOCK_DIR:-$STATE_DIR/lock}"
    BUILD_CMD="''${DOTFILES_AUTO_SWITCH_BUILD_CMD:-}"
    SWITCH_CMD="''${DOTFILES_AUTO_SWITCH_SWITCH_CMD:-}"

    GIT="${pkgs.git}/bin/git"
    if [ -x /nix/var/nix/profiles/default/bin/nix ]; then
      NIX="/nix/var/nix/profiles/default/bin/nix"
    else
      NIX="${pkgs.nix}/bin/nix"
    fi
    STATE_FILE="$STATE_DIR/applied-rev"

    export PATH="/nix/var/nix/profiles/default/bin:${config.home.homeDirectory}/.local/state/home-manager/gcroots/current-home/home-path/bin:/usr/local/bin:/usr/bin:/bin:''${PATH:-}"

    log() {
      printf '%s [dotfiles-auto-switch] %s\n' "$(${pkgs.coreutils}/bin/date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*"
    }

    ${pkgs.coreutils}/bin/mkdir -p "$STATE_DIR" "$(${pkgs.coreutils}/bin/dirname "$LOCK_DIR")"

    acquire_lock() {
      if ${pkgs.coreutils}/bin/mkdir "$LOCK_DIR" 2>/dev/null; then
        printf '%s\n' "$$" > "$LOCK_DIR/pid"
        return 0
      fi
      if [ -f "$LOCK_DIR/pid" ]; then
        existing_pid="$(${pkgs.coreutils}/bin/cat "$LOCK_DIR/pid" 2>/dev/null || true)"
        if [ -n "$existing_pid" ] && kill -0 "$existing_pid" 2>/dev/null; then
          log "skip: already running (pid $existing_pid)"
          return 1
        fi
      fi
      log "removing stale lock: $LOCK_DIR"
      ${pkgs.coreutils}/bin/rm -rf "$LOCK_DIR"
      if ${pkgs.coreutils}/bin/mkdir "$LOCK_DIR" 2>/dev/null; then
        printf '%s\n' "$$" > "$LOCK_DIR/pid"
        return 0
      fi
      log "skip: lock contention"
      return 1
    }

    if ! acquire_lock; then
      exit 0
    fi
    trap '${pkgs.coreutils}/bin/rm -rf "$LOCK_DIR"' EXIT

    if [ ! -d "$DOTFILES_DIR/.git" ]; then
      log "skip: dotfiles git repo not found at $DOTFILES_DIR"
      exit 0
    fi

    current_branch="$("$GIT" -C "$DOTFILES_DIR" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
    if [ "$current_branch" != "$BRANCH" ]; then
      log "skip: current branch is '$current_branch' (expected '$BRANCH')"
      exit 0
    fi

    is_clean() {
      [ -z "$("$GIT" -C "$DOTFILES_DIR" status --porcelain --untracked-files=normal)" ]
    }

    if ! is_clean; then
      log "skip: working tree has uncommitted changes"
      exit 0
    fi

    "$GIT" -C "$DOTFILES_DIR" fetch --quiet --no-tags "$REMOTE_URL" "refs/heads/$BRANCH"

    local_rev="$("$GIT" -C "$DOTFILES_DIR" rev-parse HEAD)"
    remote_rev="$("$GIT" -C "$DOTFILES_DIR" rev-parse FETCH_HEAD)"
    applied_rev=""
    if [ -f "$STATE_FILE" ]; then
      applied_rev="$(${pkgs.coreutils}/bin/cat "$STATE_FILE" 2>/dev/null || true)"
    fi

    if [ "$local_rev" = "$remote_rev" ] && [ "$applied_rev" = "$remote_rev" ]; then
      exit 0
    fi

    if [ "$local_rev" != "$remote_rev" ]; then
      if ! "$GIT" -C "$DOTFILES_DIR" merge-base --is-ancestor "$local_rev" "$remote_rev"; then
        log "skip: local $BRANCH ($local_rev) diverged from remote ($remote_rev)"
        exit 0
      fi
      if ! is_clean; then
        log "skip: working tree became dirty before fast-forward"
        exit 0
      fi
      log "fast-forwarding $BRANCH: $local_rev -> $remote_rev"
      "$GIT" -C "$DOTFILES_DIR" merge --ff-only --quiet FETCH_HEAD
    fi

    head_after="$("$GIT" -C "$DOTFILES_DIR" rev-parse HEAD)"
    if [ "$head_after" != "$remote_rev" ] || ! is_clean; then
      log "skip: repo state changed before switch"
      exit 0
    fi

    log "building profile=$PROFILE_NAME rev=$remote_rev"
    if [ -n "$BUILD_CMD" ]; then
      system_out="$("$BUILD_CMD" "$DOTFILES_DIR" "$PROFILE_NAME" "$remote_rev")"
    else
      system_out="$("$NIX" build --no-link --print-out-paths --accept-flake-config "$DOTFILES_DIR#homeConfigurations.$PROFILE_NAME.activationPackage")"
    fi

    if [ -z "$system_out" ]; then
      log "error: build returned empty activationPackage path"
      exit 1
    fi

    if ! is_clean; then
      log "skip: working tree became dirty during build"
      exit 0
    fi

    log "switching profile=$PROFILE_NAME rev=$remote_rev activation=$system_out"
    if [ -n "$SWITCH_CMD" ]; then
      "$SWITCH_CMD" "$DOTFILES_DIR" "$PROFILE_NAME" "$remote_rev" "$system_out"
    else
      case "$system_out" in
        /nix/store/*) ;;
        *)
          log "error: unexpected activationPackage store path: $system_out"
          exit 1
          ;;
      esac
      if [ ! -x "$system_out/activate" ]; then
        log "error: built activationPackage is missing executable activate: $system_out"
        exit 1
      fi
      HOME_MANAGER_BACKUP_EXT="before-home-manager" "$system_out/activate"
    fi

    printf '%s\n' "$remote_rev" > "$STATE_FILE.tmp"
    ${pkgs.coreutils}/bin/mv "$STATE_FILE.tmp" "$STATE_FILE"
    log "applied profile=$PROFILE_NAME rev=$remote_rev"
  '';
in
{
  # Linux 常駐機向けの Pull 型（GitOps）自動 home-manager switch モジュール。
  # darwin/always-on.nix の autoSwitch と同じ安全条件（固定 remoteUrl / branch の
  # fast-forward のみ、未コミット変更や分岐・別ブランチ時は安全スキップ）を
  # systemd user timer で定期実行する。
  options.dotfiles.homeAutoSwitch = {
    enable = lib.mkEnableOption "periodic pull-based home-manager switch from remote main";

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
      default = "${config.xdg.stateHome}/dotfiles-auto-switch";
      description = "適用済み revision を保存するディレクトリ。";
    };

    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = autoSwitchScript;
      description = "生成される auto-switch スクリプト（テスト・検査用）。";
    };
  };

  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
    systemd.user.services.dotfiles-auto-switch = {
      Unit = {
        Description = "Pull-based home-manager switch for dotfiles (${profileName})";
        After = [ "network-online.target" ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${autoSwitchScript}";
        IOSchedulingClass = "idle";
      };
    };

    systemd.user.timers.dotfiles-auto-switch = {
      Unit = {
        Description = "Periodic pull-based home-manager switch for dotfiles (${profileName})";
      };
      Timer = {
        OnBootSec = "2m";
        OnUnitActiveSec = "${toString cfg.intervalSeconds}s";
        Persistent = true;
      };
      Install = {
        WantedBy = [ "timers.target" ];
      };
    };
  };
}
