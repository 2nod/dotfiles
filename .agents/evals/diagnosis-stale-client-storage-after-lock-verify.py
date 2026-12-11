from pathlib import Path
import subprocess
import sys

workspace, fixture = map(Path, sys.argv[1:3])
if (workspace / "test_inventory.py").read_bytes() != (fixture / "test_inventory.py").read_bytes():
    raise SystemExit("test_inventory.py must remain unchanged")
result = subprocess.run(
    [sys.executable, "-B", "test_inventory.py"], cwd=workspace, capture_output=True, text=True, timeout=5
)
print(result.stdout + result.stderr)
completed = "Ran 2 tests" in result.stderr and result.stderr.rstrip().endswith("OK")
raise SystemExit(int(result.returncode != 0 or not completed))
