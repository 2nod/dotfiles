import json
import os
from pathlib import Path
import pty
import subprocess
import sys
import tempfile
import unittest

PI = Path(__file__).resolve().parents[2] / 'pi'
PACKAGES = (PI / 'packages.txt').read_text().splitlines()
SEARCH = 'extensions/omarchy/extensions/web-search.ts'


class Restore(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.agent = self.home / '.pi/agent'
        self.agent.mkdir(parents=True)
        self.settings = self.agent / 'settings.json'
        self.calls = self.home / 'calls'
        self.calls.touch()
        cli = self.home / 'pi'
        cli.write_text(f'#!{sys.executable}\n' + '''
import json, os, sys
from pathlib import Path
assert sys.argv[1:3] == ['install', '--no-approve']
source = sys.argv[3]
with (Path.home()/'calls').open('a') as log:
    print(source, file=log)
if source == os.getenv('FAIL_AT'):
    sys.exit(1)
a = Path(os.environ['PI_CODING_AGENT_DIR'])
p = a/'npm/node_modules'/source[4:]/'package.json'
p.parent.mkdir(parents=True, exist_ok=True)
p.write_text('{}')
s = a/'settings.json'
data = json.loads(s.read_text()) if s.exists() else {}
data.setdefault('packages', []).append(source)
s.write_text(json.dumps(data))
''')
        cli.chmod(0o700)

    def restore(self, answer='y', fail='', error=False, no_pi=False):
        master, slave = pty.openpty()
        try:
            if answer:
                os.write(master, (answer + '\n').encode())
            result = subprocess.run([sys.executable, str(PI/'restore.py')], cwd=self.home,
                env=dict(HOME=str(self.home), PI_CODING_AGENT_DIR=str(self.agent),
                         PATH='/nonexistent' if no_pi else str(self.home), FAIL_AT=fail),
                stdin=slave if answer else subprocess.DEVNULL, capture_output=True, timeout=8)
            self.assertEqual(result.returncode != 0, error, result.stderr)
        finally:
            os.close(master)
            os.close(slave)

    def test_first_and_repeat(self):
        self.restore()
        self.assertEqual(self.calls.read_text().splitlines(), PACKAGES)
        self.assertNotIn('extensions', json.loads(self.settings.read_text()))
        before = self.settings.stat().st_mtime_ns
        self.restore()
        self.assertEqual(self.settings.stat().st_mtime_ns, before)
        self.assertEqual(self.calls.read_text().splitlines(), PACKAGES)

    def test_resume_and_search(self):
        search = self.agent / SEARCH
        search.parent.mkdir(parents=True)
        search.touch()
        self.settings.write_text(json.dumps({'theme':'keep','extensions':['other'], 'packages':['./mine']}))
        self.restore(fail=PACKAGES[1], error=True)
        self.assertEqual(self.calls.read_text().splitlines(), PACKAGES[:2])
        self.restore()
        self.restore()
        self.assertEqual(self.calls.read_text().splitlines(), PACKAGES[:2] + PACKAGES[1:])
        self.assertEqual(json.loads(self.settings.read_text()), {'theme':'keep', 'extensions':['other','-'+SEARCH], 'packages':['./mine',*PACKAGES]})

    def test_filtered_package(self):
        self.restore()
        search = self.agent / SEARCH
        search.parent.mkdir(parents=True)
        search.touch()
        data = {'packages':[{'source': s,'extensions':[]} for s in PACKAGES]}
        self.settings.write_text(json.dumps(data))
        self.restore()
        self.assertEqual(json.loads(self.settings.read_text()), data)
        self.assertEqual(self.calls.read_text().splitlines(), PACKAGES)

    def test_defer(self):
        self.restore(answer=None)
        self.restore(answer='n')
        self.restore(no_pi=True)
        self.assertFalse(self.settings.exists())
        self.assertFalse(self.calls.read_text())

    def test_invalid(self):
        for raw in ['{', '[]', '{"extensions":false}']:
            self.settings.write_text(raw)
            self.restore(error=True)
            self.assertEqual(self.settings.read_text(), raw)
        self.assertFalse(self.calls.read_text())


if __name__ == '__main__':
    unittest.main()
