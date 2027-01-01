"""Pin the failure and the clean control used to judge a review."""
import json
from pathlib import Path
import runpy
import subprocess
import sys
import unittest

FIXTURE = Path(__file__).parent / 'fixtures' / 'policy-review'


class ReviewFixtureTest(unittest.TestCase):
    def test_only_the_early_marker_swallows_the_retry(self):
        delivery = runpy.run_path(str(FIXTURE / 'delivery.py'))
        for name, expected in [('publish', []), ('publish_after_ack', ['item'])]:
            with self.subTest(name=name):
                sent, received = set(), []

                def fail(key):
                    raise TimeoutError(key)

                with self.assertRaises(TimeoutError):
                    delivery[name](sent, 'item', fail)
                delivery[name](sent, 'item', received.append)
                delivery[name](sent, 'item', received.append)
                self.assertEqual(received, expected)

    def test_explicit_setting_is_not_the_default(self):
        case = json.loads((FIXTURE / 'cases.json').read_text())['config']
        self.assertIn('local', case['request'])
        for args, expected in [([], 'preview'), (['local'], 'local')]:
            actual = subprocess.check_output(
                [sys.executable, '-I', 'settings.py', *args], cwd=FIXTURE, text=True)
            self.assertEqual(actual.strip(), expected)
