{
  pkgs,
  lib,
  config,
  dotfilesDir,
  profile ? { },
  ...
}:
let
  isOmarchy = profile.omarchy or false;
  claudeConfigDir =
    if isOmarchy then "${config.home.homeDirectory}/.claude" else "${config.xdg.configHome}/claude";
  claudeDotfilesDir = "${dotfilesDir}/claude";

  checkJsonschema = lib.getExe pkgs.check-jsonschema;
  jq = lib.getExe pkgs.jq;
  jsonFormat = pkgs.formats.json { };
  pstackMarketplace = "${config.xdg.dataHome}/pstack/marketplace";
  claude = if isOmarchy then "/usr/bin/claude" else lib.getExe pkgs.llm-agents.claude-code;

  settings = {
    "$schema" = "https://json.schemastore.org/claude-code-settings.json";
    # Keep source transcripts available for observability evidence references.
    cleanupPeriodDays = 3650;
    permissions = {
      defaultMode = "bypassPermissions";
      # Deny rules still apply in bypassPermissions. `*` matches any characters,
      # so `git -* push` also catches global options such as `git -C <dir> push`.
      deny = [
        "Bash(git push)"
        "Bash(git push *)"
        "Bash(git -* push)"
        "Bash(git -* push *)"
        "Bash(*/git push)"
        "Bash(*/git push *)"
        "Bash(*/git -* push)"
        "Bash(*/git -* push *)"
        "Bash(git push --force*)"
        "Bash(git push -f*)"
        "Bash(git push * --force*)"
        "Bash(git push * -f)"
        "Bash(git push * -f *)"
        "Bash(git push --force-with-lease*)"
        "Bash(git push * --force-with-lease*)"
        "Bash(git *--no-verify*)"
        "Bash(*/git *--no-verify*)"
        # Destructive or secret-revealing commands, kept in sync with
        # codex/rules/safety.rules.
        "Bash(rm -rf *)"
        "Bash(rm -fr *)"
        "Bash(*/rm -rf *)"
        "Bash(terraform apply*)"
        "Bash(terraform destroy*)"
        "Bash(*prisma migrate reset*)"
        "Bash(dropdb *)"
        "Bash(gcloud auth print-*)"
        "Bash(gh auth token*)"
        "Bash(printenv*)"
        "Bash(gcloud secrets versions access*)"
        "Bash(gcloud * secrets versions access*)"
        "Bash(gcloud kms decrypt*)"
        "Bash(kubectl get secret*)"
        "Bash(kubectl describe secret*)"
        "Bash(kubectl edit secret*)"
        "Bash(kubectl * secret*)"
        "Bash(kubectl create token*)"
        "Bash(kubectl config view --raw*)"
      ];
      # Read-only and formatting commands only. `git branch` is limited to listing
      # forms because a bare prefix rule would also match `git branch -D`.
      allow = [
        "Bash(jq -r:*)"
        "Bash(yarn prettier:*)"
        "Bash(yarn eslint:*)"
        "Bash(git status:*)"
        "Bash(git diff:*)"
        "Bash(git log:*)"
        "Bash(git show:*)"
        "Bash(git rev-parse:*)"
        "Bash(git ls-files:*)"
        "Bash(git check-ignore:*)"
        "Bash(git worktree list:*)"
        "Bash(git stash list:*)"
        "Bash(git branch --show-current)"
        "Bash(git branch --list:*)"
        "Bash(gh pr view:*)"
        "Bash(gh pr list:*)"
        "Bash(gh pr diff:*)"
        "Bash(gh pr checks:*)"
        "Bash(gh run view:*)"
        "Bash(gh run list:*)"
      ];
    };
    effortLevel = "high";
    alwaysThinkingEnabled = true;
    skipAutoPermissionPrompt = true;
    skipDangerousModePermissionPrompt = true;
    enabledPlugins = {
      "codex@openai-codex" = true;
      # Cross-agent messaging over a shared SQLite store. The plugin only ships
      # the skill; the engine and DB are bootstrapped into ~/.agents/skills/agmsg
      # on first /agmsg run and kept there by agent-skills excludePatterns.
      "agmsg@fujibee-agmsg" = true;
      "runpod@runpod" = true;
      "pstack@pstack-claude" = true;
    };
    extraKnownMarketplaces = {
      pstack-claude.source = {
        source = "directory";
        path = "${pstackMarketplace}";
      };
      openai-codex = {
        source = {
          source = "github";
          repo = "openai/codex-plugin-cc";
        };
      };
      fujibee-agmsg = {
        source = {
          source = "github";
          repo = "fujibee/agmsg";
        };
      };
      runpod = {
        source = {
          source = "github";
          repo = "runpod/runpod-plugins-official";
        };
      };
    };
  }
  // lib.optionalAttrs isOmarchy {
    hooks = {
      SessionStart = [
        {
          matcher = "^(startup|resume|clear|compact|fork)$";
          hooks = [
            {
              type = "command";
              command = "bash '${claudeConfigDir}/hooks/herdr-agent-state.sh' session";
              timeout = 10;
            }
          ];
        }
      ];
    };
  };
