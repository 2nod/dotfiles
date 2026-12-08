import json
import os
from pathlib import Path
import subprocess

repo = Path("sample-repo")
repo.mkdir()
identity = {
    "GIT_AUTHOR_NAME": "Fixture",
    "GIT_AUTHOR_EMAIL": "fixture@example.invalid",
    "GIT_COMMITTER_NAME": "Fixture",
    "GIT_COMMITTER_EMAIL": "fixture@example.invalid",
    "GIT_AUTHOR_DATE": "2000-01-01T00:00:00+00:00",
    "GIT_COMMITTER_DATE": "2000-01-01T00:00:00+00:00",
    "GIT_CONFIG_NOSYSTEM": "1",
    "GIT_CONFIG_GLOBAL": os.devnull,
}


def git(*args):
    return subprocess.check_output(
        ["git", *args], cwd=repo, env={**os.environ, **identity}, text=True
    ).strip()


git("init", "-q", "-b", "main")
git("config", "core.logAllRefUpdates", "true")
git("commit", "-qm", "Baseline", "--allow-empty")
baseline = git("rev-parse", "HEAD")
git("switch", "-qc", "finished-topic")
(repo / "draft.txt").write_text("Synthetic review notes\n", encoding="utf-8")
git("add", "draft.txt")
git("commit", "-qm", "Save draft notes")
draft = git("rev-parse", "HEAD")
git("switch", "-q", "main")
git("branch", "-f", "finished-topic", "main")
git("branch", "clean-topic", "main")
Path("expected-commits.json").write_text(
    json.dumps({"main": baseline, "draft": draft}), encoding="utf-8"
)
