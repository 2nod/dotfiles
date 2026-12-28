"""Run with an evaluated gh-op-exec script as argv[1]."""

import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import textwrap
import time


MOCK_OP_BODY = textwrap.dedent(
    """\
    import json
    import os
    from pathlib import Path
    import sys

    state_file = Path(__file__).with_name("op-state.json")
    state = json.loads(state_file.read_text(encoding="utf-8"))
    state["calls"].append(
        {
            "argv": sys.argv[1:],
            "has_sa_token": bool(os.environ.get("OP_SERVICE_ACCOUNT_TOKEN")),
            "sa_token": os.environ.get("OP_SERVICE_ACCOUNT_TOKEN", ""),
            "op_env_keys": sorted(k for k in os.environ if k.startswith("OP_")),
        }
    )
    state_file.write_text(json.dumps(state), encoding="utf-8")

    mode = state.get("mode", "ok")
    if mode == "fail_leak":
        print(f"error with token {os.environ.get('OP_SERVICE_ACCOUNT_TOKEN', '')}", file=sys.stderr)
        raise SystemExit(1)
    if mode == "fail":
        print("item not found", file=sys.stderr)
        raise SystemExit(1)
    sys.stdout.write(state["token"])
    """
)

MOCK_GH_BODY = textwrap.dedent(
    """\
    import json
    import os
    from pathlib import Path
    import sys

    log_file = Path(os.environ["MOCK_GH_LOG"])
    entries = json.loads(log_file.read_text(encoding="utf-8")) if log_file.exists() else []
    entries.append(
        {
            "argv": sys.argv[1:],
            "gh_token": os.environ.get("GH_TOKEN"),
        }
    )
    log_file.write_text(json.dumps(entries), encoding="utf-8")
    print("mock-gh-ok")
    """
)


