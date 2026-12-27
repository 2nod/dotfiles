{
  config,
  dotfilesDir,
  pkgs,
  lib,
  profile ? { },
  ...
}:
let
  isOmarchy = profile.omarchy or false;
  piDotfilesDir = "${dotfilesDir}/pi";
  pstack = "${config.xdg.dataHome}/pstack/portable";
  piAgentDir = "${config.home.homeDirectory}/.pi/agent";
in
{
  # settings.json の packages のみ Home Manager 公式モジュールで宣言マージする。
  # - package = null で既存の pi CLI 配布（ai-tools.nix / Omarchy）を保持し、
  #   mutableSettings = true で個人設定や未宣言パッケージを残す。
  # - pi-web-access は Omarchy 標準検索との二重登録を避けるため非 Omarchy のみ宣言
  #   （Omarchy 上の既存 pi-web-access や除外設定はユーザー設定としてそのまま保持）。
  # - 注意: activation 時は宣言値が優先されるため、同名パッケージのバージョン pin や
  #   フィルター設定は宣言エントリで上書きされる。
  programs.pi-coding-agent = {
    enable = true;
    package = null;
    mutableSettings = true;
    settings.packages = [
      "npm:@yeliu84/pi-model-router"
      "npm:pi-subagents"
      "npm:pi-lens"
    ]
    ++ lib.optionals (!isOmarchy) [
      "npm:pi-web-access"
    ];
  };

  # pi の config は settings.json 以外を out-of-store symlink で
  # dotfiles 作業ツリーへ張る（rebuild なしで live 編集可・書込可）。
  # - system-append.md: pi 用の global 行動規範（fish の pi ラッパで --append-system-prompt に渡す）
  # - model-router.json: pi-model-router 拡張の設定（拡張は読むだけ。状態は session 側に持つ）
  # - pstack は下の Nix 配布、その他の拡張パッケージは上の programs.pi-coding-agent で管理する。
  home.file = {
    ".pi/agent/AGENTS.md" = {
      source = config.lib.file.mkOutOfStoreSymlink "${piDotfilesDir}/AGENTS.md";
      force = true;
    };
    ".pi/agent/system-append.md".source =
      config.lib.file.mkOutOfStoreSymlink "${piDotfilesDir}/system-append.md";
    ".pi/agent/model-router.json".source =
      config.lib.file.mkOutOfStoreSymlink "${piDotfilesDir}/model-router.json";
    ".pi/agent/skills/pstack".source = config.lib.file.mkOutOfStoreSymlink "${pstack}/skills";
  };

  home.activation.installPiPstack = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    if [ ! -e "${piAgentDir}/pstack-models.md" ]; then
      cp ${../../../../../claude/pstack-models.md} "${piAgentDir}/pstack-models.md"
      chmod 600 "${piAgentDir}/pstack-models.md"
    fi
  '';

  # fish 関数（pi ラッパ / pi-review）は `fish/functions/*.fish` にコミット済み実ファイルとして置く。
  # fish dir 全体は dotfiles.nix の link_force で `~/.config/fish` に symlink 配備されるため、
  # ここで xdg.configFile.text 生成すると二重管理になり repo 作業ツリーへ書き出されてしまう。
  # 他の fish 関数と同じく repo ファイル一本で管理する。
}
