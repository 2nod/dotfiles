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
  # Omarchy は desktopEnabled=false。CLI は dev/gh.nix で管理する。
  ++ lib.optionals (isOmarchy && pkgs.stdenv.hostPlatform.isLinux) [
    # このホストでは Nix の EGL 初期化に失敗するため、アプリ単位で無効化。
    (pkgs.symlinkJoin {
      name = "1password-omarchy";
      paths = [ pkgs.unstable._1password-gui ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        wrapProgram "$out/bin/1password" --add-flags --disable-gpu
      '';
    })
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
