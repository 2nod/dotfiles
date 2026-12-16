"""Keep shared policy sections aligned without rewriting runtime-specific files."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
CODEX = 'codex/AGENTS.md'
CLAUDE = 'claude/CLAUDE.md'
ALL = (CODEX, CLAUDE, 'pi/AGENTS.md', 'opencode/AGENTS.md')


def section(text, heading, *, optional=False):
    chunks = re.split(r'^##[ \t]+(.+?)[ \t]*$', text, flags=re.MULTILINE)
    bodies = [body.strip() for title, body in zip(chunks[1::2], chunks[2::2])
              if title == heading]
    if optional and not bodies:
        return None
    if len(bodies) != 1 or not bodies[0]:
        raise ValueError(f'expected one non-empty section: {heading}')
    return bodies[0]


def check_shared(files, heading, *, optional=False):
    reference = next(iter(files))
    expected = None
    for path, text in files.items():
        try:
            actual = section(text, heading, optional=optional)
        except ValueError as exc:
            raise ValueError(f'{path}: {exc}') from exc
        if path == reference:
            expected = actual
        elif actual != expected:
            raise ValueError(f'{path}: {heading} differs from {reference}')


class SharedInstructionsTest(unittest.TestCase):
    def test_shared_sections(self):
        files = {path: (ROOT / path).read_text(encoding='utf-8') for path in ALL}
        check_shared(files, 'UI copy')
        check_shared({path: files[path] for path in (CODEX, CLAUDE)}, '実装・実験レポート')
        self.assertEqual(section(files[CODEX], 'skill eval case の継続追加'),
                         section((ROOT / 'pi/system-append.md').read_text(encoding='utf-8'),
                                 '評価ケースの追加'))

    def test_independent_policy_trials(self):
        # A trial may be absent on main. Once present, it must agree on every target.
        for title, targets in [
            ('相談と作業範囲', ALL),
            ('レビューと動作確認', ALL),
            ('作業結果の報告', ALL),
            ('大きな出力の扱い', (CODEX, CLAUDE)),
        ]:
            with self.subTest(title=title):
                files = {path: (ROOT / path).read_text(encoding='utf-8') for path in targets}
                check_shared(files, title, optional=True)

    def test_trial_can_be_absent_only_on_all_targets(self):
        check_shared({'a': '', 'b': ''}, 'Trial', optional=True)
        for a, b in [('', '##  Trial  \ntext'), ('## Trial\ntext', '')]:
            with self.assertRaises(ValueError):
                check_shared({'a': a, 'b': b}, 'Trial', optional=True)

    def test_runtime_differences_are_allowed(self):
        check_shared({'a': '## Shared\ntext\n## pstack\nfirst',
                      'b': '# Title\n## Shared\ntext\n## pstack\nsecond'}, 'Shared')

    def test_drift_missing_empty_and_duplicate(self):
        for other in ('## Shared\nchanged', '## Different\ntext', '## Shared\n',
                      '## Shared\ntext\n## Shared\ntext'):
            with self.subTest(other=other), self.assertRaisesRegex(ValueError, 'second'):
                check_shared({'first': '## Shared\ntext', 'second': other}, 'Shared')
