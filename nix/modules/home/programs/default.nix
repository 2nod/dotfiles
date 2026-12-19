{
  lib,
  hostSystem,
  profile ? { },
  ...
}:
let
  desktopEnabled = profile.desktop or true;
  isDarwin = lib.hasSuffix "-darwin" hostSystem;
  isOmarchy = profile.omarchy or false;
in
{
  imports = [
    ./agents/ai-tools.nix
    ./agents/pstack.nix
    ./agents/agent-observability.nix
    ./agents/pi.nix
    ./agents/opencode.nix
    ./agents/codex.nix
    ./agents/claude-code
    ./editors/neovim.nix
    ./shell/starship.nix
    ./shell/direnv.nix
    ./shell/fish.nix
    ./dev/herdr.nix
    ./dev/mise.nix
    ./dev/gh.nix
    ./dev/git
    ./dev/delta.nix
    ./dev/lazygit
  ]
  ++ lib.optionals isOmarchy [
    ./desktop/anki
  ]
  ++ lib.optionals (!isOmarchy) [
    ./agents/cursor.nix
  ]
  ++ lib.optionals isDarwin [
    ./dev/colima.nix
  ]
  ++ lib.optionals (isDarwin || desktopEnabled) [
    ./editors/cursor-ide.nix
    ./desktop/ghostty.nix
  ]
  ++ lib.optionals (isDarwin && desktopEnabled) [
    ./desktop/cmux.nix
    ./desktop/swiftbar.nix
    ./desktop/ice.nix
    ./desktop/stats.nix
  ];
}
