{ pkgs, ... }:
{
  # Antigravity CLI (agy) is managed via Homebrew cask in nix/modules/darwin/homebrew.nix.
  home.packages = [
    pkgs.llm-agents.cursor-agent
    pkgs.llm-agents.opencode
    pkgs.llm-agents.pi
  ];
}