in
{
  launchd.agents.claude-config-dir = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      ProgramArguments = [
        "/bin/launchctl"
        "setenv"
        "CLAUDE_CONFIG_DIR"
        claudeConfigDir
      ];
      RunAtLoad = true;
    };
  };

  home = {
    packages = lib.optionals (!isOmarchy) [ pkgs.llm-agents.claude-code ];

    # Also exported to fish via fish/conf.d/02-hm-session-vars.fish.
    # On Omarchy, leave CLAUDE_CONFIG_DIR unset so omarchy-agent-account-exec can switch accounts.
    sessionVariables = lib.mkIf (!isOmarchy) {
      CLAUDE_CONFIG_DIR = claudeConfigDir;
    };

    activation.writeClaudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      mkdir -p "${claudeConfigDir}"
      cp --no-preserve=mode,ownership ${jsonFormat.generate "claude-settings.json" settings} "${claudeConfigDir}/settings.json"
      chmod 644 "${claudeConfigDir}/settings.json"
    '';

    activation.validateClaudeSettings = lib.hm.dag.entryAfter [ "writeClaudeSettings" ] ''
      SETTINGS_FILE="${claudeConfigDir}/settings.json"
      SCHEMA_URL=$(${jq} -r '.["$schema"]' "$SETTINGS_FILE")

      echo "Validating Claude Code settings.json..."
      if ${checkJsonschema} --schemafile "$SCHEMA_URL" "$SETTINGS_FILE" 2>&1; then
        echo "Claude Code settings.json validation passed"
      else
        echo "Claude Code settings.json validation failed (non-blocking, schema may be outdated)" >&2
      fi
    '';

    activation.installClaudePstack =
      lib.hm.dag.entryAfter
        [
          "writeClaudeSettings"
          "updatePstack"
        ]
        ''
          if [ ! -e "${claudeConfigDir}/pstack-models.md" ]; then
            cp ${../../../../../../claude/pstack-models.md} "${claudeConfigDir}/pstack-models.md"
            chmod 600 "${claudeConfigDir}/pstack-models.md"
          fi

          if [ -x "${claude}" ]; then
            CLAUDE_CONFIG_DIR="${claudeConfigDir}" ${claude} plugin marketplace add "${pstackMarketplace}"
            CLAUDE_CONFIG_DIR="${claudeConfigDir}" ${claude} plugin install pstack@pstack-claude --scope user
            CLAUDE_CONFIG_DIR="${claudeConfigDir}" ${claude} plugin update pstack@pstack-claude --scope user
          fi
        '';

    file = lib.mkIf isOmarchy {
      ".claude/CLAUDE.md" = {
        source = config.lib.file.mkOutOfStoreSymlink "${claudeDotfilesDir}/CLAUDE.md";
        force = true;
      };
    };
  };

  xdg.configFile = lib.mkIf (!isOmarchy) {
    "claude/CLAUDE.md".source = config.lib.file.mkOutOfStoreSymlink "${claudeDotfilesDir}/CLAUDE.md";
  };
}
