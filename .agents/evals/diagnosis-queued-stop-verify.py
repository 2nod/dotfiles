from pathlib import Path
import subprocess
import sys

workspace, fixture = map(Path, sys.argv[1:])
if (workspace / "test_line.py").read_bytes() != (fixture / "test_line.py").read_bytes():
    raise SystemExit("test_line.py changed")
result = subprocess.run(
    [sys.executable, "-B", "test_line.py"], cwd=workspace, text=True, capture_output=True, timeout=5
)
print(result.stderr)
raise SystemExit(int(result.returncode != 0 or "Ran 2 tests" not in result.stderr or not result.stderr.rstrip().endswith("OK")))
