{
  config,
  pkgs,
  lib,
  dotfilesDir,
  ...
}:
let
  codexHomeDir = "${config.home.homeDirectory}/.codex";
  codexXdgDir = "${config.xdg.configHome}/codex";
  codexDotfilesDir = "${dotfilesDir}/codex";

  # Codex discovers both the authoring tree when opened in dotfiles and the
  # deployed ~/.agents/skills tree. Keep only the deployed copies enabled.
  localSkillsDir = ../../../../../.agents/skills;
  localSkillFiles = builtins.filter (path: builtins.baseNameOf path == "SKILL.md") (
    lib.filesystem.listFilesRecursive localSkillsDir
  );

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

  pstackMarketplace = "${config.xdg.dataHome}/pstack/marketplace";

  # Command rules shared by every Codex home. Codex loads every rules/*.rules
  # file and applies the strictest match, so this file also overrides broad
  # allow entries that TUI approvals append to rules/default.rules.
  safetyRules = pkgs.writeText "dotfiles-safety.rules" (
    builtins.replaceStrings [ "@user@" "@home@" ] [ config.home.username config.home.homeDirectory ] (
      builtins.readFile ../../../../../codex/rules/safety.rules
    )
  );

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

    skills.config = map (path: {
      path = "${dotfilesDir}/.agents/skills/${lib.removePrefix "${toString localSkillsDir}/" (toString path)}";
      enabled = false;
    }) localSkillFiles;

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
    };

    notice.fast_default_opt_out = false;

    mcp_servers.chrome-devtools = {
      command = "${pkgs.nodejs}/bin/npx";
      args = [
        "-y"
        "chrome-devtools-mcp@latest"
        "--autoConnect"
        "--categoryExperimentalWebmcp"
        "--no-usage-statistics"
      ];
      # npm's child processes must not pick a project's older Node from PATH.
      env.PATH = "${lib.makeBinPath [ pkgs.nodejs ]}:/usr/bin:/bin:/usr/sbin:/sbin";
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
    packages = [ codexPackage ];

    sessionVariables = {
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
            if CODEX_HOME="$pstackHome" ${codexPackage}/bin/codex plugin marketplace list --json \
              | ${pkgs.jq}/bin/jq -e --arg source "${pstackMarketplace}" \
                '.marketplaces[] | select(.name == "pstack-claude" and .marketplaceSource.source != $source)' > /dev/null; then
              CODEX_HOME="$pstackHome" ${codexPackage}/bin/codex plugin marketplace remove pstack-claude
            fi
            CODEX_HOME="$pstackHome" ${codexPackage}/bin/codex plugin marketplace add "${pstackMarketplace}"
            CODEX_HOME="$pstackHome" ${codexPackage}/bin/codex plugin add pstack@pstack-claude
          done
        '';

    file = {
      "${codexHomeDir}/AGENTS.md".source =
        config.lib.file.mkOutOfStoreSymlink "${codexDotfilesDir}/AGENTS.md";
    };
  };
}
