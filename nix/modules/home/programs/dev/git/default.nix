{
  config,
  lib,
  helpers,
  profile ? { },
  ...
}:
let
  isOmarchy = profile.omarchy or false;
  githubAuthOp = config.dotfiles.githubAuth.onePassword;
  useGhCredentialHelper = isOmarchy || githubAuthOp.enable;
  ghCredentialBin = if githubAuthOp.enable then "${githubAuthOp.wrappedGh}/bin/gh" else "gh";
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
    }
    // lib.optionalAttrs useGhCredentialHelper {
      credential."https://github.com".helper = [
        ""
        "!${ghCredentialBin} auth git-credential"
      ];
      credential."https://gist.github.com".helper = [
        ""
        "!${ghCredentialBin} auth git-credential"
      ];
    }
    // lib.optionalAttrs githubAuthOp.enable {
      # 常駐機では GitHub 向け SSH 鍵を置かず、git@github.com: 等も HTTPS (fine-grained PAT) へ統一する。
      url."https://github.com/".insteadOf = [
        "git@github.com:"
        "ssh://git@github.com/"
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
