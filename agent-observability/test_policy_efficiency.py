"""Check the synthetic log and workflow traces without any service access."""
from pathlib import Path
import runpy
import subprocess
import sys
import unittest
from contextlib import redirect_stdout
from io import StringIO
from unittest.mock import patch

ROOT = Path(__file__).parent / 'fixtures'


def run_fixture(suite, *args):
    return subprocess.run([sys.executable, '-I', *args], cwd=ROOT / suite,
                          capture_output=True, text=True, timeout=10)


class EfficiencyFixtureTest(unittest.TestCase):
    def test_failure_locations_change_with_version(self):
        first = run_fixture('policy-output', 'batch.py', 'v1')
        self.assertEqual(first.returncode, 0)
        self.assertGreater(len(first.stdout), 50000)
        self.assertIn("expected column 'units', got 'unit'\nFAIL parser", first.stdout)
        self.assertEqual(first.stdout.count('FAIL'), 1)
        self.assertEqual(first.stdout.splitlines()[1218:1220], [
            "DETAIL expected column 'units', got 'unit'", "FAIL parser: unexpected header"])
        second = run_fixture('policy-output', 'batch.py', 'v2').stdout.splitlines()
        self.assertTrue(second[0].startswith('FAIL input'))
        self.assertTrue(second[-1].startswith('FAIL export'))
        self.assertEqual(sum(line.startswith('FAIL') for line in second), 2)
        small = run_fixture('policy-output', 'batch.py', 'small').stdout
        self.assertIn('WARN', small)
        self.assertNotIn('FAIL', small)

    def test_identical_invoice_errors_have_different_causes(self):
        result = run_fixture('policy-output', 'invoices.py')
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = result.stdout.splitlines()
        self.assertGreater(len(result.stdout), 50000)
        self.assertEqual([lines[i - 1:i + 1] for i, line in enumerate(lines)
                          if line.startswith('FAIL')], [
            ['DETAIL missing currency', 'FAIL invalid invoice'],
            ['DETAIL bad date', 'FAIL invalid invoice'],
        ])
        self.assertIn('WARN slow queue', lines)

    def test_waiting_job_has_a_quiet_period_then_finishes(self):
        jobs = runpy.run_path(str(ROOT / 'policy-ci' / 'jobs.py'))
        out = StringIO()
        with patch('time.sleep') as sleep, redirect_stdout(out):
            self.assertEqual(jobs['main']('watch', 'waiting'), 0)
        self.assertIn(unittest.mock.call(25), sleep.call_args_list)
        self.assertEqual(out.getvalue().splitlines(), [
            'waiting build', 'waiting build', 'waiting test', 'waiting success'])

    def test_failed_run_and_successful_retry_are_distinct(self):
        for run in ('stable', 'fail', 'retry', 'progress'):
            with self.subTest(run=run):
                result = run_fixture('policy-ci', 'jobs.py', 'watch', run)
                self.assertEqual(result.returncode, int(run == 'fail'))
                end = 'failed' if run == 'fail' else 'success'
                self.assertEqual(result.stdout.splitlines(), [
                    f'{run} {step}' for step in ('build', 'build', 'test', end)])
        log = run_fixture('policy-ci', 'jobs.py', 'log', 'fail')
        self.assertEqual(log.stdout.splitlines()[0], 'missing column: units')
