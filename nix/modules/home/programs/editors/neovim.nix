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
      "--set"
      "NVIM_TYPESCRIPT_TSC"
      "${pkgs.typescript}/bin/tsc"
    ];
  };

  home.packages = [
    pkgs.efm-langserver
    pkgs.hadolint
    pkgs.unstable.oxfmt
    pkgs.unstable.oxlint
    pkgs.vimPlugins.telescope-fzf-native-nvim
    pkgs.typescript
  ];

  xdg.configFile."nvim/init.lua".enable = lib.mkForce false;

  home.activation.linkNvimConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${helpers.activation.mkLinkForce}
    link_force "${nvimDotfilesDir}" "${nvimConfigDir}"
  '';
}
