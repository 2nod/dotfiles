{
  ...
}:
{
  # Stats 本体は darwin/homebrew.nix の homebrew.casks で管理する。
  # ログイン時の起動はアプリ自身の設定で有効にする（LaunchAtLogin）。
  #
  # ここで持つのは Combined modules だけ。有効にすると CPU や RAM が個別の
  # NSStatusItem ではなく1つにまとまるので、モジュール間に menu bar の
  # item spacing が挟まらなくなる。
  #
  # ウィジェット構成やモジュールの有効・無効 (CPU_state, RAM_widget など) は
  # 同じドメインに Stats 自身が書き込む。ここで宣言を広げると GUI での変更が
  # activation のたびに戻るので、意図的にこのキーだけに絞っている。
  targets.darwin.defaults."eu.exelban.Stats" = {
    CombinedModules = true;
  };
}
