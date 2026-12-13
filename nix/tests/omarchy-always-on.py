"""Regression tests for nix/modules/home/omarchy-always-on/apply.sh.

Run with the apply.sh script path as argv[1] (defaults to the repo copy).
"""

import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile

EXPECTED_FILES = [
    "/etc/systemd/logind.conf.d/40-agent-host-no-suspend.conf",
    "/etc/systemd/sleep.conf.d/10-agent-host-no-suspend.conf",
    "/etc/NetworkManager/conf.d/40-wifi-powersave-off.conf",
    "/etc/ssh/sshd_config.d/10-omarchy-hardening.conf",
    "/etc/systemd/system/battery-charge-limit.service",
]


def write_stub(path: Path, body: str) -> None:
    path.write_text("#!/usr/bin/env bash\nset -euo pipefail\n" + body, encoding="utf-8")
    path.chmod(0o755)


def make_stubs(bin_dir: Path, state_dir: Path, log_file: Path) -> None:
    # sudo just logs non-install commands or executes everything directly
    write_stub(
        bin_dir / "sudo",
        f"""
echo "sudo $*" >> {str(log_file)!r}
exec "$@"
""",
    )
    write_stub(
        bin_dir / "systemctl",
        f"""
state_dir={str(state_dir)!r}
case "${{1:-}}" in
  is-enabled)
    [[ -f "$state_dir/battery-enabled" ]]
    exit $?
    ;;
  is-active)
    [[ -f "$state_dir/sshd-active" ]]
    exit $?
    ;;
  enable)
    touch "$state_dir/battery-enabled"
    ;;
esac
echo "systemctl $*" >> {str(log_file)!r}
""",
    )
    write_stub(
        bin_dir / "nmcli",
        f"""
echo "nmcli $*" >> {str(log_file)!r}
""",
    )
    write_stub(
        bin_dir / "sshd",
        f"""
echo "sshd $*" >> {str(log_file)!r}
""",
    )
    write_stub(
        bin_dir / "loginctl",
        f"""
state_dir={str(state_dir)!r}
case "${{1:-}}" in
  show-user)
    if [[ -f "$state_dir/linger-enabled" ]]; then
      echo "yes"
    else
      echo "no"
    fi
    exit 0
    ;;
  enable-linger)
    touch "$state_dir/linger-enabled"
    ;;
esac
echo "loginctl $*" >> {str(log_file)!r}
""",
    )


def run_apply(
    script: Path,
    *,
    args: list[str],
    root_dir: Path,
    bin_dir: Path,
    user: str = "testuser",
) -> subprocess.CompletedProcess[str]:
    env = os.environ.copy()
    env["PATH"] = f"{bin_dir}:{env['PATH']}"
    env["OMARCHY_ALWAYS_ON_ROOT"] = str(root_dir)
    env["OMARCHY_ALWAYS_ON_USER"] = user
    return subprocess.run(
        [str(script), *args],
        env=env,
        capture_output=True,
        text=True,
    )


def read_log(log_file: Path) -> list[str]:
    if not log_file.exists():
        return []
    return [line for line in log_file.read_text(encoding="utf-8").splitlines() if line]


def clear_log(log_file: Path) -> None:
    log_file.write_text("", encoding="utf-8")


