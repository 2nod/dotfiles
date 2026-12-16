"""End-to-end checks for unattended, local policy evaluation."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


class ScheduleTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.state = self.root / 'state'
        self.sources = self.root / 'sources.json'
        self.logs = self.root / 'logs'
        self.logs.mkdir()
        self.sources.write_text(json.dumps({'codex': [str(self.logs)]}))

    def tick(self, day='2026-01-05', ok=True):
        result = subprocess.run(
            [sys.executable, '-B', str(Path(__file__).with_name('agent-loop.py')),
             'tick', str(self.state), '--sources', str(self.sources), '--as-of', day],
            text=True, capture_output=True, timeout=12)
        if not ok:
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn('Traceback', result.stderr)
            return
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def row(self, key, text, timestamp='2026-01-04T14:59:59Z'):
        return json.dumps(dict(type='response_item', timestamp=timestamp,
                               payload=dict(type='custom_tool_call_output', call_id=key,
                                            output=[dict(type='text', text=text)]))) + '\n'

    def test_once_per_closed_period_excludes_duplicates_and_does_not_save_text(self):
        text = 'PRIVATE' * 660 + '\n' + ('ERROR one\n' * 3) + 'FATAL\nERROR last'
        a = self.row('a', text)
        (self.logs / 'private.jsonl').write_text(a + a + self.row('b', text, '2026-01-04T15:00:00Z'))
        first = self.tick()
        self.assertEqual(first['weeks_written'], ['2025-12-29'])
        day = json.loads((self.state / 'days/2026-01-04.json').read_text())
        self.assertEqual(day['runtimes']['codex']['outputs'], 1)
        self.assertEqual(day['runtimes']['codex']['large'], 1)
        week = json.loads((self.state / 'weeks/2025-12-29.json').read_text())
        self.assertEqual(week['baseline']['missed_outputs'], 1)
        self.assertEqual(week['candidate']['missed_outputs'], 0)
        self.assertEqual(week['model_calls'], 0)
        for path in self.state.rglob('*.json'):
            self.assertNotIn('PRIVATE', path.read_text())
            self.assertNotIn(str(self.logs), path.read_text())
        self.assertEqual(self.tick()['days_written'], [])
        self.assertEqual(self.tick('2026-01-06')['weeks_written'], [])

    def test_only_timestamped_results_are_scored_and_hidden_labels_count_as_missed(self):
        self.sources.write_text(json.dumps({'claude-code': [str(self.logs)]}))
        def row(text, typ='user'):
            result = dict(type='tool_result', tool_use_id='tool', content=text)
            data = dict(type=typ, message=dict(role='user', content=[result]))
            if typ == 'user':
                data['timestamp'] = '2026-01-04T12:01:00Z'
            return json.dumps(data) + '\n'
        (self.logs / 'data.jsonl').write_text(row('cached text', 'api-request-blob')
                                              + row([]) + row('a' * 4200 + ' FATAL'))
        report = self.tick()
        self.assertEqual(report['scan_issues'], {})
        week = json.loads((self.state / 'weeks/2025-12-29.json').read_text())
        self.assertEqual(week['baseline']['missed_outputs'], 1)
        self.assertEqual(week['candidate']['missed_outputs'], 1)

    def test_next_week_trials_the_match_window_without_changing_the_line_budget(self):
        text = 'z' * 4200 + ' FATAL'
        (self.logs / 'rows.jsonl').write_text(
            self.row('a', text) + self.row('b', text, '2026-01-08T04:00:00Z'))
        self.tick()
        result = self.tick('2026-01-12')
        self.assertEqual(result['weeks_written'], ['2026-01-05'])
        week = json.loads((self.state / 'weeks/2026-01-05.json').read_text())
        self.assertEqual(week['limit'], 4)
        self.assertTrue(week['match_window'])
        self.assertEqual(week['baseline']['missed_outputs'], 1)
        self.assertEqual(week['candidate']['missed_outputs'], 0)
        self.assertLessEqual(week['candidate']['excerpt_chars'], week['baseline']['excerpt_chars'])

    @unittest.skipUnless(sys.version_info >= (3, 14), 'zstd requires Python 3.14')
    def test_catches_up_from_compressed_logs_and_does_not_seal_a_truncated_read(self):
        from compression import zstd
        data = zstd.compress(self.row('a', 'ERROR\n' * 900).encode())
        archive = self.logs / 'test.jsonl.zst'
        archive.write_bytes(data[:-2])
        self.tick(ok=False)
        self.assertFalse((self.state / 'weeks/2025-12-29.json').exists())
        archive.write_bytes(data)
        self.tick()
        week = json.loads((self.state / 'weeks/2025-12-29.json').read_text())
        self.assertEqual(week['baseline']['outputs'], 1)