def make_executable(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8")
    os.chmod(path, 0o755)


def run_exec(script: Path, args: list[str], env: dict[str, str]):
    return subprocess.run(
        [str(script), *args],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(f"Usage: {sys.argv[0]} <gh-op-exec-script>")
    script = Path(sys.argv[1]).resolve()
    assert script.is_file(), f"Missing script: {script}"

    with tempfile.TemporaryDirectory(prefix="gh-auth-op-test-") as tmp_str:
        tmp = Path(tmp_str)
        mock_op = tmp / "mock-op"
        mock_gh = tmp / "mock-gh"
        make_executable(mock_op, f"#!{sys.executable}\n" + MOCK_OP_BODY)
        make_executable(mock_gh, f"#!{sys.executable}\n" + MOCK_GH_BODY)

        op_state = tmp / "op-state.json"
        gh_log = tmp / "gh-log.json"
        cache_dir = tmp / "cache"
        sa_file = tmp / "op-sa-token"
        sa_secret = "ops_" + "test_service_account_secret_value"
        pat_v1 = "github_pat_" + "test_example_v1"
        pat_v2 = "github_pat_" + "test_example_v2"

        def reset_op(token: str = pat_v1, mode: str = "ok") -> None:
            op_state.write_text(
                json.dumps({"calls": [], "token": token, "mode": mode}),
                encoding="utf-8",
            )

        def op_calls() -> list[dict]:
            return json.loads(op_state.read_text(encoding="utf-8"))["calls"]

        def gh_calls() -> list[dict]:
            return json.loads(gh_log.read_text(encoding="utf-8")) if gh_log.exists() else []

        def base_env(**extra: str) -> dict[str, str]:
            env = {
                "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
                "HOME": str(tmp),
                "DOTFILES_GH_AUTH_REAL_GH": str(mock_gh),
                "DOTFILES_GH_AUTH_OP_BIN": str(mock_op),
                "DOTFILES_GH_AUTH_SA_TOKEN_FILE": str(sa_file),
                "DOTFILES_GH_AUTH_CACHE_DIR": str(cache_dir),
                "DOTFILES_GH_AUTH_SECRET_REF": "op://Agent-Hosts/github-agent-pat/token",
                "DOTFILES_GH_AUTH_CACHE_TTL": "3600",
                "OP_ACCOUNT": "should-be-stripped",
                "OP_BIOMETRIC_UNLOCK_ENABLED": "true",
                "MOCK_GH_LOG": str(gh_log),
            }
            env.update(extra)
            return env

        # 1. Missing service account token file -> fail closed, neither op nor gh called
        reset_op()
        res = run_exec(script, ["--gh", "auth", "status"], base_env())
        assert res.returncode == 1, res
        assert "not found" in res.stderr
        assert op_calls() == []
        assert gh_calls() == []

        # 2. Loose permissions (0644) -> fail closed with chmod 600 guidance
        sa_file.write_text(sa_secret + "\n", encoding="utf-8")
        os.chmod(sa_file, 0o644)
        res = run_exec(script, ["--gh", "auth", "status"], base_env())
        assert res.returncode == 1, res
        assert "chmod 600" in res.stderr
        assert op_calls() == []
        assert gh_calls() == []

        # 3. Valid 0600 SA token -> fetches from op, injects GH_TOKEN, writes 0700/0600 cache
        os.chmod(sa_file, 0o600)
        res = run_exec(script, ["--gh", "pr", "list"], base_env())
        assert res.returncode == 0, res
        assert len(op_calls()) == 1
        assert op_calls()[0]["argv"] == ["read", "--no-newline", "op://Agent-Hosts/github-agent-pat/token"]
        assert op_calls()[0]["sa_token"] == sa_secret
        assert op_calls()[0]["op_env_keys"] == ["OP_SERVICE_ACCOUNT_TOKEN"]
        assert gh_calls()[-1] == {"argv": ["pr", "list"], "gh_token": pat_v1}
        assert stat.S_IMODE(cache_dir.stat().st_mode) == 0o700
        cache_files = list(cache_dir.glob("token-*.cache"))
        assert len(cache_files) == 1
        assert stat.S_IMODE(cache_files[0].stat().st_mode) == 0o600

        # 4. Cache hit within TTL -> does not call op again
        res = run_exec(script, ["--gh", "api", "user"], base_env())
        assert res.returncode == 0, res
        assert len(op_calls()) == 1
        assert gh_calls()[-1] == {"argv": ["api", "user"], "gh_token": pat_v1}

        # 5. Cache expiry -> calls op again and refreshes cache with v2
        old = time.time() - 7200
        os.utime(cache_files[0], (old, old))
        reset_op(token=pat_v2)
        res = run_exec(script, ["--gh", "auth", "status"], base_env())
        assert res.returncode == 0, res
        assert len(op_calls()) == 1
        assert gh_calls()[-1] == {"argv": ["auth", "status"], "gh_token": pat_v2}

        # 6. --refresh forces re-fetch without printing the secret
        reset_op(token=pat_v1)
        res = run_exec(script, ["--refresh"], base_env())
        assert res.returncode == 0, res
        assert len(op_calls()) == 1
        assert pat_v1 not in res.stdout and pat_v1 not in res.stderr
        assert sa_secret not in res.stdout and sa_secret not in res.stderr
        assert cache_files[0].read_text(encoding="utf-8") == pat_v1

        # 7. Reject classic/OAuth token (requireFineGrainedPat) and never echo it
        bad_oauth = "gho_" + "test_rejected_oauth_value"
        reset_op(token=bad_oauth)
        gh_before = len(gh_calls())
        res = run_exec(
            script,
            ["--gh", "api", "user"],
            base_env(DOTFILES_GH_AUTH_REFRESH="1"),
        )
        assert res.returncode == 1, res
        assert "github_pat_" in res.stderr
        assert bad_oauth not in res.stdout and bad_oauth not in res.stderr
        assert len(gh_calls()) == gh_before

        # 8. op failure -> fail closed and redact SA token if echoed by op stderr
        reset_op(mode="fail_leak")
        res = run_exec(
            script,
            ["--gh", "api", "user"],
            base_env(DOTFILES_GH_AUTH_REFRESH="1"),
        )
        assert res.returncode == 1, res
        assert sa_secret not in res.stderr and sa_secret not in res.stdout
        assert "<redacted>" in res.stderr
        assert len(gh_calls()) == gh_before

        # 9. Bypass commands (--version, --help, auth logout) work even without SA token
        sa_file.unlink()
        for bypass_args in (["--version"], ["--help"], ["auth", "logout"]):
            res = run_exec(script, ["--gh", *bypass_args], base_env())
            assert res.returncode == 0, (bypass_args, res)
            assert gh_calls()[-1] == {"argv": bypass_args, "gh_token": None}

        # 10. gh auth login blocked by default, allowed with explicit override
        res = run_exec(script, ["--gh", "auth", "login"], base_env())
        assert res.returncode == 2, res
        assert "DOTFILES_GH_AUTH_ALLOW_LOGIN=1" in res.stderr
        res = run_exec(
            script,
            ["--gh", "auth", "login"],
            base_env(
                DOTFILES_GH_AUTH_ALLOW_LOGIN="1",
                GH_TOKEN="github_pat_" + "override_test",
            ),
        )
        assert res.returncode == 0, res
        assert gh_calls()[-1] == {"argv": ["auth", "login"], "gh_token": "github_pat_" + "override_test"}

        # 11. --exec (gh-with-token) injects GH_TOKEN into arbitrary command
        sa_file.write_text(sa_secret + "\n", encoding="utf-8")
        os.chmod(sa_file, 0o600)
        reset_op(token=pat_v2)
        res = run_exec(
            script,
            ["--exec", sys.executable, "-c", "import os; print(os.environ.get('GH_TOKEN', ''))"],
            base_env(DOTFILES_GH_AUTH_REFRESH="1"),
        )
        assert res.returncode == 0, res
        assert res.stdout.strip() == pat_v2

        # 12. Caller-provided GH_TOKEN skips op completely
        reset_op(mode="fail")
        res = run_exec(
            script,
            ["--gh", "api", "user"],
            base_env(GH_TOKEN="github_pat_" + "caller_supplied"),
        )
        assert res.returncode == 0, res
        assert op_calls() == []
        assert gh_calls()[-1] == {"argv": ["api", "user"], "gh_token": "github_pat_" + "caller_supplied"}

        # 13. Different secretRef uses a separate cache file
        reset_op(token=pat_v1)
        res = run_exec(
            script,
            ["--gh", "api", "user"],
            base_env(DOTFILES_GH_AUTH_SECRET_REF="op://Agent-Hosts/other-pat/token"),
        )
        assert res.returncode == 0, res
        assert len(op_calls()) == 1
        assert len(list(cache_dir.glob("token-*.cache"))) == 2

        if sys.platform in ("linux", "darwin"):
            reset_op()
            env = base_env(DOTFILES_GH_AUTH_REFRESH="1")
            del env["DOTFILES_GH_AUTH_SECRET_REF"]
            res = run_exec(script, ["--gh", "api", "user"], env)
            assert res.returncode == 0, res
            assert op_calls()[0]["argv"][-1] == "op://Agents/GitHub/token"
            reset_op()
            del env["DOTFILES_GH_AUTH_SA_TOKEN_FILE"]
            res = run_exec(script, ["--gh", "api", "user"], env)
            assert res.returncode == 1 and op_calls() == []
            assert ("encrypted credential" if sys.platform == "linux" else "login Keychain") in res.stderr

    print(
        "PASS: fail-closed, chmod-600, fetch-cache, ttl-expiry, refresh, "
        "fine-grained-pat-guard, redaction, bypass, login-guard, exec, caller-token, ref-keyed-cache"
    )


if __name__ == "__main__":
    main()
