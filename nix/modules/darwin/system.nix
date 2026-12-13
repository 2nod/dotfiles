{
  self,
  lib,
  user,
  hostSystem,
  pkgs,
  profile ? { },
  ...
}:
let
  profileColima = profile.colima or { };
  colima = {
    vmType = (profileColima.vmType or "vz");
    rosetta = (profileColima.rosetta or false);
  };
  installRosetta = colima.vmType == "vz" && colima.rosetta;
in
{
  options.dotfiles.desktop.enable = lib.mkOption {
    type = lib.types.bool;
    default = profile.desktop or true;
    description = "個人デスクトップ向け GUI アプリ・常駐設定を含めるか。";
  };

  config = {
    # flake.nix の nixConfig が指定する cache.numtide.com を、この user が
    # trusted-user でなくても使えるようにする。
    #
    # substituter と公開鍵は restricted setting で、trusted-user 以外が
    # client 側から指定しても無視される。そのままだと llm-agents のように
    # numtide の cache から配られる前提の package が source build に落ちる。
    #
    # trusted-users に user を足す方法は取らない。あれは任意の substituter を
    # 受け入れる権限になる。ここでは鍵の分かっている 1 つの cache だけを許す。
    #
    # 書き先は nix.custom.conf。/etc/nix/nix.conf は Determinate Nix が
    # 所有し「変更するな、置き換える」と宣言しており、user の追記は
    # nix.custom.conf に置くよう !include されている。
    system.activationScripts.extraActivation.text = lib.mkAfter ''
      mkdir -p /etc/nix
      printf '%s\n' \
        '# Managed by nix-darwin (dotfiles).' \
        'extra-trusted-substituters = https://cache.numtide.com' \
        'extra-trusted-public-keys = niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g=' \
        > /etc/nix/nix.custom.conf
    '';

    # Determinate Nix manages the daemon; disable nix-darwin's Nix management.
    nix.enable = false;

    nixpkgs.config = {
      allowUnfree = true;
    };

    users.users.${user} = {
      home = "/Users/${user}";
      shell = pkgs.fish;
      ignoreShellProgramCheck = true;
    };

    # Apply user-scoped defaults for the primary login user.
    system.primaryUser = user;

    # Allow Touch ID for sudo in local terminals (including tmux / subshells).
    # Over SSH without Touch ID, macOS falls back to password authentication.
    security.pam.services.sudo_local = {
      touchIdAuth = true;
      reattach = true;
    };

    fonts.packages = with pkgs; [
      udev-gothic
      udev-gothic-nf
    ];

    # With nix.enable = false, configure Nix settings in /etc/nix/nix.conf.

    # Add fish to system shells; fish config lives in dotfiles.
    environment.shells = [ pkgs.fish ];

    system.activationScripts.postActivation.text = lib.mkAfter ''
      ${lib.optionalString installRosetta ''
        if [ "$(uname -m)" = "arm64" ]; then
          if /usr/sbin/pkgutil --pkg-info com.apple.pkg.RosettaUpdateAuto >/dev/null 2>&1; then
            echo "Rosetta 2 already installed; skipping."
          else
            echo "Installing Rosetta 2..."
            if ! /usr/sbin/softwareupdate --install-rosetta --agree-to-license; then
              echo "Rosetta 2 installation failed" >&2
              exit 1
            fi
          fi
        fi
      ''}

      current_shell="$(/usr/bin/dscl . -read /Users/${user} UserShell 2>/dev/null | /usr/bin/awk '{print $2}')"
      if [ "$current_shell" = "${pkgs.fish}/bin/fish" ]; then
        echo "Login shell already set to fish; skipping."
      else
        echo "Setting login shell to fish..."
        if ! chsh -s ${pkgs.fish}/bin/fish ${user}; then
          echo "Failed to change login shell for ${user}" >&2
          exit 1
        fi
      fi
    '';

    # Set Git commit hash for darwin-version.
    system.configurationRevision = self.rev or self.dirtyRev or null;

    # Used for backwards compatibility, please read the changelog before changing.
    # $ darwin-rebuild changelog
    system.stateVersion = 6;

    # The platform the configuration will be used on.
    nixpkgs.hostPlatform = hostSystem;
  };
}
