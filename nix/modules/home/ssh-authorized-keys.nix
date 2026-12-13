{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.ssh;

  normalizedKeys = lib.lists.unique (
    builtins.filter (key: key != "") (map lib.strings.trim cfg.authorizedKeys)
  );

  keysFile = pkgs.writeText "dotfiles-ssh-authorized-keys" (
    lib.optionalString (normalizedKeys != [ ]) (lib.concatStringsSep "\n" normalizedKeys + "\n")
  );

  syncPython = pkgs.writeText "sync-ssh-authorized-keys.py" ''
    import os
    from pathlib import Path
    import stat
    import sys
    import tempfile

    BEGIN_MARKER = "# BEGIN dotfiles-managed authorized_keys"
    END_MARKER = "# END dotfiles-managed authorized_keys"


    def main() -> int:
        if len(sys.argv) != 3:
            print(f"Usage: {sys.argv[0]} <ssh-dir> <keys-file>", file=sys.stderr)
            return 2

        ssh_dir = Path(sys.argv[1])
        keys_file = Path(sys.argv[2])
        auth_keys = ssh_dir / "authorized_keys"
        dry_run = bool(os.environ.get("DRY_RUN"))

        desired_keys = [
            line.strip()
            for line in keys_file.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]

        if os.path.lexists(auth_keys) and not auth_keys.exists():
            print(
                f"Error: {auth_keys} is a broken symlink; refusing to overwrite.",
                file=sys.stderr,
            )
            return 1

        exists = auth_keys.exists()
        is_symlink = auth_keys.is_symlink()
        if exists:
            if auth_keys.is_dir():
                print(f"Error: {auth_keys} is a directory.", file=sys.stderr)
                return 1
            existing_text = auth_keys.read_text(encoding="utf-8")
            existing_lines = existing_text.splitlines()
        else:
            existing_text = None
            existing_lines = []

        begins = [i for i, line in enumerate(existing_lines) if line == BEGIN_MARKER]
        ends = [i for i, line in enumerate(existing_lines) if line == END_MARKER]

        if not begins and not ends:
            block_span = None
        elif len(begins) == 1 and len(ends) == 1 and begins[0] < ends[0]:
            block_span = (begins[0], ends[0])
        else:
            print(
                f"Error: malformed managed markers in {auth_keys}; refusing to modify.",
                file=sys.stderr,
            )
            return 1

        if not desired_keys:
            if block_span is None:
                return 0
            start, end = block_span
            new_lines = existing_lines[:start] + existing_lines[end + 1 :]
        else:
            block = [BEGIN_MARKER, *desired_keys, END_MARKER]
            if block_span is None:
                new_lines = existing_lines + block
            else:
                start, end = block_span
                new_lines = existing_lines[:start] + block + existing_lines[end + 1 :]

        new_text = ("\n".join(new_lines) + "\n") if new_lines else ""

        if dry_run:
            if not exists or is_symlink or existing_text != new_text:
                print(f"[dry-run] would update {auth_keys}")
            return 0

        if not ssh_dir.exists():
            ssh_dir.mkdir(parents=True, mode=0o700, exist_ok=True)
        dir_mode = stat.S_IMODE(ssh_dir.stat().st_mode)
        if dir_mode != 0o700:
            os.chmod(ssh_dir, 0o700)

        needs_write = (not exists) or is_symlink or (existing_text != new_text)
        if needs_write:
            tmp_fd, tmp_name = tempfile.mkstemp(
                prefix=".authorized_keys.tmp.", dir=str(ssh_dir)
            )
            try:
                with os.fdopen(tmp_fd, "w", encoding="utf-8") as fh:
                    os.fchmod(fh.fileno(), 0o600)
                    fh.write(new_text)
                    fh.flush()
                    os.fsync(fh.fileno())
                os.replace(tmp_name, auth_keys)
            except Exception:
                try:
                    os.unlink(tmp_name)
                except OSError:
                    pass
                raise
        else:
            file_mode = stat.S_IMODE(auth_keys.stat().st_mode)
            if file_mode != 0o600:
                os.chmod(auth_keys, 0o600)

        return 0


    if __name__ == "__main__":
        raise SystemExit(main())
  '';

  syncScript = pkgs.writeShellScript "sync-ssh-authorized-keys" ''
    exec ${pkgs.python3}/bin/python3 ${syncPython} "$@"
  '';
in
{
  # ~/.ssh/authorized_keys を home.file で丸ごと置換するとホスト側の既存鍵を消してしまう。
  # そのため activation で管理ブロック（BEGIN/END マーカー）のみを原子的・冪等に同期し、
  # ブロック外の既存鍵を保護しつつ OpenSSH StrictModes 用の権限（0700 / 0600）を整える。
  options.dotfiles.ssh = {
    authorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        ~/.ssh/authorized_keys の管理ブロックに配置する SSH 公開鍵のリスト。
        ブロック外の既存鍵は保持したまま冪等に同期する。
      '';
    };

    syncScript = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = syncScript;
      description = "生成される authorized_keys 同期スクリプト（テスト・検査用）。";
    };
  };

  config = {
    assertions = [
      {
        assertion = builtins.all (key: !lib.hasInfix "\n" key && !lib.hasInfix "\r" key) normalizedKeys;
        message = "dotfiles.ssh.authorizedKeys entries must be single-line SSH public keys.";
      }
    ];

    home.activation.syncSshAuthorizedKeys = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      DRY_RUN="''${DRY_RUN:-}" ${syncScript} ${lib.escapeShellArg "${config.home.homeDirectory}/.ssh"} ${keysFile}
    '';
  };
}
