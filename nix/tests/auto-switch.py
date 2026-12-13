"""Run with an evaluated dotfiles-auto-switch script as argv[1]."""

import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile


def run(cmd, env=None, check=True):
    return subprocess.run(cmd, env=env, check=check, capture_output=True, text=True)


def git(repo, *args):
    return run(["git", "-C", str(repo), *args]).stdout.strip()


def commit_file(repo, name, content, msg):
    path = repo / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    git(repo, "add", name)
    run(
        [
            "git",
            "-C",
            str(repo),
            "-c",
            "user.name=Test",
            "-c",
            "user.email=test@example.invalid",
            "commit",
            "-qm",
            msg,
        ]
    )
    return git(repo, "rev-parse", "HEAD")


def make_mock_cmd(path, log_file, exit_code=0, label="cmd", stdout_template=None):
    stdout_line = f'printf "%s\\n" "{stdout_template}"\n' if stdout_template else ""
    path.write_text(
        f"""#!/usr/bin/env bash
set -euo pipefail
printf '%s %s\\n' "{label}" "$*" >> "{log_file}"
{stdout_line}exit {exit_code}
""",
        encoding="utf-8",
    )
    path.chmod(path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def main():
    if len(sys.argv) != 2:
        raise SystemExit(f"Usage: {sys.argv[0]} <auto-switch-script>")
    script = Path(sys.argv[1]).resolve()
    assert script.is_file(), f"Missing script: {script}"

    with tempfile.TemporaryDirectory(prefix="auto-switch-test-") as tmp_str:
        tmp = Path(tmp_str)
        remote = tmp / "remote.git"
        seed = tmp / "seed"
        local = tmp / "dotfiles"
        state_dir = tmp / "state"
        lock_dir = tmp / "lock"
        calls_log = tmp / "calls.log"
        build_ok = tmp / "build-ok.sh"
        build_fail = tmp / "build-fail.sh"
        switch_ok = tmp / "switch-ok.sh"

        make_mock_cmd(build_ok, calls_log, 0, "BUILD", "/nix/store/mock-darwin-system-$3")
        make_mock_cmd(build_fail, calls_log, 1, "BUILD_FAIL")
        make_mock_cmd(switch_ok, calls_log, 0, "SWITCH")

        run(["git", "init", "--bare", "-b", "main", str(remote)])
        run(["git", "clone", "-q", str(remote), str(seed)])
        git(seed, "checkout", "-q", "-b", "main")
        rev1 = commit_file(seed, "flake.nix", "{ v = 1; }\n", "initial")
        git(seed, "push", "-q", "origin", "main")

        run(["git", "clone", "-q", "-b", "main", str(remote), str(local)])
        rev2 = commit_file(seed, "flake.nix", "{ v = 2; }\n", "advance to rev2")
        git(seed, "push", "-q", "origin", "main")

        def run_auto_switch(build_cmd=build_ok, switch_cmd=switch_ok, check=True):
            env = os.environ.copy()
            env.update(
                {
                    "DOTFILES_AUTO_SWITCH_REPO": str(local),
                    "DOTFILES_AUTO_SWITCH_REMOTE": str(remote),
                    "DOTFILES_AUTO_SWITCH_BRANCH": "main",
                    "DOTFILES_AUTO_SWITCH_PROFILE": "agent-host-darwin",
                    "DOTFILES_AUTO_SWITCH_STATE_DIR": str(state_dir),
                    "DOTFILES_AUTO_SWITCH_LOCK_DIR": str(lock_dir),
                    "DOTFILES_AUTO_SWITCH_RUN_AS_USER": "direct",
                    "DOTFILES_AUTO_SWITCH_BUILD_CMD": str(build_cmd),
                    "DOTFILES_AUTO_SWITCH_SWITCH_CMD": str(switch_cmd),
                }
            )
            return run([str(script)], env=env, check=check)

        def read_calls():
            if not calls_log.exists():
                return []
            return calls_log.read_text(encoding="utf-8").splitlines()

        # 1. Clean main behind remote -> fast-forward, build, switch, stamp
        assert git(local, "rev-parse", "HEAD") == rev1
        res = run_auto_switch()
        assert git(local, "rev-parse", "HEAD") == rev2, res.stdout + res.stderr
        assert (state_dir / "applied-rev").read_text(encoding="utf-8").strip() == rev2
        assert read_calls() == [
            f"BUILD {local} agent-host-darwin {rev2}",
            f"SWITCH {local} agent-host-darwin {rev2} /nix/store/mock-darwin-system-{rev2}",
        ]
        assert not lock_dir.exists()

        # 2. Repeat with no remote change -> no-op
        run_auto_switch()
        assert len(read_calls()) == 2

        # 3. Build failure on rev3 -> fast-forwards, runs build, does NOT switch or advance stamp
        rev3 = commit_file(seed, "flake.nix", "{ v = 3; }\n", "advance to rev3")
        git(seed, "push", "-q", "origin", "main")
        res = run_auto_switch(build_cmd=build_fail, check=False)
        assert res.returncode != 0
        assert git(local, "rev-parse", "HEAD") == rev3
        assert (state_dir / "applied-rev").read_text(encoding="utf-8").strip() == rev2
        assert read_calls()[-1] == f"BUILD_FAIL {local} agent-host-darwin {rev3}"
        assert not lock_dir.exists()

        # 4. Retry rev3 with working build -> succeeds without needing another remote advance
        run_auto_switch(build_cmd=build_ok)
        assert (state_dir / "applied-rev").read_text(encoding="utf-8").strip() == rev3
        assert read_calls()[-2:] == [
            f"BUILD {local} agent-host-darwin {rev3}",
            f"SWITCH {local} agent-host-darwin {rev3} /nix/store/mock-darwin-system-{rev3}",
        ]

        # 5. Dirty working tree -> skip safely without touching file or running switch
        rev4 = commit_file(seed, "flake.nix", "{ v = 4; }\n", "advance to rev4")
        git(seed, "push", "-q", "origin", "main")
        (local / "untracked.tmp").write_text("wip\n", encoding="utf-8")
        before_calls = len(read_calls())
        res = run_auto_switch()
        assert "uncommitted changes" in res.stdout
        assert git(local, "rev-parse", "HEAD") == rev3
        assert len(read_calls()) == before_calls
        (local / "untracked.tmp").unlink()

        # 6. Non-main branch -> skip safely
        git(local, "checkout", "-q", "-b", "feat/work")
        res = run_auto_switch()
        assert "expected 'main'" in res.stdout
        assert len(read_calls()) == before_calls
        git(local, "checkout", "-q", "main")

        # 7. Diverged local commit on main -> skip safely without losing local commit
        local_only = commit_file(local, "local.txt", "mine\n", "local unpushed commit")
        res = run_auto_switch()
        assert "diverged" in res.stdout
        assert git(local, "rev-parse", "HEAD") == local_only
        assert len(read_calls()) == before_calls
        git(local, "reset", "--hard", "-q", rev3)

        # 8. Live lock contention -> skip; stale lock -> recover and apply rev4
        lock_dir.mkdir(parents=True, exist_ok=True)
        (lock_dir / "pid").write_text(f"{os.getpid()}\n", encoding="utf-8")
        res = run_auto_switch()
        assert "already running" in res.stdout
        assert git(local, "rev-parse", "HEAD") == rev3
        assert len(read_calls()) == before_calls

        # Replace with a dead PID -> stale lock is cleaned up and rev4 applies
        (lock_dir / "pid").write_text("999999\n", encoding="utf-8")
        res = run_auto_switch()
        assert "removing stale lock" in res.stdout
        assert git(local, "rev-parse", "HEAD") == rev4
        assert (state_dir / "applied-rev").read_text(encoding="utf-8").strip() == rev4
        assert not lock_dir.exists()

    print(
        "PASS: ff+apply, noop, build-failure retry, dirty skip, branch skip, diverged skip, lock contention & stale recovery"
    )


if __name__ == "__main__":
    main()
