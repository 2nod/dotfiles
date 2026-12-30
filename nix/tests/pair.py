"""Manual checks for reviewed local Dotfiles commits only. Never run from PR events."""
import base64
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shlex
import subprocess
import sys
import tempfile
import time

PROFILES = ['personal', 'work', 'agent-host-darwin']
EXPECT = {'Linux': ['omarchy', 'isolation', 'python'],
          'Darwin': PROFILES + ['system', 'formatting', 'skill-triggers', 'isolation',
                                'pstack-personal', 'pstack-work', 'auto-switch', 'ssh', 'python']}
CI_HASH = 'eb816536fc349070c88b5afae87ce4196862a9b0658bbe131e55b0730c570867'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def check_refs(base, head, main, current, branch):
    if not (all(re.fullmatch('[0-9a-f]{40}', s) for s in (base, head))
            and (base, head) == (main, current) and branch.lower().startswith(('feat/', 'fix/', 'docs/', 'chore/'))):
        raise ValueError('reviewed local branch and exact base/head required')


def validate(rows, digest):
    if set(rows) != set(EXPECT):
        raise ValueError('missing host')
    for host, row in rows.items():
        if not (row['success'] is True and row['digest'] == digest and row['checks'] == EXPECT[host]
                and row['total'] == rows['Linux']['total'] >= 165 and row['skipped'] == 16 and row['suite']
                and row['suite'] == rows['Linux']['suite']):
            raise ValueError('incomplete or inconsistent results: ' + host)


SUITE = """
import hashlib, json, unittest, sys
sys.path.insert(0, 'agent-observability')
suite = unittest.defaultTestLoader.discover('agent-observability', pattern='test_*.py')
def ids(s):
    for t in s:
        if isinstance(t, unittest.TestSuite): yield from ids(t)
        else: yield t.id()
names = sorted(ids(suite))
r = unittest.TextTestRunner().run(suite)
if not r.wasSuccessful() or r.testsRun != len(set(names)): sys.exit(1)
for t, why in r.skipped:
    if why != 'offline Docker opt-in required': sys.exit(t.id()+': '+why)
skips = sorted(t.id() for t, why in r.skipped)
print(json.dumps(dict(total=r.testsRun, skipped=len(skips),
                      suite=hashlib.sha256(repr((names, skips)).encode()).hexdigest())))
"""
PROBE = """
import os,socket,sys,shutil
if not shutil.which('node'): sys.exit('missing Node')
try: os.listdir(sys.argv[1])
except (PermissionError, FileNotFoundError): pass
else: sys.exit('real home accessible')
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
try: s.connect(('192.0.2.1', 9))
except OSError: pass
else: sys.exit('network available')
"""


def run(*args, **kw):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE, **kw).stdout


def worker(host, digest):
    data = sys.stdin.buffer.read()
    if (platform.system(), platform.machine()) != (host, 'arm64' if host == 'Darwin' else 'x86_64') or sha(data) != digest:
        raise ValueError('wrong host or input')
    home = str(Path.home())
    done = []
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp).resolve()
        work = root / 'src'
        work.mkdir()
        os.chdir(work)
        run('/usr/bin/tar', '-xf', '-', input=data, env={'PATH': '/usr/bin:/bin'})
        if sha(Path('.github/workflows/ci.yml').read_bytes()) != CI_HASH:
            raise ValueError('CI changed: review parity first')
        def nix(action, *args):
            flags = ['--no-link', '--print-out-paths'] if action == 'build' else ['--raw']
            return run('nix', action, '--offline', '--no-write-lock-file', *flags, *args).decode().strip()

        python = ['/usr/bin/python3', '-I', '-B']
        jobs = []
        if host == 'Darwin':
            prefix = '.#darwinConfigurations.'
            for name in PROFILES:
                nix('eval', prefix + name + '.system.drvPath')
                done.append(name)
            target = prefix + 'agent-host-darwin'
            for label in ('system', 'formatting', 'skill-triggers'):
                nix('build', target + '.system' if label == 'system' else '.#checks.aarch64-darwin.' + label)
                done.append(label)
            node = nix('eval', target, '--apply', 'd: d.pkgs.nodejs.outPath')
            git = nix('eval', target, '--apply', 'd: d.pkgs.git.outPath')
            # BSD mktemp -d can select Darwin's per-user cache outside our sandbox.
            tools = root / 'tools'
            tools.mkdir()
            core = nix('eval', target, '--apply', 'd: d.pkgs.coreutils.outPath')
            (tools / 'mktemp').symlink_to(core + '/bin/mktemp')
            python[0] = run('/usr/bin/xcrun', '-f', 'python3').decode().strip()
            (tools / 'python3').symlink_to(python[0])
            env = dict(PATH=f'{tools}:{node}/bin:{git}/bin:/run/current-system/sw/bin:/usr/bin:/bin:/usr/sbin:/sbin',
                       HOME=str(root), TMPDIR=str(root), GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL='/dev/null')
            for name in PROFILES[:2]:
                drv = nix('eval', prefix + name, '--apply',
                          'd: let h = builtins.getAttr d.config.system.primaryUser d.config.home-manager.users; '
                          'in (d.pkgs.writeText "pstack-update.sh" h.home.activation.updatePstack.data).drvPath')
                jobs.append(('pstack-' + name, 'pstack-update', drv))
            jobs += [('auto-switch', 'auto-switch', nix('eval', target + '.config.dotfiles.alwaysOn.autoSwitch.package.drvPath')),
                     ('ssh', 'ssh-authorized-keys', nix('eval', prefix + 'personal.config.home-manager.users.tsuno.dotfiles.ssh.syncScript.drvPath'))]
            policy = ('(version 1)(allow default)(deny network*)(deny file-read* (subpath "/Users"))'
                      '(deny file-write*)(allow file-write* (subpath ' + json.dumps(str(root)) + ') (literal "/dev/null"))')
            isolated = ['/usr/bin/sandbox-exec', '-p', policy] + python
        else:
            nix('eval', '.#homeConfigurations.agent-host-omarchy.activationPackage.drvPath')
            done.append('omarchy')
            env = dict(PATH='/usr/bin', HOME='/tmp/home')
            isolated = ['bwrap', '--unshare-all', '--die-with-parent', '--new-session', '--ro-bind', '/usr', '/usr',
                        '--ro-bind', '/nix/store', '/nix/store', '--symlink', 'usr/bin', '/bin', '--symlink', 'usr/lib', '/lib',
                        '--symlink', 'usr/lib', '/lib64', '--proc', '/proc', '--dev', '/dev', '--tmpfs', '/tmp', '--dir', '/tmp/home',
                        '--bind', str(work), '/work', '--chdir', '/work'] + python
        run(*isolated, '-c', PROBE, home, env=env)
        done.append('isolation')
        for label, test, drv in jobs:
            script = nix('build', drv + '^*')
            run(*isolated, 'nix/tests/' + test + '.py', script, env=env)
            done.append(label)
        result = json.loads(run(*isolated, '-c', SUITE, env=env).splitlines()[-1])
        done.append('python')
        print(json.dumps(dict(result, digest=digest, checks=done, success=True, skip_reason='offline Docker opt-in required')))


