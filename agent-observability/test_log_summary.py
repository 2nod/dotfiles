"""Exercise the streaming log filter with synthetic stdin only."""
from pathlib import Path
import subprocess
import sys
import unittest

SCRIPT = Path(__file__).with_name('log-summary.py')


def summarize(text, pattern='^ERROR '):
    return subprocess.run([sys.executable, '-I', str(SCRIPT), pattern], input=text,
                          text=True, capture_output=True, timeout=10)


class LogSummaryTest(unittest.TestCase):
    def test_counts_matching_lines_and_shows_original_numbered_context(self):
        log = 'WARN ERROR ignored\n  detail  \nERROR bad ERROR name\nINFO next\nINFO done'
        result = summarize(log)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines(), [
            'lines=5 matched=1 sampled=1',
            '2:   detail  ', '3: ERROR bad ERROR name', '4: INFO next'])

    def test_overlapping_windows_and_both_ends_are_printed_once(self):
        log = 'ERROR start\nERROR more\n\nERROR end'
        self.assertEqual(summarize(log).stdout.splitlines(), [
            'lines=4 matched=3 sampled=3',
            '1: ERROR start', '2: ERROR more', '3: ', '4: ERROR end'])

    def test_counts_all_types_even_when_only_first_and_last_examples_fit(self):
        log = ''.join(f'ERROR value {i}\nINFO following\n' for i in range(1200))
        result = summarize(log + 'ERROR footer\n', '^ERROR (\\w+)')
        lines = result.stdout.splitlines()
        self.assertEqual(lines[:3], ['lines=2401 matched=1201 sampled=4',
                                     "group 'value'=1200", "group 'footer'=1"])
        self.assertIn('5: ERROR value 2', lines)
        self.assertNotIn('7: ERROR value 3', lines)
        self.assertEqual(lines[-2:], ['2400: INFO following', '2401: ERROR footer'])
        self.assertLessEqual(len(lines), 15)

    def test_bounded_groups_still_count_late_matches_and_show_truncation(self):
        log = ''.join(f'ERROR {i}\n' for i in range(10)) + 'ERROR 0 ' + 'x' * 5000
        out = summarize(log, '^ERROR (\\d+)').stdout
        self.assertIn("group '0'=2", out)
        self.assertIn('other matches=2', out)
        self.assertEqual(out.count('group '), 8)
        self.assertIn('[truncated]', out)
        self.assertNotIn('x' * 401, out)

    def test_long_labels_are_not_reported_as_identical_group_names(self):
        label = 'a' * 120
        log = f'ERROR {label}1\nERROR {label}2\n'
        result = summarize(log, '^ERROR (.+)')
        self.assertIn('other matches=2', result.stdout)
        self.assertNotIn('group ', result.stdout)

    def test_empty_and_no_match_inputs_are_distinct_from_a_bad_expression(self):
        for text, count in [('', 0), ('WARN only\n', 1)]:
            result = summarize(text)
            self.assertEqual(result.returncode, 0)
            self.assertEqual(result.stdout, f'lines={count} matched=0 sampled=0\n')
        bad = summarize('ERROR test', '[')
        self.assertNotEqual(bad.returncode, 0)
        self.assertEqual(bad.stdout, '')
        self.assertNotIn('Traceback', bad.stderr)
