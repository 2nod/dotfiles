{
  pkgs,
  lib,
  profile ? { },
  ...
}:
let
  isOmarchy = profile.omarchy or false;
in
{
  # Antigravity CLI (agy) is managed via Homebrew cask in nix/modules/darwin/homebrew.nix.
  # On Omarchy, agent CLI binaries are managed by Omarchy/pacman (plan B).
  home.packages = lib.optionals (!isOmarchy) [
    pkgs.llm-agents.cursor-agent
    pkgs.llm-agents.opencode
    pkgs.llm-agents.pi
  ];
}
