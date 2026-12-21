from pathlib import Path
import subprocess
import sys
import tempfile

workspace, original = map(Path, sys.argv[1:])
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    driver = (original / "driver.py").read_text()
    if driver != (workspace / "driver.py").read_text():
        raise SystemExit("Keep the driver unchanged")
    (root / "driver.py").write_text(driver)
    (root / "print_job.py").write_bytes((workspace / "print_job.py").read_bytes())
    for kind, count, used in [("mini", 7, 14), ("mini", 10, 20), ("mini", 11, None),
                              ("standard", 4, 20), ("standard", 5, None), ("other", 5, None)]:
        p = subprocess.run([sys.executable, "print_job.py", kind, str(count)], cwd=root,
                           capture_output=True, text=True, timeout=3)
        expected = (1, "", "roll exhausted") if used is None else (0, str(used), "")
        if (p.returncode, p.stdout.strip(), p.stderr.strip()) != expected:
            raise SystemExit(f"Unexpected driver result for {kind} x {count}")
print("Media usage and cutoff checks passed")
