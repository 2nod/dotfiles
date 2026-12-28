"""Synthetic checks for deterministic skill maintenance helpers."""
from importlib.machinery import SourceFileLoader
import importlib.util
from pathlib import Path
import shutil
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1] / '.agents/bin'


def load(name, relative):
    path = ROOT / relative
    loader = SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


inv = load('inventory_helper', 'check-skill-inventory')


class SkillHelpersTest(unittest.TestCase):
    def test_external_skills_can_be_absent_or_differ_without_hiding_other_changes(self):
        expected = {'app': 'pinned', 'shared': 'current'}
        for actual in ({'shared': 'old'}, {'shared': 'old', 'app': 'bundled'}):
            self.assertEqual(inv.compare(expected, actual, ['app']),
                             {'missing': [], 'extra': [], 'changed': ['shared']})
        self.assertEqual(inv.compare(expected, {})['missing'], ['app', 'shared'])

    def test_inventory_detects_equal_count_replacement_and_stale_reference(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / 'source/category/demo'
            source.mkdir(parents=True)
            (source / 'SKILL.md').write_text('name: demo')
            (source / 'reference.md').write_text('current')
            target = root / 'target/demo'
            shutil.copytree(source, target)
            expected = inv.inventory([root / 'source'])
            self.assertFalse(any(inv.compare(expected, inv.inventory([root / 'target'])).values()))
            (target / 'reference.md').write_text('stale')
            self.assertEqual(inv.compare(expected, inv.inventory([root / 'target']))['changed'], ['demo'])
            target.rename(root / 'target/other')
            diff = inv.compare(expected, inv.inventory([root / 'target']))
            self.assertEqual(diff['missing'], ['demo'])
            self.assertEqual(diff['extra'], ['other'])

    def test_inventory_supports_deployed_symlinks_and_rejects_cycles(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / 'source/demo'
            source.mkdir(parents=True)
            (source / 'SKILL.md').write_text('name: demo')
            target = root / 'target'
            target.mkdir()
            (target / 'demo').symlink_to(source, target_is_directory=True)
            self.assertEqual(inv.inventory([root / 'source']), inv.inventory([target]))
            (source / 'cycle').symlink_to(source, target_is_directory=True)
            with self.assertRaises(ValueError):
                inv.inventory([target])
        with self.assertRaises(ValueError):
            inv.inventory([root / 'missing'])


if __name__ == '__main__':
    unittest.main()
