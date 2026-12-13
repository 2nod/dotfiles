{
  config,
  lib,
  user,
  pkgs,
  profile ? { },
  ...
}:
let
  desktopEnabled = config.dotfiles.desktop.enable;
  profileColima = profile.colima or { };
  colima = {
    vmType = (profileColima.vmType or "vz");
    rosetta = (profileColima.rosetta or false);
  };
in
{
  # Launch apps at login for the primary user (shared across profiles).
  #
  # ここに置くのは「アプリ自身にログイン登録の仕組みが無いユーザー常駐」だけ。
  # 自前で登録できるアプリはそちらに任せる。二重に持つと、アプリが後から勝手に
  # 登録したときに宣言と実体がずれる（Ice で実際に起きた）。
  #
  # - AltTab / Raycast / Ice / SwiftBar / Stats は自前で登録するのでここには無い。
  #   これらは LaunchAtLogin (SMAppService) 経由で BTM に入るため defaults では
  #   書けず、nix から宣言できない。新しいマシンではアプリの設定画面で一度
  #   ON にする必要がある（Ice / AltTab / Raycast は初回起動時に自分で有効化する
  #   実績があるが、SwiftBar と Stats は手動で入れた）。
  #   状態の確認は `sfltool dumpbtm` の Disposition を見る。
  # - GUI アプリへ環境変数を渡すだけのワンショット launchctl setenv は、
  #   各 Home Manager モジュール（agents/claude-code, agents/codex）に置く。
  # - 常駐機専用の root デーモン（batt）は always-on.nix に置く。
  #
  # `open` を使う agent に KeepAlive は付けないこと。launchd が監視するのは
  # `open` であってアプリ本体ではなく、`open` は起動を投げた直後に 0 で終わる。
  # アプリが落ちても再起動されない一方、アプリが無いとき（cask 入れ替え中など）
  # だけ非ゼロで終わって再試行ループに入る。効かない上に悪い時だけ悪さをする。
  # colima の KeepAlive は `colima start --foreground` を直接監視するので有効。
  launchd.user.agents = {
    colima = {
      serviceConfig = {
        EnvironmentVariables = {
          COLIMA_HOME = "/Users/${user}/.config/colima";
        };
        ProgramArguments = [
          "${pkgs.colima}/bin/colima"
          "start"
          "--foreground"
          "--vm-type"
          colima.vmType
        ]
        ++ lib.optionals colima.rosetta [ "--vz-rosetta" ];
        RunAtLoad = true;
        KeepAlive = {
          SuccessfulExit = false;
        };
      };
    };
  }
  // lib.optionalAttrs desktopEnabled {
    karabiner-elements = {
      serviceConfig = {
        ProgramArguments = [
          "/usr/bin/open"
          "-g"
          "-a"
          "Karabiner-Elements"
        ];
        LimitLoadToSessionType = [ "Aqua" ];
        RunAtLoad = true;
      };
    };
  };
}
