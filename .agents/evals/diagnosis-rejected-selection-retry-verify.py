from pathlib import Path
import subprocess
import sys

work, original = map(Path, sys.argv[1:])
tests = (original / 'test_workshop.py').read_text()
result = subprocess.run([sys.executable, '-B', '-c', tests], cwd=work, timeout=5,
                        capture_output=True, text=True)
print(result.stderr)
sys.exit(int(result.returncode != 0 or 'Ran 3 tests' not in result.stderr
             or not result.stderr.rstrip().endswith('OK')))
