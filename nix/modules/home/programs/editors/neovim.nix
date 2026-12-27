{
  lib,
  config,
  dotfilesDir,
  pkgs,
  helpers,
  ...
}:
let
  nvimDotfilesDir = "${dotfilesDir}/nvim";
  nvimConfigDir = "${config.xdg.configHome}/nvim";
  treesitterGrammars = pkgs.vimPlugins.nvim-treesitter.withAllGrammars;
in
{
  programs.neovim = {
    enable = true;
    withRuby = false;
    withPython3 = false;
    extraWrapperArgs = [
      "--set"
      "TREESITTER_GRAMMARS"
      "${treesitterGrammars}"
      "--set"
      "TELESCOPE_FZF_NATIVE"
      "${pkgs.vimPlugins.telescope-fzf-native-nvim}"
    ];
  };

  home.packages = [
    pkgs.efm-langserver
    pkgs.hadolint
    pkgs.unstable.oxfmt
    pkgs.unstable.oxlint
    pkgs.vimPlugins.telescope-fzf-native-nvim
    # TypeScript 7 は tsc を提供する。既存の LSP 名を保ち、他の tsc を隠さない。
    (pkgs.linkFarm "tsgo" { "bin/tsgo" = "${pkgs.typescript}/bin/tsc"; })
  ];

  xdg.configFile."nvim/init.lua".enable = lib.mkForce false;

  home.activation.linkNvimConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${helpers.activation.mkLinkForce}
    link_force "${nvimDotfilesDir}" "${nvimConfigDir}"
  '';
}
