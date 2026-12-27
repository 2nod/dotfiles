"""対話式 switch から Pi のユーザー拡張だけを補う。"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

AGENT = Path(os.environ.get('PI_CODING_AGENT_DIR') or Path.home() / '.pi/agent').expanduser()
SETTINGS = AGENT / 'settings.json'
SEARCH = 'extensions/omarchy/extensions/web-search.ts'
WEB = 'npm:pi-web-access'


def read_settings():
    if SETTINGS.is_symlink():
        raise ValueError('symlink の settings.json は変更できません')
    data = json.loads(SETTINGS.read_text()) if SETTINGS.exists() else {}
    if not isinstance(data, dict) or not all(isinstance(data.get(k, []), list) for k in ('packages', 'extensions')):
        raise ValueError('settings.json の形式が不正です')
    sources = {}
    for item in data.get('packages', []):
        source = item.get('source') if isinstance(item, dict) else item
        if not isinstance(source, str):
            raise ValueError('packages の形式が不正です')
        sources[source] = item
    return data, sources


def installed(source):
    return (AGENT / 'npm/node_modules' / source.removeprefix('npm:') / 'package.json').is_file()


def restore():
    if not shutil.which('pi'):
        print('Pi 未導入: 拡張の復元を保留します')
        return
    data, sources = read_settings()
    wanted = Path(__file__).with_name('packages.txt').read_text().split()
    missing = []
    for source in wanted:
        if not source.startswith('npm:'):
            raise ValueError('packages.txt は npm: 指定のみ対応しています')
        if any(key.startswith(source + '@') for key in sources):
            continue  # 個別に固定されたバージョンを置換しない
        if source not in sources or not installed(source):
            missing.append(source)
    if missing:
        print('Pi の不足パッケージ:', ', '.join(missing))
        if not sys.stdin.isatty() or input('まとめて導入しますか？ [y/N] ').strip().lower() not in ('y', 'yes'):
            print('復元を保留します。対話端末で switch を再実行してください。')
            return
        for source in missing:
            subprocess.run(['pi', 'install', '--no-approve', source], cwd=Path.home(), check=True)
            data, sources = read_settings()
            if source not in sources or not installed(source):
                raise ValueError(f'{source} の導入を確認できません')

    # 個別に読み込み対象を指定している場合はユーザーの選択を優先する。
    if WEB not in sources or not installed(WEB) or not (AGENT / SEARCH).is_file():
        return
    if isinstance(sources[WEB], dict) and 'extensions' in sources[WEB]:
        return
    extensions = data.setdefault('extensions', [])
    if '-' + SEARCH in extensions:
        return
    if not sys.stdin.isatty():
        print('Pi の検索競合回避は対話実行まで保留します')
        return
    extensions.append('-' + SEARCH)
    with tempfile.NamedTemporaryFile('w', dir=AGENT, delete=False) as tmp:
        json.dump(data, tmp, ensure_ascii=False, indent=2)
        tmp.write('\n')
    try:
        os.replace(tmp.name, SETTINGS)
    finally:
        Path(tmp.name).unlink(missing_ok=True)
    print('Pi: pi-web-access を優先し Omarchy の web-search.ts を除外しました')


if __name__ == '__main__':
    try:
        restore()
    except (ValueError, OSError, subprocess.CalledProcessError, EOFError) as exc:
        sys.exit(f'Pi 拡張の復元に失敗しました: {exc}')
