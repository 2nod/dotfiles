{
  lib,
  pkgs,
  config,
  profile ? { },
  dotfilesDir ? "${config.home.homeDirectory}/dotfiles",
  helpers,
  ...
}:
let
  configHome = config.xdg.configHome;
  homeDir = config.home.homeDirectory;
  desktopEnabled = profile.desktop or true;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  isOmarchy = profile.omarchy or false;
in
{
  home.activation.linkDotfiles = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    ${helpers.activation.mkLinkForce}

    ${lib.optionalString (isDarwin && desktopEnabled) ''
      link_force "${dotfilesDir}/wezterm" "${configHome}/wezterm"
    ''}
    ${lib.optionalString isDarwin ''
      link_force "${dotfilesDir}/karabiner" "${configHome}/karabiner"
    ''}
    link_force "${dotfilesDir}/efm-langserver" "${configHome}/efm-langserver"
    link_force "${dotfilesDir}/fish" "${configHome}/fish"
    link_force "${dotfilesDir}/zsh/zshenv" "${homeDir}/.zshenv"
    link_force "${dotfilesDir}/zsh/zshrc" "${homeDir}/.zshrc"
    ${lib.optionalString (!isOmarchy) ''
      link_force "${dotfilesDir}/bash/.bash_profile" "${homeDir}/.bash_profile"
      link_force "${dotfilesDir}/bash/.bashrc" "${homeDir}/.bashrc"
    ''}
  '';
}