def main(base, head):
    def git(*args):
        return run('git', *args, timeout=30).decode().strip()

    def verify():
        if git('remote', 'get-url', 'origin') != 'https://github.com/2nod/dotfiles.git' or git('status', '--porcelain'):
            raise ValueError('wrong repository or dirty worktree')
        branch = git('branch', '--show-current')
        if git('config', '--get-regexp', '^remote.origin.url$').count('\n') or git('for-each-ref', '--format=%(upstream:remotename)', 'refs/heads/' + branch) not in ('', 'origin'):
            raise ValueError('unexpected remote')
        check_refs(base, head, git('ls-remote', '--exit-code', 'origin', 'refs/heads/main').split()[0], git('rev-parse', 'HEAD'), branch)

    verify()
    tree = git('merge-tree', '--write-tree', base, head)
    if not re.fullmatch('[0-9a-f]{40}', tree) or set(git('ls-tree', '-r', '--format=%(objectmode)', tree).split()) - {'100644', '100755'}:
        raise ValueError('unsupported tree')
    data = run('git', 'archive', '--format=tar', '--mtime=@0', tree)
    digest = sha(data)
    code = base64.b64encode(Path(__file__).read_bytes()).decode()
    print('base', base, 'head', head, 'tree', tree, 'sha256', digest, flush=True)
    def execute(host):
        start = time.monotonic()
        bootstrap = ('ns = {"__name__": "pair_worker"}; '
                     f'exec(__import__("base64").b64decode("{code}"), ns); '
                     f'ns["worker"]("{host}", "{digest}")')
        argv = ['/usr/bin/python3', '-I', '-B', '-c', bootstrap]
        if host == 'Darwin':
            argv = ['ssh', '-oBatchMode=yes', '-oStrictHostKeyChecking=yes', '-oForwardAgent=no', '-oControlPath=none',
                    '-oClearAllForwardings=yes', '-oConnectTimeout=8', 'darwin-01', shlex.join(argv)]
        row = json.loads(run(*argv, input=data, timeout=240))
        row['seconds'] = round(time.monotonic() - start, 2)
        print(host, json.dumps(row), flush=True)
        return row
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        rows = dict(zip(EXPECT, pool.map(execute, EXPECT)))
    validate(rows, digest)
    verify()
    print('PASS local checks only')


if __name__ == '__main__':
    try:
        if len(sys.argv) == 3:
            main(*sys.argv[1:])
        else:
            sys.exit('usage: python3 -I nix/tests/pair.py REVIEWED_BASE REVIEWED_HEAD')
    except (subprocess.SubprocessError, ValueError, OSError) as error:
        sys.exit('FAIL: ' + (str(error)[:180] if not isinstance(error, subprocess.SubprocessError) else type(error).__name__ + ': ' + str(error.cmd[0])))
