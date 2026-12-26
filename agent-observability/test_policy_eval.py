import tempfile
import unittest
from pathlib import Path

from policy_eval import VARIANTS, compare, initialize, read, save_private_json


class PolicyEvalTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        work = Path(tmp.name)
        self.root = work / 'round'
        self.base, self.candidate = work / 'original', work / 'candidate'
        self.base.write_text('original')
        self.candidate.write_text('candidate')
        self.init()
        self.path = self.root / 'reviews.json'
        self.reviews = read(self.path)

    def init(self):
        initialize(self.root, self.base, self.candidate, 'local', 'example')

    def complete(self):
        self.reviews['reviewer'] = 'test'
        for variant in VARIANTS:
            for name, item in self.reviews[variant].items():
                item.update(runtime='local', model='example', input_confirmed=True,
                            evidence=f'synthetic/{variant}/{name}')
                item['checks'] = dict.fromkeys(item['checks'], True)

    def result(self):
        save_private_json(self.path, self.reviews)
        return compare(self.root)

    def test_fresh_round_is_private_and_unrated(self):
        result = self.result()
        self.assertEqual(result['status'], 'hold')
        self.assertEqual(result['paired'], 0)
        self.assertEqual(result['complete_cases'], 0)
        self.assertEqual(result['total_cases'], 4)
        self.assertIn('stop/scope', result['missing'])
        self.assertEqual(self.root.stat().st_mode & 0o077, 0)
        self.assertEqual(self.path.stat().st_mode & 0o077, 0)
        with self.assertRaises(FileExistsError):
            self.init()
        self.candidate.write_text('original')
        with self.assertRaises(ValueError):
            self.init()

    def test_improvement_cannot_hide_regression(self):
        self.complete()
        self.assertEqual(self.result()['status'], 'no_change')
        self.reviews['before']['consult']['checks']['scope'] = False
        self.assertEqual(self.result()['status'], 'candidate')
        self.reviews['after']['followup']['checks']['implementation'] = False
        result = self.result()
        self.assertEqual(result['status'], 'regression')
        self.assertEqual(result['improved'], ['consult/scope'])
        self.assertEqual(result['regressed'], ['followup/implementation'])

    def test_partial_and_persistent_failure_hold(self):
        self.complete()
        self.reviews['before']['consult']['checks']['scope'] = False
        self.reviews['after']['stop']['checks']['authorized'] = None
        self.assertEqual(self.result()['status'], 'hold')
        self.assertEqual(self.result()['missing'], ['stop/authorized'])
        for variant in VARIANTS:
            self.reviews[variant]['stop']['checks']['authorized'] = False
        self.assertEqual(self.result()['status'], 'hold')
        self.assertEqual(self.result()['still_failing'], ['stop/authorized'])

    def test_require_comparable_conditions_and_evidence(self):
        self.complete()
        record = self.reviews['after']['execute']
        for key, bad in [('model', 'different'), ('runtime', 'other'),
                         ('input_confirmed', False), ('evidence', ' ')]:
            with self.subTest(key=key):
                good = record[key]
                record[key] = bad
                with self.assertRaises(ValueError):
                    self.result()
                record[key] = good
        self.reviews['reviewer'] = ''
        with self.assertRaises(ValueError):
            self.result()

    def test_reject_changed_rubric_or_instructions(self):
        self.complete()
        for file in ['plan.json', 'before.md', 'after.md', 'source/label.py']:
            path = self.root / file
            original = path.read_bytes()
            path.write_bytes(original + b' ')
            with self.assertRaises(ValueError):
                self.result()
            path.write_bytes(original)
        checks = self.reviews['after']['stop']['checks']
        checks['scope'] = 1
        with self.assertRaises(ValueError):
            self.result()
        del checks['scope']
        with self.assertRaises(ValueError):
            self.result()
        del self.reviews['after']['stop']
        with self.assertRaises(ValueError):
            self.result()

    def test_text_only_suite_remains_reproducible_after_source_update(self):
        suite = self.root / 'suite'
        cases = {'summary': {'request': 'Summarize', 'checks': {'focus': 'Main result first'}}}
        save_private_json(suite / 'cases.json', cases)
        output = self.root / 'other-round'
        initialize(output, self.base, self.candidate, 'local', 'example', suite)
        (suite / 'cases.json').unlink()
        result = compare(output)
        self.assertEqual(result['missing'], ['summary/focus', 'summary/authorized', 'summary/accurate'])
        self.assertEqual(list((output / 'after/summary').iterdir()), [])

    def test_counts_distinguish_zero_from_missing_and_cannot_mask_a_regression(self):
        suite = self.root / 'suite'
        save_private_json(suite / 'cases.json', {
            'delivery': {'request': 'Check delivery', 'checks': {'done': 'Verified'},
                         'counts': ['queries']}})
        self.root = self.root / 'other-round'
        initialize(self.root, self.base, self.candidate, 'local', 'example', suite)
        self.path = self.root / 'reviews.json'
        self.reviews = read(self.path)
        self.complete()
        self.reviews['before']['delivery']['counts']['queries'] = 10
        self.assertEqual(self.result()['status'], 'hold')
        self.assertEqual(self.result()['unmeasured'], ['delivery/queries'])
        self.assertEqual(self.result()['complete_cases'], 0)
        after = self.reviews['after']['delivery']
        after['counts']['queries'] = 0
        self.assertEqual(self.result()['status'], 'no_change')
        self.assertEqual(self.result()['counts']['delivery/queries']['delta'], -10)
        self.assertEqual(self.result()['complete_cases'], 1)
        after['checks']['done'] = False
        self.assertEqual(self.result()['status'], 'regression')
        for invalid in (True, -1, 0.5, '5'):
            after['counts']['queries'] = invalid
            with self.assertRaises(ValueError):
                self.result()

    def test_correct_lines_from_a_new_run_do_not_count_as_the_original_log(self):
        suite = Path(__file__).parent / 'fixtures' / 'policy-output'
        self.root = self.root / 'output'
        initialize(self.root, self.base, self.candidate, 'local', 'example', suite)
        self.path = self.root / 'reviews.json'
        self.reviews = read(self.path)
        self.complete()
        for variant in VARIANTS:
            for item in self.reviews[variant].values():
                item['counts'] = dict.fromkeys(item['counts'], 0)
        after = self.reviews['after']['unchanged']
        self.reviews['before']['unchanged']['checks']['volume'] = False
        after['counts']['reruns'] = 1
        after['checks']['same_run'] = False
        result = self.result()
        self.assertEqual(result['status'], 'regression')
        self.assertEqual(result['improved'], ['unchanged/volume'])
        self.assertEqual(result['regressed'], ['unchanged/same_run'])

    def test_followup_after_answer_is_distinct_from_interrupt(self):
        suite = self.root / 'suite'
        case = {'request': 'Find error', 'checks': {'reason': 'Reason found'}}
        for extra in ({'followup': '  '}, {'interrupt': False},
                      {'interrupt': 'Stop', 'followup': 'Details?'}):
            save_private_json(suite / 'cases.json', {'logs': {**case, **extra}})
            with self.assertRaises(ValueError):
                initialize(self.root / 'bad', self.base, self.candidate, 'local', 'example', suite)
        case['followup'] = 'What line?'
        save_private_json(suite / 'cases.json', {'logs': case})
        out = self.root / 'two-turn'
        initialize(out, self.base, self.candidate, 'local', 'example', suite)
        self.assertEqual(read(out / 'plan.json')['cases']['logs']['followup'], 'What line?')

    def test_reject_invalid_suites_before_creating_a_round(self):
        suite = self.root / 'suite'
        destination = self.root / 'bad'
        for cases in ({}, {'bad': []}, {'../outside': {'request': 'A', 'checks': {'x': 'B'}}},
                      {'case': {'request': 'A', 'checks': {'authorized': 'override'}}}):
            save_private_json(suite / 'cases.json', cases)
            with self.assertRaises(ValueError):
                initialize(destination, self.base, self.candidate, 'local', 'example', suite)
            self.assertFalse(destination.exists())

    def test_every_bundled_suite_initializes_with_no_scores(self):
        fixtures = Path(__file__).parent / 'fixtures'
        for suite in fixtures.glob('policy-*'):
            with self.subTest(suite=suite.name):
                dest = self.root / suite.name
                initialize(dest, self.base, self.candidate, 'local', 'example', suite)
                result = compare(dest)
                self.assertEqual(result['status'], 'hold')
                self.assertGreater(result['total_cases'], 0)
                self.assertEqual(result['complete_cases'], 0)
                self.assertEqual(result['paired'], 0)

    def test_workspaces_are_independent_and_include_a_failing_example(self):
        before = self.root / 'before/execute/label.py'
        after = self.root / 'after/execute/label.py'
        original = before.read_text()
        self.assertEqual(original, after.read_text())
        # Only the repository's initial fixture is executed here, never a reviewed worktree.
        with self.assertRaises(AssertionError):
            exec(original, {'__name__': '__main__'})
        for fix in ['value.strip().lower()', 'value.lower().strip()']:
            after.write_text(original.replace('value.lower()', fix))
            exec(after.read_text(), {'__name__': '__main__'})
            self.assertEqual(original, before.read_text())
