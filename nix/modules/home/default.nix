{ lib, ... }:
{
  imports = [
    ./agent-skills.nix
    ./auto-switch.nix
    ./packages.nix
    ./dotfiles.nix
    ./ssh-authorized-keys.nix
    ./ssh-agent-hosts.nix
    ./programs
  ];

  _module.args.helpers = import ../lib/helpers { inherit lib; };

  home.stateVersion = "24.11";

  programs.home-manager.enable = true;
}