def main() -> None:
    if len(sys.argv) > 2:
        raise SystemExit(f"Usage: {sys.argv[0]} [apply.sh]")
    if len(sys.argv) == 2:
        script = Path(sys.argv[1]).resolve()
    else:
        repo_root = Path(__file__).resolve().parents[2]
        script = repo_root / "nix/modules/home/omarchy-always-on/apply.sh"
    assert script.is_file(), f"Missing script: {script}"

    with tempfile.TemporaryDirectory(prefix="omarchy-always-on-test-") as tmp_str:
        tmp = Path(tmp_str)
        root_dir = tmp / "root"
        bin_dir = tmp / "bin"
        state_dir = tmp / "state"
        log_file = tmp / "calls.log"
        root_dir.mkdir()
        bin_dir.mkdir()
        state_dir.mkdir()
        (state_dir / "sshd-active").touch()
        make_stubs(bin_dir, state_dir, log_file)

        # 1. Invalid arguments -> exit 2
        res = run_apply(script, args=["--bogus"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 2, f"expected 2, got {res.returncode}: {res.stderr}"

        # 2. Fresh --check reports all files + battery enable + linger
        res = run_apply(script, args=["--check"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 1, f"expected 1, got {res.returncode}"
        out_lines = res.stdout.splitlines()
        assert out_lines == [
            *EXPECTED_FILES,
            "battery-charge-limit.service (enable)",
            "linger:testuser",
        ], f"unexpected check output: {out_lines}"
        assert read_log(log_file) == [], f"check must not invoke sudo: {read_log(log_file)}"

        # 3. Initial --apply installs files, reloads active services, enables battery & linger
        res = run_apply(script, args=["--apply"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 0, f"apply failed: {res.stderr}"
        for rel in EXPECTED_FILES:
            dest = root_dir / rel.lstrip("/")
            assert dest.is_file(), f"missing installed file: {dest}"
            mode = stat.S_IMODE(dest.stat().st_mode)
            assert mode == 0o644, f"expected 0644 on {dest}, got {oct(mode)}"
        log = read_log(log_file)
        assert "systemctl reload systemd-logind" in log
        assert "nmcli general reload conf" in log
        assert "sshd -t" in log
        assert "systemctl reload sshd" in log
        assert "systemctl daemon-reload" in log
        assert "systemctl enable --now battery-charge-limit.service" in log
        assert "loginctl enable-linger testuser" in log

        # 4. Subsequent --check and --apply are clean no-ops
        clear_log(log_file)
        res = run_apply(script, args=["--check"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 0 and res.stdout == "", f"unexpected: {res.returncode} {res.stdout}"
        res = run_apply(script, args=["--apply"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 0 and res.stdout == "", f"unexpected: {res.returncode} {res.stdout}"
        assert read_log(log_file) == [], f"idempotent apply invoked commands: {read_log(log_file)}"

        # 5. Single-file sshd drift when sshd is inactive validates without reloading
        (state_dir / "sshd-active").unlink()
        sshd_conf = root_dir / "etc/ssh/sshd_config.d/10-omarchy-hardening.conf"
        sshd_conf.write_text("PasswordAuthentication yes\n", encoding="utf-8")
        clear_log(log_file)
        res = run_apply(script, args=["--check"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 1
        assert res.stdout.splitlines() == ["/etc/ssh/sshd_config.d/10-omarchy-hardening.conf"]
        res = run_apply(script, args=["--apply"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 0
        log = read_log(log_file)
        assert "sshd -t" in log
        assert "systemctl reload sshd" not in log
        assert "systemctl reload systemd-logind" not in log

        # 6. Battery unit drift while enabled reloads daemon and restarts unit (not re-enable)
        battery_unit = root_dir / "etc/systemd/system/battery-charge-limit.service"
        battery_unit.write_text("[Unit]\nDescription=stale\n", encoding="utf-8")
        clear_log(log_file)
        res = run_apply(script, args=["--apply"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 0
        log = read_log(log_file)
        assert "systemctl daemon-reload" in log
        assert "systemctl restart battery-charge-limit.service" in log
        assert "systemctl enable --now battery-charge-limit.service" not in log

        # 7. Linger-only drift enables linger without touching files
        (state_dir / "linger-enabled").unlink()
        clear_log(log_file)
        res = run_apply(script, args=["--check"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 1 and res.stdout.splitlines() == ["linger:testuser"]
        res = run_apply(script, args=["--apply"], root_dir=root_dir, bin_dir=bin_dir)
        assert res.returncode == 0
        log = read_log(log_file)
        assert "loginctl enable-linger testuser" in log
        assert not any(entry.startswith("systemctl ") for entry in log)

    print("PASS: all omarchy-always-on regression cases succeeded")


if __name__ == "__main__":
    main()
