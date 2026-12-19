{
  pkgs,
  lib,
  profile ? { },
  ...
}:
let
  isOmarchy = profile.omarchy or false;
in
{
  # Omarchy の共有 Gateway のみ。公式 unit と Mobile の ExecStart は変更しない。
  # 起動ごとに元の PATH を受け取り、次の実行段階だけで使う一時ファイルを生成。
  xdg.configFile = lib.mkIf isOmarchy {
    "systemd/user/hermes-gateway.service.d/95-nix-path.conf".text = ''
      [Service]
      RuntimeDirectory=%n-nix-path
      EnvironmentFile=-%t/%n-nix-path/path.env
      ExecStartPre=/usr/bin/python3 -I %E/hermes-gateway/nix-path.py %t/%n-nix-path/path.env %h
    '';
    "hermes-gateway/nix-path.py".text = ''
      import os
      import sys
      from pathlib import Path

      target, home = sys.argv[1:]
      suffix = [home + '/.nix-profile/bin', '/nix/var/nix/profiles/default/bin']
      entries = os.environ['PATH'].split(':')
      path = ':'.join([p for p in entries if p not in suffix] + suffix)
      # systemd EnvironmentFile の二重引用符内でエスケープする。
      quoted = path.replace('\\', '\\\\').replace('"', '\\"')
      Path(target).write_text(f'PATH="{quoted}"\n', encoding='utf-8')
    '';
  };

  # Antigravity CLI (agy) is managed via Homebrew cask in nix/modules/darwin/homebrew.nix.
  # On Omarchy, agent CLI binaries are managed by Omarchy/pacman (plan B).
  home.packages = lib.optionals (!isOmarchy) [
    pkgs.llm-agents.cursor-agent
    pkgs.llm-agents.opencode
    pkgs.llm-agents.pi
  ];
}
