# Agent skills configuration
# https://github.com/Kyure-A/agent-skills-nix
#
# Shared third-party skills live in .agents/installed-skills.
# agent-skills-nix bundles them and deploys to each agent's runtime skills directory.
{
  config,
  pkgs,
  lib,
  local-skills,
  profile ? { },
  ...
}:
let
  isOmarchy = profile.omarchy or false;
  # The macOS cask ships its own installer. Other platforms use the pinned skills.
  orcaSkills = lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
    "orca-cli"
    "orca-computer-use"
    "orchestration"
  ];
  orcaSkillIds = map (name: "agent-management/${name}") orcaSkills;
  flatSharedSkills = pkgs.runCommand "dotfiles-flat-shared-skills" { } ''
    set -eu

    mkdir -p "$out"
    cd ${config.programs.agent-skills.bundlePath}
    ${pkgs.findutils}/bin/find -L . -name SKILL.md -type f | sort | while IFS= read -r skill_md; do
      skill_dir="''${skill_md%/SKILL.md}"
      skill_id="''${skill_dir#./}"
      skill_name="''${skill_id##*/}"
      dest="$out/$skill_name"

      if [ -e "$dest" ]; then
        echo "Duplicate shared skill name: $skill_name" >&2
        echo "Conflicting skill id: $skill_id" >&2
        exit 1
      fi

      ln -s "${config.programs.agent-skills.bundlePath}/$skill_id" "$dest"
    done
  '';
  claudeSharedSkillsPlugin = pkgs.runCommand "dotfiles-claude-shared-skills-plugin" { } ''
    set -eu

    mkdir -p "$out/.claude-plugin" "$out/skills"
    ln -s ${flatSharedSkills}/* "$out/skills/"
    cat > "$out/.claude-plugin/plugin.json" <<'EOF'
    {
      "$schema": "https://anthropic.com/claude-code/plugin.schema.json",
      "name": "dotfiles-shared-skills",
      "version": "0.1.0",
      "description": "Shared agent skills managed by tsuno/dotfiles.",
      "author": {
        "name": "tsuno"
      }
    }
    EOF
  '';
in
{
  programs.agent-skills = {
    enable = true;

    sources = {
      installed = {
        path = local-skills;
        subdir = ".agents/installed-skills";
      };
    };

    # Keep Orca's copies out of all three bundles, including the Claude plugin.
    skills.enable = builtins.attrNames (
      lib.filterAttrs (
        id: skill: skill.source == "installed" && !(builtins.elem id orcaSkillIds)
      ) config.programs.agent-skills.catalog
    );

    # The agents target syncs with `rsync -a --delete`, so anything under
    # ~/.agents/skills that this repo does not own is wiped on every activation.
    # agmsg (https://github.com/fujibee/agmsg) hardcodes ~/.agents/skills/agmsg
    # for its engine, SQLite store, and team registry, so exclude it to keep the
    # message DB across switches. rsync --exclude also protects the destination
    # from --delete, which is exactly the guarantee needed here.
    excludePatterns = [
      "/.system"
      "/agmsg"
    ]
    ++ map (name: "/${name}") orcaSkills
    ++ lib.optionals isOmarchy [
      "/omarchy*"
      "/superwhisper"
    ];

    # home-manager targets run in agent-skills-nix's "global" mode, where dest
    # must expand to an absolute path ($HOME, ~, or ${VAR:-$HOME/...}); relative
    # paths are rejected at activation time.
    targets = {
      agents = {
        dest = "$HOME/.agents/skills";
        # Nix fixes file mtimes, so rsync's size/mtime check can miss edits
        # of the same size in copy-tree. Store links change with the bundle.
        structure = "symlink-tree";
      };
      claude = {
        # Claude Code loads user skills from plugin directories containing
        # .claude-plugin/plugin.json and skills/<name>/SKILL.md. The generic
        # agent-skills target preserves category/name nesting, so we publish a
        # Claude-specific plugin below instead.
        enable = false;
      };
      cursor = {
        # Local Cursor reads ~/.agents/skills too. Enable a separate target
        # only if these skills need Cursor's Cloud Agents sync.
        enable = false;
      };
    };
  };

  # Let Home Manager retire its previous links before Orca inspects the paths.
  # Never use --force here: it moves conflicting user files into Orca's backups.
  home.activation.installOrcaSkills =
    lib.mkIf (config.programs.agent-skills.enable && orcaSkills != [ ])
      (
        lib.hm.dag.entryAfter [ "agent-skills" "linkGeneration" ] ''
          orca=/Applications/Orca.app/Contents/Resources/bin/orca
          if [ -x "$orca" ]; then
            CLAUDE_CONFIG_DIR="$HOME/.config/claude" run "$orca" skills install \
              --agent universal,claude,cursor,antigravity \
              ${lib.concatMapStringsSep " " (name: "--skill ${name}") orcaSkills}
          else
            echo "Orca CLI unavailable. Run switch again after installing Orca." >&2
          fi
        ''
      );

  home.file = lib.mkMerge [
    (lib.mkIf (config.programs.agent-skills.enable && !isOmarchy) {
      ".config/claude/skills/dotfiles-shared-skills" = {
        source = claudeSharedSkillsPlugin;
        recursive = true;
        force = true;
      };
    })
    (lib.mkIf (config.programs.agent-skills.enable && isOmarchy) {
      ".claude/skills" = {
        source = flatSharedSkills;
        recursive = true;
        force = true;
      };
    })
    # Antigravity scans only skills/<name>/SKILL.md, without category nesting.
    (lib.mkIf config.programs.agent-skills.enable {
      ".gemini/config/skills" = {
        source = flatSharedSkills;
        recursive = true;
        force = true;
      };
    })
  ];
}
