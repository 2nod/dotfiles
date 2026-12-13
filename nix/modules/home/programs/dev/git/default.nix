{
  config,
  lib,
  helpers,
  profile ? { },
  ...
}:
let
  isOmarchy = profile.omarchy or false;
  user = helpers.mkUser config profile;
  aliasesFile = ./aliases;
in
{
  programs.git = {
    enable = true;

    settings = {
      core.hooksPath = "${config.home.homeDirectory}/.config/git/hooks";
      user = {
        name = user.username;
        email = user.email;
      };
      ghq.root = [
        "${config.home.homeDirectory}/ghq"
        "${config.home.homeDirectory}/src"
      ];
    }
    // lib.optionalAttrs isOmarchy {
      init.defaultBranch = "main";
      pull.rebase = true;
      push.autoSetupRemote = true;
      rerere = {
        enabled = true;
        autoupdate = true;
      };
      credential."https://github.com".helper = [
        ""
        "!gh auth git-credential"
      ];
      credential."https://gist.github.com".helper = [
        ""
        "!gh auth git-credential"
      ];
    };
    includes = [
      { path = "${aliasesFile}"; }
    ];
  };

  xdg.configFile."git/hooks/pre-push" = {
    source = ./pre-push;
    executable = true;
  };

  xdg.configFile."git/hooks/pre-push.allowlist" = {
    source = ./pre-push.allowlist;
  };
}
