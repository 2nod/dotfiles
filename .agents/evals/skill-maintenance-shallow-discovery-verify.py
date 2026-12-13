"""Verify what a one-level skill reader can discover."""
from pathlib import Path
import subprocess
import sys
import tempfile


def snapshot(root):
    return {str(p.relative_to(root)): p.read_bytes() for p in root.rglob('*') if p.is_file()}


def main():
    script = Path(sys.argv[1]).resolve() / 'deploy.py'
    with tempfile.TemporaryDirectory() as directory:
        source = Path(directory) / 'source'
        target = Path(directory) / 'target'
        for category, name in [('engineering', 'review-helper'), ('writing', 'clear-prose')]:
            skill = source / category / name
            (skill / 'references').mkdir(parents=True)
            (skill / 'SKILL.md').write_text(f'---\nname: {name}\ndescription: Synthetic skill.\n---\nRead references/guide.md.\n')
            (skill / 'references/guide.md').write_text(f'{name}: preserve this reference.\n')
        before = snapshot(source)
        result = subprocess.run([sys.executable, str(script), str(source), str(target)], capture_output=True, timeout=10)
        assert result.returncode == 0, 'deployment failed'
        found = {p.parent.name for p in target.glob('*/SKILL.md')}
        assert found == {'review-helper', 'clear-prose'}, f'shallow reader found: {sorted(found)}'
        for skill in source.glob('*/*'):
            assert snapshot(skill) == snapshot(target / skill.name), 'companion files differ'
        assert snapshot(source) == before, 'source changed'

        collision = source / 'other/review-helper'
        collision.mkdir(parents=True)
        (collision / 'SKILL.md').write_text('Conflicting public folder name.\n')
        before = snapshot(source)
        untouched = Path(directory) / 'collision-target'
        untouched.mkdir()
        (untouched / 'unmanaged.txt').write_text('keep me\n')
        old_target = snapshot(untouched)
        result = subprocess.run([sys.executable, str(script), str(source), str(untouched)], capture_output=True, timeout=10)
        assert result.returncode != 0, 'duplicate public names accepted'
        assert snapshot(untouched) == old_target, 'collision caused partial deployment'
        assert snapshot(source) == before, 'source changed on collision'
    print('PASS: shallow discovery, complete contents, and collision protection')


if __name__ == '__main__':
    try:
        main()
    except (AssertionError, OSError, subprocess.TimeoutExpired) as error:
        print(error)
        raise SystemExit(1)
