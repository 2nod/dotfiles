"""Exercise archive audits against a real disposable collection database."""
import json
from pathlib import Path
import tempfile
import unittest

from test_usage_collection import codex_start, codex_end, command
from usage_store import collect

try:
    from compression import zstd
except ImportError:
    zstd = None


@unittest.skipUnless(zstd, 'archive audit uses Python 3.14')
class ArchiveEvidenceTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve() / 'db'
        logs = Path(temp.name).resolve() / 'logs'
        logs.mkdir()
        self.roots = {'codex': [str(logs)]}
        self.source = logs / 'run.jsonl'
        self.archive = logs / 'run.jsonl.zst'
        padding = {'type': 'padding', 'text': 'x' * 5000}
        events = [*codex_start(), padding, command('c', 'ls'), padding, codex_end()]
        self.data = b''.join((json.dumps(e) + '\n').encode() for e in events)
        self.source.write_bytes(self.data)
        collect(self.root, self.roots)
        self.source.unlink()

    def audit(self):
        from archive_evidence import inspect_archives
        return inspect_archives(self.root, self.roots)

    def test_unchanged_checkpoints_cannot_mask_changed_evidence(self):
        self.archive.write_bytes(zstd.compress(self.data))
        result = self.audit()
        self.assertEqual(result['archives'], {'matched': 1})
        self.assertGreater(result['verified_lines'], 0)
        changed = self.data.replace(b'"ls"', b'"ps"')
        self.assertNotEqual(self.data, changed)
        self.archive.write_bytes(zstd.compress(changed))
        self.assertEqual(self.audit()['archives'], {'mismatch': 1})
        self.assertFalse(self.source.exists())

    def test_missing_truncated_and_appended_sources_stay_unverified(self):
        self.assertEqual(self.audit()['archives'], {'unavailable': 1})
        self.archive.write_bytes(zstd.compress(self.data)[:-4])
        self.assertEqual(self.audit()['archives'], {'unreadable': 1})
        self.archive.write_bytes(zstd.compress(self.data + b'{}\n'))
        self.assertEqual(self.audit()['archives'], {'extra_data': 1})
        self.source.write_bytes(self.data)
        self.assertEqual(self.audit()['archives'], {})

    def test_reviewed_absence_does_not_count_as_outstanding(self):
        from usage_store import archive_missing_sources, connect, source_version
        from contextlib import closing
        with closing(connect(self.root, readonly=True)) as db:
            version = source_version(db.execute('SELECT * FROM files').fetchone())
        archive_missing_sources(self.root, {str(self.source): version}, reason='fixture')
        self.archive.write_bytes(zstd.compress(self.data))
        self.assertEqual(self.audit()['outstanding'], {})
        self.assertEqual(self.audit()['archives'], {'matched': 1})

    def test_unindexed_archives_are_not_silently_excluded(self):
        self.archive.write_bytes(zstd.compress(self.data))
        self.archive.with_name('unseen.jsonl.zst').write_bytes(zstd.compress(self.data))
        self.archive.with_name('alias.jsonl.zst').symlink_to(self.archive)
        self.assertEqual(self.audit()['unindexed'], 1)

    def test_an_append_cannot_mask_an_altered_checkpoint(self):
        changed = self.data.replace(b'"padding"', b'"changed"')
        self.archive.write_bytes(zstd.compress(changed + b'{}\n'))
        self.assertEqual(self.audit()['archives'], {'mismatch': 1})
