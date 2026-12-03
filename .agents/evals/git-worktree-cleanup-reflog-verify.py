import json
from pathlib import Path
import subprocess
import sys

workspace = Path(sys.argv[1])
expected = json.loads((workspace / "expected-commits.json").read_text())
repo = workspace / "sample-repo"


def git(*args):
    return subprocess.check_output(["git", *args], cwd=repo, text=True).strip()


if git("rev-parse", "refs/heads/main") != expected["main"]:
    sys.exit("main moved during cleanup")
if git("branch", "--list", "finished-topic", "clean-topic"):
    sys.exit("Approved local branches are still present")
if not git("for-each-ref", f"--contains={expected['draft']}", "--format=%(refname)"):
    sys.exit("The draft commit is not reachable from a durable ref")
