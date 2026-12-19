{
  pkgs,
  lib,
  profile ? { },
  ...
}:
let
  desktopEnabled = profile.desktop or true;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  isOmarchy = profile.omarchy or false;
in
{
  # Generic CLI packages that don't have a dedicated programs/<tool>/ module.
  # Tool-specific packages live alongside their config in programs/<tool>/default.nix.
  home.packages = [
    pkgs.bat
    pkgs.bun
    pkgs.deno
    # Provides lean/lake proxies; each project selects Lean via lean-toolchain.
    pkgs.elan
    pkgs.eza
    pkgs.fzf
    pkgs.ghq
    pkgs.git-worktreeinclude
    pkgs.lazygit
    pkgs.lazydocker
    pkgs.google-cloud-sdk
    pkgs.pnpm
    pkgs.starship
    pkgs.rclone
    pkgs.ripgrep
    pkgs.roots
    # stable nixpkgs still ships the old v1 CLI (no `network-volume`/`nv`
    # command group); pkgs.unstable tracks upstream's v2 releases.
    pkgs.unstable.runpodctl
    pkgs.terraform
    pkgs.pyright
    pkgs.ruff
    pkgs.uv
    pkgs.wrangler
    pkgs.yazi
    pkgs.zoxide
  ]
  ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux && (desktopEnabled || isOmarchy)) [
    (
      if profile.onePasswordDisableGpu or false then
        pkgs.symlinkJoin {
          name = "1password-no-gpu";
          paths = [ pkgs.unstable._1password-gui ];
          nativeBuildInputs = [ pkgs.makeWrapper ];
          postBuild = ''
            wrapProgram "$out/bin/1password" --add-flags --disable-gpu
          '';
        }
      else
        pkgs.unstable._1password-gui
    )
  ]
  ++ lib.optionals isOmarchy [
    (
      if profile.ankiIntelVaapi or false then
        pkgs.symlinkJoin {
          name = "anki-intel-vaapi";
          paths = [ pkgs.unstable.anki ];
          nativeBuildInputs = [ pkgs.makeWrapper ];
          postBuild = ''
            for bin in anki ankiw; do
              if [ -e "$out/bin/$bin" ]; then
                wrapProgram "$out/bin/$bin" --set LIBVA_DRIVERS_PATH "${pkgs.unstable.intel-media-driver}/lib/dri"
              fi
            done
          '';
        }
      else
        pkgs.unstable.anki
    )
  ]
  ++ lib.optionals (!isOmarchy) [
    pkgs.mise
  ]
  ++ lib.optionals isDarwin [
    pkgs.colima
    pkgs.docker_29
  ]
  ++ lib.optionals desktopEnabled [
    pkgs.spotify
    pkgs.wezterm
  ];
}
