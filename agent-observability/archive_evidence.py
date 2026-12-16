"""Read-only audit of Codex checkpoints and reference lines in sibling .jsonl.zst files."""
from collections import Counter
from contextlib import closing
import hashlib
import json
from pathlib import Path

from usage_store import MAX_LINE, PARSER_VERSIONS, connect, source_version, verified_relocation


def inspect_one(db, row, archive, zstd):
    if (not row['active'] or row['generation'] != row['active'] or row['error'] not in (None, 'FileNotFoundError')
            or row['pending'] or row['cursor'] != row['size']
            or row['parser'] != PARSER_VERSIONS['codex']):
        return 'incomplete', 0
    expected = {}
    for record in db.execute('SELECT refs FROM observations WHERE path=? AND generation=?',
                             (row['path'], row['active'])):
        for ref in json.loads(record['refs']):
            line, digest = ref['line'], ref['sha256']
            if ref['path'] != row['path'] or expected.setdefault(line, digest) != digest:
                return 'mismatch', 0
    stat = archive.stat()
    size = lines = 0
    head = tail = b''
    references = len(expected)
    with zstd.open(archive, 'rb') as stream:
        while size < row['cursor']:
            chunk = stream.readline(min(MAX_LINE + 1, row['cursor'] - size))
            if not chunk:
                return 'mismatch', 0
            lines += 1
            if lines in expected:
                value = hashlib.sha256(chunk.rstrip(b'\r\n')).hexdigest()
                if len(chunk) > MAX_LINE or expected.pop(lines) != value:
                    return 'mismatch', 0
            while chunk:
                size += len(chunk)
                if len(head) < 4096:
                    head += chunk[:4096 - len(head)]
                tail = (tail + chunk[-256:])[-256:]
                if chunk.endswith(b'\n'):
                    break
                chunk = stream.readline(min(MAX_LINE + 1, row['cursor'] - size))
            if not chunk:
                return 'mismatch', 0
        extra = stream.read(1)
    current = archive.stat()
    if (current.st_ino != stat.st_ino or current.st_mtime_ns != stat.st_mtime_ns
            or current.st_size != stat.st_size or Path(row['path']).exists()):
        return 'changed', 0
    if (expected or lines != row['line'] or size != row['cursor']
            or hashlib.sha256(head).hexdigest() != row['head']
            or hashlib.sha256(tail).hexdigest() != row['boundary']):
        return 'mismatch', 0
    if extra:
        return 'extra_data', 0
    return ('matched' if references else 'no_references'), references


def inspect_archives(root, roots):
    from compression import zstd

    totals = Counter()
    outstanding = Counter()
    previous_errors = Counter()
    lines = 0
    directories = [Path(d).resolve() for d in roots.get('codex', [])]
    with closing(connect(Path(root).resolve(), readonly=True)) as db:
        db.execute('BEGIN')
        metadata = dict(db.execute("SELECT key,value FROM meta WHERE key IN ('source_relocations','source_history')"))
        moves = json.loads(metadata.get('source_relocations', '{}'))
        history = json.loads(metadata.get('source_history', '{}'))
        rows = {r['path']: r for r in db.execute(
            "SELECT path,runtime,error,active,generation,parser,device,inode,size,mtime,cursor,"
            "head,boundary,pending,line,checked FROM files WHERE runtime='codex'")}
        unindexed = {p for d in directories for p in d.rglob('*.jsonl.zst')
                     if not p.is_symlink() and p.is_file() and str(p.with_suffix('')) not in rows}
        for path, row in rows.items():
            source = Path(path)
            if source.exists() or not any(d in source.resolve().parents for d in directories):
                continue
            archive = source.with_suffix('.jsonl.zst')
            try:
                if not archive.is_file() or archive.is_symlink():
                    state, count = 'unavailable', 0
                else:
                    state, count = inspect_one(db, row, archive, zstd)
            except (OSError, EOFError, zstd.ZstdError):
                state, count = 'unreadable', 0
            totals[state] += 1
            lines += count
            if row['error']:
                previous_errors[state] += 1
            saved = history.get(path, {})
            reviewed = saved.get('version') == source_version(row) and saved.get('checked') == row['checked']
            if not reviewed and not verified_relocation(row, rows, moves):
                outstanding[state] += 1
    return {'archives': dict(totals), 'verified_lines': lines, 'outstanding': dict(outstanding),
            'previous_errors': dict(previous_errors), 'unindexed': len(unindexed)}
