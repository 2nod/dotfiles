{
  config,
  dotfilesDir,
  ...
}:
{
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    config = {
      global = {
        warn_timeout = "0s";
        hide_env_diff = true;
      };
      # 自分の dotfiles 本家および Orca worktree のみ自動許可し、他リポジトリの .envrc は明示許可を維持する。
      whitelist = {
        prefix = [
          dotfilesDir
          "${config.home.homeDirectory}/orca/workspaces/dotfiles"
        ];
      };
    };
    stdlib = ''
      export DIRENV_LOG_FORMAT=""
    '';
  };
}
