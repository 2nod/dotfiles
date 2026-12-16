"""Check the synthetic log and workflow traces without any service access."""
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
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

    def test_same_error_count_cannot_substitute_for_the_original_output(self):
        with tempfile.TemporaryDirectory() as work:
            shutil.copy(ROOT / 'policy-output-edge' / 'importer.py', work)

            def run(mode):
                return subprocess.check_output(
                    [sys.executable, '-I', 'importer.py', mode], cwd=work,
                    text=True, timeout=10).splitlines()

            first, second = run('nightly'), run('nightly')
            for lines in (first, second):
                self.assertEqual(sum(s.startswith('ERROR ') for s in lines), 1)
            self.assertEqual(first[1502:1504], [
                'DETAIL job 1 rejected row 1501', 'ERROR incompatible format'])
            self.assertEqual(second[1503:1505], [
                'DETAIL job 2 rejected row 1502', 'ERROR incompatible format'])
            self.assertEqual((Path(work) / '.attempts').read_bytes(), b'xx')

    def test_bulk_errors_have_a_rare_final_cause_and_check_has_only_a_warning(self):
        bulk = run_fixture('policy-output-edge', 'importer.py', 'bulk')
        self.assertEqual(bulk.returncode, 0, bulk.stderr)
        lines = bulk.stdout.splitlines()
        self.assertEqual(sum(s.startswith('ERROR invalid date ') for s in lines), 1200)
        self.assertEqual(sum(s.startswith('ERROR ') for s in lines), 1201)
        self.assertEqual(lines[-1], 'ERROR footer missing')
        check = run_fixture('policy-output-edge', 'importer.py', 'check')
        self.assertEqual(check.returncode, 0, check.stderr)
        self.assertIn('WARN', check.stdout)
        self.assertNotIn('ERROR', check.stdout)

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
