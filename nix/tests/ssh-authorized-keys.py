"""Run with an evaluated sync-ssh-authorized-keys script as argv[1]."""

import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile

BEGIN_MARKER = "# BEGIN dotfiles-managed authorized_keys"
END_MARKER = "# END dotfiles-managed authorized_keys"
KEY_A = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHamjzDZBNRP1hMLRMez9TLixdlMskVFlPGF0VPShQn6 muse-agent"
KEY_B = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIChangedKeyForTestOnly00000000000000000000000 other-agent"
EXISTING_KEY_1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExistingUserKeyOne000000000000000000000000 user@laptop"
EXISTING_KEY_2 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIExistingUserKeyTwo000000000000000000000000 user@backup"


def run_sync(script: Path, ssh_dir: Path, keys_file: Path, *, dry_run: bool = False, check: bool = True):
    env = os.environ.copy()
    if dry_run:
        env["DRY_RUN"] = "1"
    else:
        env.pop("DRY_RUN", None)
    return subprocess.run(
        [str(script), str(ssh_dir), str(keys_file)],
        env=env,
        check=check,
        capture_output=True,
        text=True,
    )


def main():
    if len(sys.argv) != 2:
        raise SystemExit(f"Usage: {sys.argv[0]} <sync-ssh-authorized-keys-script>")
    script = Path(sys.argv[1]).resolve()
    assert script.is_file(), f"Missing script: {script}"

    with tempfile.TemporaryDirectory(prefix="ssh-authkeys-test-") as tmp_str:
        tmp = Path(tmp_str)
        keys_a = tmp / "keys-a.txt"
        keys_ab = tmp / "keys-ab.txt"
        keys_empty = tmp / "keys-empty.txt"
        keys_a.write_text(f"{KEY_A}\n", encoding="utf-8")
        keys_ab.write_text(f"{KEY_A}\n{KEY_B}\n", encoding="utf-8")
        keys_empty.write_text("", encoding="utf-8")

        # 1. Empty keys with no ~/.ssh -> complete no-op
        ssh_empty = tmp / "case-empty" / ".ssh"
        run_sync(script, ssh_empty, keys_empty)
        assert not ssh_empty.exists()

        # 2. Dry-run when ~/.ssh doesn't exist -> prints notice, does not create anything
        ssh_dry = tmp / "case-dry" / ".ssh"
        res = run_sync(script, ssh_dry, keys_a, dry_run=True)
        assert "would update" in res.stdout
        assert not ssh_dry.exists()

        # 3. Fresh install -> creates ~/.ssh (0700) and authorized_keys (0600)
        ssh_fresh = tmp / "case-fresh" / ".ssh"
        run_sync(script, ssh_fresh, keys_a)
        auth_fresh = ssh_fresh / "authorized_keys"
        assert stat.S_IMODE(ssh_fresh.stat().st_mode) == 0o700
        assert stat.S_IMODE(auth_fresh.stat().st_mode) == 0o600
        assert auth_fresh.read_text(encoding="utf-8") == (
            f"{BEGIN_MARKER}\n{KEY_A}\n{END_MARKER}\n"
        )

        # 4. Existing file without trailing newline + permissive modes -> preserves key, tightens perms
        ssh_existing = tmp / "case-existing" / ".ssh"
        ssh_existing.mkdir(parents=True, mode=0o755)
        os.chmod(ssh_existing, 0o755)
        auth_existing = ssh_existing / "authorized_keys"
        auth_existing.write_text(EXISTING_KEY_1, encoding="utf-8")
        os.chmod(auth_existing, 0o644)

        run_sync(script, ssh_existing, keys_a)
        assert stat.S_IMODE(ssh_existing.stat().st_mode) == 0o700
        assert stat.S_IMODE(auth_existing.stat().st_mode) == 0o600
        expected_after_append = (
            f"{EXISTING_KEY_1}\n{BEGIN_MARKER}\n{KEY_A}\n{END_MARKER}\n"
        )
        assert auth_existing.read_text(encoding="utf-8") == expected_after_append

        # 5. Idempotency -> rerunning does not rewrite file (inode & mtime preserved)
        st_before = auth_existing.stat()
        run_sync(script, ssh_existing, keys_a)
        st_after = auth_existing.stat()
        assert st_before.st_ino == st_after.st_ino
        assert st_before.st_mtime_ns == st_after.st_mtime_ns

        # 6. Update block with trailing manual key after block -> keeps both before & after keys
        auth_existing.write_text(
            expected_after_append + f"{EXISTING_KEY_2}\n", encoding="utf-8"
        )
        run_sync(script, ssh_existing, keys_ab)
        assert auth_existing.read_text(encoding="utf-8") == (
            f"{EXISTING_KEY_1}\n{BEGIN_MARKER}\n{KEY_A}\n{KEY_B}\n{END_MARKER}\n{EXISTING_KEY_2}\n"
        )

        # 7. Revoke all managed keys (empty keys file) -> strips managed block, keeps manual keys
        run_sync(script, ssh_existing, keys_empty)
        assert auth_existing.read_text(encoding="utf-8") == (
            f"{EXISTING_KEY_1}\n{EXISTING_KEY_2}\n"
        )
        # Subsequent run with empty keys leaves file untouched
        st_before = auth_existing.stat()
        run_sync(script, ssh_existing, keys_empty)
        st_after = auth_existing.stat()
        assert st_before.st_ino == st_after.st_ino
        assert st_before.st_mtime_ns == st_after.st_mtime_ns

        # 8. Symlinked authorized_keys -> migrates content to regular 0600 file
        ssh_sym = tmp / "case-symlink" / ".ssh"
        ssh_sym.mkdir(parents=True, mode=0o700)
        target = tmp / "ro-authorized-keys"
        target.write_text(f"{EXISTING_KEY_1}\n", encoding="utf-8")
        os.chmod(target, 0o444)
        auth_sym = ssh_sym / "authorized_keys"
        auth_sym.symlink_to(target)

        run_sync(script, ssh_sym, keys_a)
        assert not auth_sym.is_symlink()
        assert stat.S_IMODE(auth_sym.stat().st_mode) == 0o600
        assert auth_sym.read_text(encoding="utf-8") == expected_after_append
        assert target.read_text(encoding="utf-8") == f"{EXISTING_KEY_1}\n"

        # 9. Malformed / unclosed marker -> fails safely without modifying file
        ssh_bad = tmp / "case-bad" / ".ssh"
        ssh_bad.mkdir(parents=True, mode=0o700)
        auth_bad = ssh_bad / "authorized_keys"
        bad_content = f"{EXISTING_KEY_1}\n{BEGIN_MARKER}\n{EXISTING_KEY_2}\n"
        auth_bad.write_text(bad_content, encoding="utf-8")
        res = run_sync(script, ssh_bad, keys_a, check=False)
        assert res.returncode != 0
        assert "malformed managed markers" in res.stderr
        assert auth_bad.read_text(encoding="utf-8") == bad_content

    print(
        "PASS: empty noop, dry-run, fresh create, preserve existing/perms, idempotent, update, revoke, symlink migrate, malformed guard"
    )


if __name__ == "__main__":
    main()
