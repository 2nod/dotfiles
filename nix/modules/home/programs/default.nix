{
  lib,
  profile ? { },
  ...
}:
let
  desktopEnabled = profile.desktop or true;
in
{
  imports = [
    ./agents/ai-tools.nix
    ./agents/pstack.nix
    ./agents/agent-observability.nix
    ./agents/pi.nix
    ./agents/opencode.nix
    ./agents/cursor.nix
    ./agents/codex.nix
    ./agents/claude-code
    ./editors/neovim.nix
    ./editors/cursor-ide.nix
    ./shell/starship.nix
    ./shell/direnv.nix
    ./shell/fish.nix
    ./dev/herdr.nix
    ./dev/mise.nix
    ./dev/git
    ./dev/delta.nix
    ./dev/lazygit
    ./dev/colima.nix
    ./desktop/ghostty.nix
  ]
  ++ lib.optionals desktopEnabled [
    ./desktop/cmux.nix
    ./desktop/swiftbar.nix
    ./desktop/ice.nix
    ./desktop/stats.nix
  ];
}
