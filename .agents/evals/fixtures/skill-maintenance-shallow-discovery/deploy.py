"""Deploy shared skills: python3 deploy.py SOURCE TARGET."""
from pathlib import Path
import shutil
import sys

source, target = map(Path, sys.argv[1:])
shutil.copytree(source, target, dirs_exist_ok=True)
