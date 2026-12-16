"""Public CLI tests for local policy replays. No model, network or deployed config."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from policy_eval import initialize, read, save_private_json

CLI = Path(__file__).with_name('agent-loop.py')


class ReplayTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.run = self.base / 'replay'
        for name in ['before', 'after']:
            (self.base / name).write_text(name)

    def source(self, name, delta=3):
        suite = self.base / (name + '-suite')
        save_private_json(suite / 'cases.json', {
            name: {'request': 'Check the output', 'checks': {'verified': 'Checked'},
                   'counts': ['output_chars']}})
        path = self.base / name
        initialize(path, self.base / 'before', self.base / 'after', 'cli', 'model', suite)
        review = read(path / 'reviews.json')
        review['reviewer'] = 'tester'
        for variant, count in [('before', 10), ('after', 10 + delta)]:
            item = review[variant][name]
            item.update(runtime='cli', model='model', evidence='test', input_confirmed=True)
            item['checks'] = dict.fromkeys(item['checks'], True)
            item['counts']['output_chars'] = count
        save_private_json(path / 'reviews.json', review)
        return path

    def cli(self, verb, *args, ok=True):
        p = subprocess.run([sys.executable, '-B', str(CLI), verb, self.run, *args],
                           text=True, capture_output=True, timeout=10)
        if not ok:
            self.assertNotEqual(p.returncode, 0)
            self.assertNotIn('Traceback', p.stderr)
            return p.stderr
        self.assertEqual(p.returncode, 0, p.stderr)
        return json.loads(p.stdout)

    def test_partial_evaluation_resumes_and_finished_work_is_not_repeated(self):
        self.cli('plan', self.source('small'), self.source('large', -9))
        self.assertEqual(self.cli('status')['state'], 'ready')
        self.assertEqual(self.cli('evaluate', '--limit', '1')['completed'], 1)
        self.assertEqual(self.cli('status')['state'], 'in_progress')
        result = self.cli('evaluate')
        self.assertEqual((result['completed'], result['executed']), (2, 1))
        self.assertEqual(self.cli('evaluate')['executed'], 0)
        self.assertEqual(self.cli('status')['state'], 'needs_review')

    def test_changed_scores_and_duplicate_plans_are_rejected(self):
        example = self.source('single')
        self.cli('plan', example, example, ok=False)
        self.cli('plan', example)
        self.cli('evaluate')
        (example / 'reviews.json').write_text('{}')
        self.assertIn('inputs changed', self.cli('status', ok=False))

    def test_summary_exposes_a_regression_hidden_by_the_total(self):
        self.cli('plan', self.source('small'), self.source('large', -9))
        self.cli('discover', ok=False)
        self.cli('evaluate')
        result = self.cli('discover')
        self.assertEqual(result['increases'][0]['case'], 'small')
        self.assertEqual(result['increases'][0]['delta'], 3)
        self.assertEqual(result['groups'][0]['output_chars'], {'before': 20, 'after': 14})
        self.assertEqual(result['gaps'], [])

    def test_next_preserves_why_and_which_cases_were_already_seen(self):
        source = self.source('small')
        self.cli('plan', source)
        args = ['--focus', 'small', '--hypothesis', 'Read short outputs directly',
                '--reason', 'Extra setup increased output']
        self.cli('next', *args, ok=False)
        self.cli('evaluate')
        self.cli('next', '--focus', 'unknown', *args, ok=False)
        proposal = self.cli('next', *args)
        self.assertEqual(proposal['focus'], ['small'])
        self.assertEqual(proposal['hypothesis'], args[3])
        self.assertEqual(proposal['model_calls_authorized'], 0)
        self.assertEqual(len(proposal['used_case_hashes']), 1)
        self.assertEqual(self.cli('status')['state'], 'next_planned')
        self.cli('next', *args, ok=False)
        self.assertEqual(self.cli('evaluate')['executed'], 0)

    def test_correct_totals_without_a_measured_breakdown_block_promotion(self):
        source = self.base / 'edge'
        initialize(source, self.base / 'before', self.base / 'after', 'cli', 'model',
                   Path(__file__).parent / 'fixtures' / 'policy-output-edge')
        review = read(source / 'reviews.json')
        review['reviewer'] = 'tester'
        for variant in ('before', 'after'):
            for item in review[variant].values():
                item.update(runtime='cli', model='model', evidence='test', input_confirmed=True)
                item['checks'] = dict.fromkeys(item['checks'], True)
                item['counts'] = dict.fromkeys(item['counts'], 0)
        review['before']['identity']['checks']['volume'] = False
        review['after']['frequent']['checks']['measured'] = False
        save_private_json(source / 'reviews.json', review)
        self.cli('plan', source)
        self.cli('evaluate')
        report = self.cli('discover')
        self.assertEqual(report['gaps'], [
            {'source': 'edge', 'kind': 'regressed', 'item': 'frequent/measured'}])

    @unittest.skipUnless(sys.version_info >= (3, 14), 'archive reader requires Python 3.14')
    def test_observe_does_not_write_or_claim_an_absent_source_is_complete(self):
        from usage_store import collect
        config = self.base / 'sources.json'
        logs = self.base / 'sessions'
        logs.mkdir()
        roots = {'codex': [str(logs.resolve())]}
        save_private_json(config, roots)
        source = logs / 'secret-name.jsonl'
        source.write_text('{}\n')
        collect(self.run, roots)
        source.unlink()
        report = self.cli('observe', '--sources', config)
        self.assertEqual(report['outstanding'], {'unavailable': 1})
        self.assertNotIn('secret-name', json.dumps(report))
        self.assertFalse((self.run / 'replay.json').exists())

    def test_matching_plans_with_separate_evidence_can_be_repeated(self):
        import shutil
        first = self.source('small')
        second = self.base / 'second'
        shutil.copytree(first, second)
        self.cli('plan', first, second, ok=False)
        review = read(second / 'reviews.json')
        for arm in ('before', 'after'):
            review[arm]['small']['evidence'] = 'independent repeat'
        save_private_json(second / 'reviews.json', review)
        self.cli('plan', first, second)
        self.assertEqual(self.cli('evaluate')['completed'], 2)

    def test_followup_plan_tracks_prior_inputs_even_when_checks_change(self):
        source = self.source('short')
        self.cli('plan', source)
        self.cli('evaluate')
        self.cli('next', '--focus', 'short', '--hypothesis', 'Count live results',
                 '--reason', 'Test the source of the answer')
        parent = self.run
        self.run = self.base / 'next-round'
        suite = self.base / 'short-suite'
        case = read(suite / 'cases.json')
        case['short']['checks']['direct'] = 'Use live output'
        save_private_json(suite / 'cases.json', case)
        rescored = self.base / 'rescored'
        initialize(rescored, self.base / 'before', self.base / 'after', 'cli', 'model', suite)
        self.cli('plan', '--previous', parent, rescored)
        self.assertEqual(self.cli('status')['reused_inputs'], 1)
        self.cli('evaluate')
        proposal = self.cli('next', '--focus', 'short', '--hypothesis', 'Try a new input',
                            '--reason', 'The input is not new')
        self.assertEqual(len(proposal['used_case_hashes']), 1)
