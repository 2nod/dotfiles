{
  config,
  pkgs,
  lib,
  dotfilesDir,
  profile ? { },
  profileName,
  ...
}:
let
  isOmarchy = profile.omarchy or false;
  codexHomeDir = "${config.home.homeDirectory}/.codex";
  codexXdgDir = "${config.xdg.configHome}/codex";
  codexDotfilesDir = "${dotfilesDir}/codex";

  # agmsg hardcodes this path for its SQLite store, team registry, and run state.
  agmsgSkillDir = "${config.home.homeDirectory}/.agents/skills/agmsg";

  tomlFormat = pkgs.formats.toml { };
  jsonFormat = pkgs.formats.json { };

  # llm-agents' source build lacks the package layout required by the daemon
  # in 0.159.2. Repackage its cached binaries without rebuilding Rust.
  # Copy files: executable discovery resolves symlinks, and daemon installation
  # rejects links that escape the package root.
  codexPackage =
    pkgs.runCommand "codex-packaged-${pkgs.llm-agents.codex.version}"
      {
        inherit (pkgs.llm-agents.codex) version meta;
      }
      ''
        mkdir -p "$out/bin" "$out/codex-path"
        cp ${pkgs.llm-agents.codex}/bin/* "$out/bin/"
        cp -R ${pkgs.llm-agents.codex}/share "$out/share"
        cp ${pkgs.ripgrep}/bin/rg "$out/codex-path/rg"
        cp ${
          jsonFormat.generate "codex-package.json" {
            layoutVersion = 1;
            inherit (pkgs.llm-agents.codex) version;
            target = pkgs.stdenv.hostPlatform.rust.rustcTarget;
            entrypoint = "bin/codex";
          }
        } "$out/codex-package.json"
      '';

  codexBin = if isOmarchy then "/usr/bin/codex" else "${codexPackage}/bin/codex";

  pstackMarketplace = "${config.xdg.dataHome}/pstack/marketplace";

  # Command rules shared by every Codex home. Codex loads every rules/*.rules
  # file and applies the strictest match, so this file also overrides broad
  # allow entries that TUI approvals append to rules/default.rules.
  safetyRules = pkgs.writeText "dotfiles-safety.rules" (
    builtins.replaceStrings [ "@user@" "@home@" ] [ config.home.username config.home.homeDirectory ] (
      builtins.readFile ../../../../../codex/rules/safety.rules
    )
  );

  chromeDevtools = connectionArgs: {
    command = "${pkgs.nodejs}/bin/npx";
    args = [
      "-y"
      "chrome-devtools-mcp@latest"
    ]
    ++ connectionArgs
    ++ [
      "--categoryExperimentalWebmcp"
      "--no-usage-statistics"
    ];
    # npm's child processes must not pick a project's older Node from PATH.
    env.PATH = "${lib.makeBinPath [ pkgs.nodejs ]}:/usr/bin:/bin:/usr/sbin:/sbin";
  };

  settings = {
    model = "gpt-6-astra";
    approval_policy = "on-request";
    approvals_reviewer = "auto_review";
    sandbox_mode = "workspace-write";
    allow_login_shell = true;
    model_reasoning_effort = "high";
    web_search = "live";
    personality = "pragmatic";
    service_tier = "default";
    project_doc_fallback_filenames = [ "CLAUDE.md" ];

    shell_environment_policy = {
      "inherit" = "all";
      experimental_use_profile = true;
    };

    # agmsg writes outside the workspace, which the default workspace-write
    # sandbox blocks. Its own installer patches this file, but writeCodexConfig
    # below regenerates config.toml on every activation, so declare it here.
    sandbox_workspace_write.writable_roots = [
      "${agmsgSkillDir}/db"
      "${agmsgSkillDir}/teams"
      "${agmsgSkillDir}/run"
    ];

    # Sandboxed commands may reach local dev servers, but nothing else.
    # network_access alone opens the whole network, so it is paired with the
    # managed network proxy: once the proxy runs, seatbelt only lets commands
    # talk to the proxy port, and the proxy only forwards to the domains below.
    # allow_local_binding stays false, so NO_PROXY is cleared and loopback
    # traffic also goes through the proxy's allowlist.
    sandbox_workspace_write.network_access = true;

    agents.enabled = true;

    features = {
      goals = true;
      js_repl = true;
      terminal_resize_reflow = true;
      network_proxy = {
        enabled = true;
        allow_local_binding = false;
        domains = {
          "localhost" = "allow";
          "127.0.0.1" = "allow";
          "::1" = "allow";
        };
      };
    }
    // lib.optionalAttrs isOmarchy {
      hooks = true;
    };

    notice.fast_default_opt_out = false;

    mcp_servers = {
      chrome-devtools = chromeDevtools [ "--autoConnect" ];
    }
    // lib.optionalAttrs (profileName == "work") {
      chrome-agent = chromeDevtools [
        "--userDataDir=${config.home.homeDirectory}/.local/share/agent-browser/default"
        "--chrome-arg=--enable-features=WebMCP"
      ];
    };

    plugins."github@openai-curated" = {
      enabled = true;
    };
    plugins."runpod@runpod" = {
      enabled = true;
      mcp_servers.runpod.enabled = false;
    };

    plugins."pstack@pstack-claude".enabled = true;
    marketplaces.pstack-claude = {
      source_type = "local";
      source = "${pstackMarketplace}";
    };

    marketplaces.runpod = {
      source_type = "git";
      source = "https://github.com/runpod/runpod-plugins-official.git";
    };
  }
  // lib.optionalAttrs isOmarchy {
    tui.screen_reader_detection_done = true;
    hooks.state."${codexHomeDir}/hooks.json:session_start:0:0".trusted_hash =
      "sha256:16c71e97191dc353676bee4741d1cb77414d8839ddacbe31c59c16e9295d9bb0";
  };
in
{
  launchd.agents.codex-home = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      ProgramArguments = [
        "/bin/launchctl"
        "setenv"
        "CODEX_HOME"
        codexHomeDir
      ];
      RunAtLoad = true;
    };
  };

  home = {
    packages = lib.optionals (!isOmarchy) [ codexPackage ];

    # On Omarchy, leave CODEX_HOME unset so omarchy-agent-account-exec can switch accounts.
    sessionVariables = lib.mkIf (!isOmarchy) {
      CODEX_HOME = codexHomeDir;
    };

    activation.linkCodexXdgDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ -e "${codexXdgDir}" ] && [ ! -L "${codexXdgDir}" ]; then
        backup="${codexXdgDir}.legacy-$(date +%Y%m%d-%H%M%S)"
        echo "Moving legacy ${codexXdgDir} to $backup" >&2
        mv "${codexXdgDir}" "$backup"
      fi

      mkdir -p "${codexHomeDir}" "$(dirname "${codexXdgDir}")"
      ln -sfn "${codexHomeDir}" "${codexXdgDir}"
    '';

    # User skills live in ~/.agents/skills (experimental_use_profile). Keep only Codex system skills here.
    activation.pruneCodexUserSkills = lib.hm.dag.entryAfter [ "linkCodexXdgDir" ] ''
      skillsDir="${codexHomeDir}/skills"
      if [ ! -d "$skillsDir" ]; then
        exit 0
      fi

      for item in "$skillsDir"/*; do
        [ -e "$item" ] || continue
        base=$(basename "$item")
        if [ "$base" = ".system" ]; then
          continue
        fi
        echo "Removing legacy Codex user skill path $item" >&2
        rm -rf "$item"
      done
    '';

    activation.writeCodexConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      mkdir -p "${codexHomeDir}"
      cp --no-preserve=mode,ownership ${tomlFormat.generate "codex-config" settings} "${codexHomeDir}/config.toml"
      chmod 600 "${codexHomeDir}/config.toml"
    '';

    # Orca owns each account's config.toml. Only sync the dedicated browser.
    activation.installOrcaChromeAgent =
      let
        server = settings.mcp_servers.chrome-agent;
        command = lib.escapeShellArgs ([ server.command ] ++ server.args);
      in
      lib.mkIf (settings.mcp_servers ? chrome-agent) (
        lib.hm.dag.entryAfter [ "writeCodexConfig" ] ''
          for codexHome in "$HOME/Library/Application Support/Orca/codex-accounts/"*/home; do
            [ -d "$codexHome" ] || continue
            if CODEX_HOME="$codexHome" ${codexBin} mcp get chrome-agent --json 2>/dev/null \
              | ${pkgs.jq}/bin/jq -e --argjson server ${lib.escapeShellArg (builtins.toJSON server)} \
                '.transport | {command, args, env} == $server' >/dev/null; then
              continue
            fi
            CODEX_HOME="$codexHome" ${codexBin} mcp add chrome-agent \
              --env ${lib.escapeShellArg "PATH=${server.env.PATH}"} -- ${command}
          done
        ''
      );

    # orca's per-account Codex homes are created outside home-manager, so copy
    # the rules there too. ~/.codex gets the same copy for consistency.
    activation.installCodexSafetyRules = lib.hm.dag.entryAfter [ "writeCodexConfig" ] ''
      for codexHome in "${codexHomeDir}" \
        "${config.home.homeDirectory}/Library/Application Support/orca/codex-accounts/"*/home; do
        [ -d "$codexHome" ] || continue
        mkdir -p "$codexHome/rules"
        cp --no-preserve=mode,ownership ${safetyRules} "$codexHome/rules/dotfiles-safety.rules"
        chmod 644 "$codexHome/rules/dotfiles-safety.rules"
      done
    '';

    activation.installCodexPstack =
      lib.hm.dag.entryAfter
        [
          "writeCodexConfig"
          "updatePstack"
        ]
        ''
          for pstackHome in "${codexHomeDir}" \
            "${config.home.homeDirectory}/Library/Application Support/orca/codex-accounts/"*/home; do
            [ -d "$pstackHome" ] || continue
            if [ ! -e "$pstackHome/pstack-models.md" ]; then
              cp ${../../../../../codex/pstack-models.md} "$pstackHome/pstack-models.md"
              chmod 600 "$pstackHome/pstack-models.md"
            fi
            if [ -x "${codexBin}" ]; then
              if CODEX_HOME="$pstackHome" ${codexBin} plugin marketplace list --json \
                | ${pkgs.jq}/bin/jq -e --arg source "${pstackMarketplace}" \
                  '.marketplaces[] | select(.name == "pstack-claude" and .marketplaceSource.source != $source)' > /dev/null; then
                CODEX_HOME="$pstackHome" ${codexBin} plugin marketplace remove pstack-claude
              fi
              CODEX_HOME="$pstackHome" ${codexBin} plugin marketplace add "${pstackMarketplace}"
              CODEX_HOME="$pstackHome" ${codexBin} plugin add pstack@pstack-claude
            fi
          done
        '';

    file = {
      ".codex/AGENTS.md" = {
        source = config.lib.file.mkOutOfStoreSymlink "${codexDotfilesDir}/AGENTS.md";
        force = true;
      };
    };
  };
}
