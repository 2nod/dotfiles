{
  description = "Example nix-darwin system flake";

  # 公開鍵をここに書かない。trusted-public-keys は restricted setting で、
  # trusted-user でない client からは設定できず、毎回 warning になるだけになる。
  # 鍵は nix/modules/darwin/system.nix が /etc/nix/nix.custom.conf へ書く。
  # substituter の選択はそこで trusted-substituters に載せてあるので通る。
  nixConfig = {
    extra-substituters = [ "https://cache.numtide.com" ];
  };

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-25.11";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    nix-darwin.url = "github:nix-darwin/nix-darwin/nix-darwin-25.11";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    home-manager = {
      url = "github:nix-community/home-manager/release-25.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    brew-nix = {
      url = "github:BatteredBunny/brew-nix";
      inputs.brew-api.follows = "brew-api";
      inputs.nix-darwin.follows = "nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    brew-api = {
      url = "github:BatteredBunny/brew-api";
      flake = false;
    };
    llm-agents.url = "github:numtide/llm-agents.nix";
    agent-skills = {
      url = "github:Kyure-A/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      nix-darwin,
      nixpkgs,
      brew-nix,
      home-manager,
      llm-agents,
      agent-skills,
      treefmt-nix,
      ...
    }:
    let
      lib = nixpkgs.lib;
      local-skills = self;
      supportedSystems = [
        "aarch64-darwin"
        "x86_64-darwin"
      ];
      defaultDarwinSystem = "aarch64-darwin";
      mkPkgs = system: import nixpkgs { inherit system; };
      treefmtConfig = pkgs: {
        projectRootFile = "flake.nix";
        programs = {
          nixfmt = {
            enable = true;
            package = pkgs.nixfmt;
          };
          stylua.enable = true;
          shfmt.enable = true;
        };
        settings = {
          global.excludes = [
            ".git/**"
            "result/**"
            # eval の fixture は skill に読ませる入力そのもの。整形すると
            # レビュー対象の差分が変わってしまうので、書いたまま固定する。
            ".agents/evals/fixtures/**"
          ];
          formatter = {
            # Preserve the upstream copies of these installed skill scripts.
            shfmt.excludes = [
              ".agents/installed-skills/engineering/diagnosing-bugs/scripts/hitl-loop.template.sh"
              ".agents/installed-skills/writing/html/render-pdf.sh"
            ];
            fish-indent = {
              command = "${pkgs.fish}/bin/fish_indent";
              options = [ "--write" ];
              includes = [ "*.fish" ];
            };
          };
        };
      };
      mkTreefmtEval =
        system:
        let
          pkgs = mkPkgs system;
        in
        treefmt-nix.lib.evalModule pkgs (treefmtConfig pkgs);

      # プロファイル定義を別ファイルから読み込む
      localProfilesPath = ./nix/modules/profiles/local.nix;
      profiles =
        if builtins.pathExists localProfilesPath then
          import localProfilesPath
        else
          (
            # local.nixが存在しない場合の警告
            builtins.trace ''
              ⚠️  Warning: local.nix not found!

              Please create nix/modules/profiles/local.nix and define your profiles there.

              Then edit local.nix with your profile definitions.
            '' { }
          );

      # 利用可能なプロファイル名のリスト（実際に存在するもののみ）
      availableProfileNames = builtins.attrNames profiles;

      # プロファイル名のリストを文字列として取得（シェルスクリプトで使用）
      profileNamesStr = builtins.concatStringsSep " " availableProfileNames;

      profileSystem = profile: profile.system or defaultDarwinSystem;
      profileHostName = profile: profile.hostName or null;
      profileDotfilesDir = profile: user: profile.dotfilesDir or "/Users/${user}/dotfiles";

      # プロファイルからdarwinConfigurationを生成するヘルパー関数
      mkDarwinConfig =
        profileName: profile:
        let
          user = profile.user;
          system = profileSystem profile;
          hostName = profileHostName profile;
          dotfilesDir = profileDotfilesDir profile user;
          extraModules = profile.extraModules or [ ];
          configOverrides = profile.configOverrides or null;
          profileData = profile // {
            inherit
              system
              hostName
              dotfilesDir
              ;
          };
        in
        nix-darwin.lib.darwinSystem {
          system = system;
          specialArgs = {
            inherit self user;
            hostSystem = system;
            profile = profileData;
            inherit profileName;
          };
          modules = [
            {
              nixpkgs.overlays = [
                # Expose llm-agents flake packages as pkgs.llm-agents.*.
                # overlays.shared-nixpkgs would rebuild them against our
                # nixos-25.11, which lacks fetchNpmDeps fetcherVersion
                # (llm-agents.nix#4320); the flake packages are prebuilt
                # against their nixpkgs and served from cache.numtide.com.
                (final: _prev: {
                  llm-agents = llm-agents.packages.${final.stdenv.hostPlatform.system};
                })
                (import ./nix/overlays/roots.nix)
                (import ./nix/overlays/git-worktreeinclude.nix)
                (final: _prev: {
                  unstable = import inputs.nixpkgs-unstable {
                    inherit (final) system;
                    config = final.config;
                  };
                })
                # nixos-25.11 の colima 0.10.1 は lima 1.2.2 を wrap する。
                # colima は Rosetta 設定を lima 2 形式の `vmOpts.vz.rosetta` で
                # 書くが、lima 1.2.2 はこれを unknown field として無視するため、
                # `rosetta: true` / `--vz-rosetta` でも amd64 が QEMU で動く。
                # unstable の colima は lima 2.x を wrap するのでそちらを使う。
                # home.packages と launchd agent の両方が pkgs.colima を参照する。
                (final: _prev: {
                  colima = final.unstable.colima;
                })
              ];
            }
            brew-nix.darwinModules.default
            ./nix/modules/darwin/system.nix
            home-manager.darwinModules.home-manager
            (lib.optionalAttrs (hostName != null) {
              networking.hostName = hostName;
              networking.computerName = hostName;
              networking.localHostName = hostName;
            })
            {
              home-manager = {
                useGlobalPkgs = true;
                useUserPackages = true;
                extraSpecialArgs = {
                  inherit user;
                  hostSystem = system;
                  profile = profileData;
                  inherit profileName;
                  inherit local-skills;
                };
                users.${user} =
                  {
                    pkgs,
                    config,
                    lib,
                    ...
                  }:
                  {
                    imports = [
                      agent-skills.homeManagerModules.default
                      (import ./nix/modules/home {
                        inherit
                          pkgs
                          config
                          lib
                          profile
                          ;
                        inherit dotfilesDir local-skills;
                      })
                      ./nix/modules/darwin
                    ]
                    # プロファイル固有の設定オーバーライドをモジュールとして追加
                    ++ (
                      if configOverrides != null then
                        [
                          (configOverrides {
                            inherit
                              pkgs
                              config
                              lib
                              profile
                              profileName
                              ;
                          })
                        ]
                      else
                        [ ]
                    );
                    home.username = user;
                    home.homeDirectory = "/Users/${user}";
                  };
              };
            }
          ]
          # プロファイル固有の追加モジュールを適用
          ++ extraModules;
        };

      # すべてのプロファイルからdarwinConfigurationsを生成
      darwinConfigs = builtins.mapAttrs mkDarwinConfig profiles;

      mkListProfilesApp = pkgs: {
        type = "app";
        program = toString (
          pkgs.writeShellScript "list-profiles" ''
            set -e
            AVAILABLE_PROFILES="${profileNamesStr}"

            if [ -z "$AVAILABLE_PROFILES" ]; then
              echo "No profiles found."
              echo "Please create a profile file in nix/modules/profiles/"
              exit 1
            fi

            echo "Available profiles:"
            for p in $AVAILABLE_PROFILES; do
              echo "  $p"
            done
            echo ""
            echo "Usage:"
            echo "  nix run .#switch -- <profile>"
            echo "  NIX_DARWIN_PROFILE=<profile> nix run .#switch"
          ''
        );
      };

      mkApps =
        system:
        let
          pkgs = mkPkgs system;
          treefmtEval = mkTreefmtEval system;
        in
        {
          build = {
            type = "app";
            program = toString (
              pkgs.writeShellScript "darwin-build" ''
                # プロファイル名のリストを環境変数として設定
                export AVAILABLE_PROFILES="${profileNamesStr}"

                set -e

                # プロファイル選択ロジック
                PROFILE="''${NIX_DARWIN_PROFILE:-}"

                # コマンドライン引数からプロファイルを取得（最優先）
                if [ $# -gt 0 ]; then
                  PROFILE="$1"
                fi

                # プロファイルが指定されていない場合
                if [ -z "$PROFILE" ]; then
                  echo "Error: Profile not specified."
                  echo ""
                  echo "Available profiles:"
                  for p in $AVAILABLE_PROFILES; do
                    echo "  $p"
                  done
                  echo ""
                  echo "Please specify a profile using:"
                  echo "  NIX_DARWIN_PROFILE=<profile> nix run .#build"
                  echo "  or"
                  echo "  nix run .#build -- <profile>"
                  exit 1
                fi

                echo "Building darwin configuration for profile: $PROFILE"
                nix build .#darwinConfigurations."$PROFILE".system
                echo "Build successful! Run 'nix run .#switch -- $PROFILE' to apply."
              ''
            );
          };

          switch = {
            type = "app";
            program = toString (
              pkgs.writeShellScript "darwin-switch" ''
                # プロファイル名のリストを環境変数として設定
                export AVAILABLE_PROFILES="${profileNamesStr}"

                set -e

                # プロファイル選択ロジック
                PROFILE="''${NIX_DARWIN_PROFILE:-}"

                # コマンドライン引数からプロファイルを取得（最優先）
                if [ $# -gt 0 ]; then
                  PROFILE="$1"
                fi

                # プロファイルが指定されていない場合
                if [ -z "$PROFILE" ]; then
                  echo "Error: Profile not specified."
                  echo ""
                  echo "Available profiles:"
                  for p in $AVAILABLE_PROFILES; do
                    echo "  $p"
                  done
                  echo ""
                  echo "Please specify a profile using:"
                  echo "  NIX_DARWIN_PROFILE=<profile> nix run .#switch"
                  echo "  or"
                  echo "  nix run .#switch -- <profile>"
                  exit 1
                fi

                echo "Building and switching darwin configuration for profile: $PROFILE"
                sudo -H nix run --accept-flake-config nix-darwin -- switch --flake .#"$PROFILE"
              ''
            );
          };

          update = {
            type = "app";
            program = toString (
              pkgs.writeShellScript "flake-update" ''
                set -e
                echo "Updating flake.lock..."
                nix flake update
                echo "Done! Run 'nix run .#switch -- <profile>' to apply changes."
              ''
            );
          };

          fmt = {
            type = "app";
            program = toString (
              pkgs.writeShellScript "treefmt-wrapper" ''
                exec ${treefmtEval.config.build.wrapper}/bin/treefmt "$@"
              ''
            );
          };

          # プロファイル一覧を表示
          list-profiles = mkListProfilesApp pkgs;
          list = mkListProfilesApp pkgs;
        };
    in
    {
      # プロファイルごとのdarwinConfigurations
      darwinConfigurations = darwinConfigs;

      formatter = lib.genAttrs supportedSystems (system: (mkTreefmtEval system).config.build.wrapper);

      checks = lib.genAttrs supportedSystems (system: {
        formatting = (mkTreefmtEval system).config.build.check self;
        skill-triggers =
          let
            pkgs = mkPkgs system;
          in
          pkgs.runCommand "skill-trigger-check" { src = self; } ''
            cp -R "$src" repo
            chmod -R u+w repo
            cd repo
            ${pkgs.python3}/bin/python3 .agents/bin/check-skill-triggers
            touch "$out"
          '';
      });

      apps = lib.genAttrs supportedSystems mkApps;
    };
}
