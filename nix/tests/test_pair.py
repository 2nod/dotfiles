import unittest
import importlib.util
from pathlib import Path


class PairTest(unittest.TestCase):
    def test_gates(self):
        path = Path(__file__).with_name('pair.py')
        self.assertTrue(path.exists(), 'missing local CI gate')
        spec = importlib.util.spec_from_file_location('pair', path)
        assert spec and spec.loader
        p = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(p)
        a, b = 'a' * 40, 'b' * 40
        p.check_refs(a, b, a, b, 'feat/example')
        p.check_refs(a, b, a, b, 'Fix/example')
        for refs in [(a, b, b, b, 'feat/example'), (a, b, a, a, 'feat/example'),
                     (a, b, a, b, 'refs/pull/1/head'), ('HEAD', b, 'HEAD', b, 'fix/x')]:
            with self.assertRaises(ValueError):
                p.check_refs(*refs)
        rows = {k: dict(digest='d', checks=list(v), total=165, skipped=16,
                        success=True, suite='s') for k, v in p.EXPECT.items()}
        p.validate(rows, 'd')
        with self.assertRaises(ValueError):
            p.validate({'Linux': rows['Linux']}, 'd')
        for key, value in [('checks', []), ('digest', 'other'), ('success', False),
                           ('total', 0), ('total', 166), ('skipped', 18), ('suite', 'other')]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                p.validate(dict(rows, Darwin=dict(rows['Darwin'], **{key: value})), 'd')


if __name__ == '__main__':
    unittest.main()
