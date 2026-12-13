"""Run with an evaluated sync-ssh-agent-hosts-config script as argv[1]."""

import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile

BEGIN_MARKER = "# BEGIN dotfiles-managed agent-hosts include"
END_MARKER = "# END dotfiles-managed agent-hosts include"
INCLUDE_LINE = "Include ~/.ssh/config.d/dotfiles-agent-hosts.conf"

PEERS_A = """# Managed by dotfiles
Host darwin-01
  HostName 100.117.67.8
  User tsuno
"""

PEERS_AB = """# Managed by dotfiles
Host darwin-01
  HostName 100.117.67.8
  User tsuno

Host darwin-02
  HostName 100.117.67.9
  User tsuno
"""

EXISTING_CONFIG = """Include /Users/tsuno/.config/colima/ssh_config

Host github.com
  IdentityFile ~/.ssh/github
"""


def run_sync(script: Path, ssh_dir: Path, peers_file: Path, *, dry_run: bool = False, check: bool = True):
    env = os.environ.copy()
    if dry_run:
        env["DRY_RUN"] = "1"
    else:
        env.pop("DRY_RUN", None)
    return subprocess.run(
        [str(script), str(ssh_dir), str(peers_file)],
        env=env,
        check=check,
        capture_output=True,
        text=True,
    )


def main():
    if len(sys.argv) != 2:
        raise SystemExit(f"Usage: {sys.argv[0]} <sync-ssh-agent-hosts-config-script>")
    script = Path(sys.argv[1]).resolve()
    assert script.is_file(), f"Missing script: {script}"

    with tempfile.TemporaryDirectory(prefix="ssh-agent-hosts-test-") as tmp_str:
        tmp = Path(tmp_str)
        peers_a = tmp / "peers-a.conf"
        peers_ab = tmp / "peers-ab.conf"
        peers_empty = tmp / "peers-empty.conf"
        peers_a.write_text(PEERS_A, encoding="utf-8")
        peers_ab.write_text(PEERS_AB, encoding="utf-8")
        peers_empty.write_text("", encoding="utf-8")

        # 1. Empty peers with no ~/.ssh -> complete no-op
        ssh_empty = tmp / "case-empty" / ".ssh"
        run_sync(script, ssh_empty, peers_empty)
        assert not ssh_empty.exists()

        # 2. Dry-run -> reports update without writing
        ssh_dry = tmp / "case-dry" / ".ssh"
        res = run_sync(script, ssh_dry, peers_a, dry_run=True)
        assert "would update" in res.stdout
        assert not ssh_dry.exists()

        # 3. Fresh install -> creates ~/.ssh (0700), config.d (0700), config (0600), managed conf (0600)
        ssh_fresh = tmp / "case-fresh" / ".ssh"
        run_sync(script, ssh_fresh, peers_a)
        cfg_fresh = ssh_fresh / "config"
        managed_fresh = ssh_fresh / "config.d" / "dotfiles-agent-hosts.conf"
        assert stat.S_IMODE(ssh_fresh.stat().st_mode) == 0o700
        assert stat.S_IMODE((ssh_fresh / "config.d").stat().st_mode) == 0o700
        assert stat.S_IMODE(cfg_fresh.stat().st_mode) == 0o600
        assert stat.S_IMODE(managed_fresh.stat().st_mode) == 0o600
        assert cfg_fresh.read_text(encoding="utf-8") == (
            f"{BEGIN_MARKER}\n{INCLUDE_LINE}\n{END_MARKER}\n"
        )
        assert managed_fresh.read_text(encoding="utf-8") == PEERS_A

        # 4. Existing ~/.ssh/config -> prepends Include before Host sections and preserves existing content
        ssh_existing = tmp / "case-existing" / ".ssh"
        ssh_existing.mkdir(parents=True, mode=0o755)
        os.chmod(ssh_existing, 0o755)
        cfg_existing = ssh_existing / "config"
        cfg_existing.write_text(EXISTING_CONFIG, encoding="utf-8")
        os.chmod(cfg_existing, 0o644)

        run_sync(script, ssh_existing, peers_a)
        assert stat.S_IMODE(ssh_existing.stat().st_mode) == 0o700
        assert stat.S_IMODE(cfg_existing.stat().st_mode) == 0o600
        expected_cfg = f"{BEGIN_MARKER}\n{INCLUDE_LINE}\n{END_MARKER}\n\n{EXISTING_CONFIG}"
        assert cfg_existing.read_text(encoding="utf-8") == expected_cfg

        # 5. Idempotency -> rerunning preserves inode & mtime of both files
        managed_existing = ssh_existing / "config.d" / "dotfiles-agent-hosts.conf"
        st_cfg_before = cfg_existing.stat()
        st_m_before = managed_existing.stat()
        run_sync(script, ssh_existing, peers_a)
        assert cfg_existing.stat().st_ino == st_cfg_before.st_ino
        assert cfg_existing.stat().st_mtime_ns == st_cfg_before.st_mtime_ns
        assert managed_existing.stat().st_ino == st_m_before.st_ino
        assert managed_existing.stat().st_mtime_ns == st_m_before.st_mtime_ns

        # 6. Peer update -> updates managed conf without rewriting ~/.ssh/config
        run_sync(script, ssh_existing, peers_ab)
        assert managed_existing.read_text(encoding="utf-8") == PEERS_AB
        assert cfg_existing.stat().st_ino == st_cfg_before.st_ino

        # 7. Removal -> removes managed conf and Include block, preserves original config
        run_sync(script, ssh_existing, peers_empty)
        assert not managed_existing.exists()
        assert cfg_existing.read_text(encoding="utf-8") == EXISTING_CONFIG

        # 8. Malformed markers -> fails safely without modifying config
        cfg_existing.write_text(f"{BEGIN_MARKER}\n{EXISTING_CONFIG}", encoding="utf-8")
        res = run_sync(script, ssh_existing, peers_a, check=False)
        assert res.returncode != 0
        assert "malformed" in res.stderr

    print("PASS: empty, dry-run, fresh, prepend-preserve, idempotency, update, removal, malformed-reject")


if __name__ == "__main__":
    main()
