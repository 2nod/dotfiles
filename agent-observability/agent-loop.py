#!/usr/bin/env python3
"""Offline replay of reviewed policy experiments. No model calls or deployment."""
import argparse
from contextlib import contextmanager
import fcntl
import json
from pathlib import Path
import sqlite3

from usage_store import default_root, health, source_roots
from policy_eval import compare, digest, read, save_private_json


def fingerprint(source):
    files = [source / name for name in ('plan.json', 'reviews.json', 'before.md', 'after.md')]
    files.extend(sorted((source / 'source').iterdir()))
    return {str(p.relative_to(source)): digest(p.read_bytes()) for p in files}


def case_hashes(entries):
    result = set()
    for entry in entries:
        spec = read(Path(entry['source']) / 'plan.json')
        for case in spec['cases'].values():
            payload = [spec['fixtures'], case['request'], case.get('interrupt'), case.get('followup')]
            result.add(digest(json.dumps(payload, sort_keys=True).encode()))
    return result


def plan(root, sources, previous):
    entries = [{'source': str(p.resolve()), 'files': fingerprint(p)} for p in sources]
    seen = set()
    for entry in entries:
        reviews = read(Path(entry['source']) / 'reviews.json')
        evidence = [(arm, name, item['evidence']) for arm in ('before', 'after')
                    for name, item in sorted(reviews[arm].items())]
        key = (entry['files']['plan.json'], tuple(evidence))
        if key in seen:
            raise ValueError('duplicate plan and evidence')
        seen.add(key)
    if previous:
        parent = read(previous / 'next.json')
        if parent['replay_sha256'] != digest((previous / 'replay.json').read_bytes()):
            raise ValueError('previous replay has changed')
        # Preserve the input history separately from the new scores.
        entries[0]['parent'] = dict(directory=str(previous.resolve()),
                                    used_case_hashes=parent['used_case_hashes'],
                                    next_sha256=digest((previous / 'next.json').read_bytes()))
    root.mkdir(mode=0o700, parents=True, exist_ok=False)
    save_private_json(root / 'replay.json', entries)


@contextmanager
def locked(root):
    with (root / 'lock').open('a') as stream:
        fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
        yield


def check(entry):
    source = Path(entry['source'])
    if fingerprint(source) != entry['files']:
        raise ValueError(f'{source.name}: inputs changed, create a new replay')
    return source


def status(entries):
    completed = sum('result' in e for e in entries)
    state = 'ready' if not completed else 'in_progress'
    if completed == len(entries):
        state = 'needs_review'
    result = dict(state=state, completed=completed, total=len(entries))
    if 'parent' in entries[0]:
        used = set(entries[0]['parent']['used_case_hashes'])
        result['reused_inputs'] = len(case_hashes(entries) & used)
    return result


def evaluate(root, entries, limit):
    executed = 0
    for entry in entries:
        if 'result' in entry:
            continue
        result = compare(check(entry))
        check(entry)
        entry['result'] = result
        save_private_json(root / 'replay.json', entries)
        executed += 1
        if executed == limit:
            break
    return dict(status(entries), executed=executed)


def discover(entries):
    groups, gaps, increases = {}, [], []
    for entry in entries:
        if 'result' not in entry:
            raise ValueError('finish evaluation before reviewing')
        source = Path(entry['source'])
        spec = read(source / 'plan.json')
        result = entry['result']
        key = (spec['runtime'], spec['model'], spec['instructions']['before'], spec['instructions']['after'])
        group = groups.setdefault(key, dict(runtime=key[0], model=key[1], instructions=spec['instructions'],
                                            comparisons=0, cases=0, complete=0, improved=0))
        group['comparisons'] += 1
        group['cases'] += result['total_cases']
        group['complete'] += result['complete_cases']
        group['improved'] += len(result['improved'])
        for failure in ['regressed', 'still_failing', 'missing', 'unmeasured']:
            for label in result[failure]:
                gaps.append(dict(source=source.name, kind=failure, item=label))
        for label, counts in result['counts'].items():
            case, metric = label.split('/', 1)
            if metric not in ('output_chars', 'model_calls'):
                continue
            totals = group.setdefault(metric, dict(before=0, after=0))
            for arm in totals:
                totals[arm] += counts[arm]
            if counts['delta'] > 0:
                increases.append(dict(source=source.name, model=key[1], case=case, metric=metric, **counts))
    increases.sort(key=lambda row: (row['metric'], -row['delta']))
    return dict(groups=list(groups.values()), gaps=gaps, increases=increases)


def plan_next(root, entries, args):
    report = discover(entries)
    if (root / 'next.json').exists():
        raise ValueError('next plan already exists')
    if not args.hypothesis.strip() or not args.reason.strip():
        raise ValueError('hypothesis and reason are required')
    seen = case_hashes(entries)
    seen.update(entries[0].get('parent', {}).get('used_case_hashes', []))
    names = set()
    for entry in entries:
        spec = read(Path(entry['source']) / 'plan.json')
        names.update(spec['cases'])
    if set(args.focus) - names:
        raise ValueError('focus must refer to evaluated cases')
    proposal = dict(hypothesis=args.hypothesis, reason=args.reason, focus=args.focus,
                    used_case_hashes=sorted(seen), model_calls_authorized=0,
                    replay_sha256=digest((root / 'replay.json').read_bytes()),
                    gaps=report['gaps'])
    save_private_json(root / 'next.json', proposal)
    return proposal


def run(args):
    root = args.directory
    if args.command == 'tick':
        from policy_schedule import tick
        root.mkdir(mode=0o700, parents=True, exist_ok=True)
        with locked(root):
            return tick(root, source_roots(args.sources), args.as_of)
    if args.command == 'observe':
        from archive_evidence import inspect_archives

        roots = source_roots(args.sources)
        result = inspect_archives(root, roots)
        rows = health(root, roots=roots)
        if rows['state'] != 'available':
            raise ValueError('collection health unavailable')
        result['collection'] = [{key: row[key] for key in (
            'runtime', 'state', 'files', 'new_files', 'missing_files', 'relocated_files',
            'archived_missing_files')} for row in rows['runtimes']]
        return result
    if args.command == 'plan':
        plan(root, args.sources, args.previous)
    with locked(root):
        entries = read(root / 'replay.json')
        for entry in entries:
            check(entry)
        next_file = root / 'next.json'
        if next_file.exists():
            if read(next_file)['replay_sha256'] != digest((root / 'replay.json').read_bytes()):
                raise ValueError('reviewed results changed')
            if args.command == 'status':
                return dict(status(entries), state='next_planned')
        if args.command == 'next':
            return plan_next(root, entries, args)
        if args.command == 'evaluate':
            if args.limit is not None and args.limit < 1:
                raise ValueError('limit must be positive')
            return evaluate(root, entries, args.limit)
        if args.command == 'discover':
            return discover(entries)
        return status(entries)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    tick = commands.add_parser('tick', help='measure closed days and compare excerpts for the last closed week')
    tick.add_argument('directory', type=Path)
    tick.add_argument('--sources', type=Path)
    tick.add_argument('--as-of', help='JST date, YYYY-MM-DD (for offline checks)')
    observe = commands.add_parser('observe', help='audit indexed Codex archives with Python 3.14')
    observe.add_argument('directory', type=Path, nargs='?', default=default_root())
    observe.add_argument('--sources', type=Path)
    for action in ['plan', 'evaluate', 'status', 'discover', 'next']:
        command = commands.add_parser(action)
        command.add_argument('directory', type=Path)
        if action == 'next':
            command.add_argument('--hypothesis', required=True)
            command.add_argument('--reason', required=True)
            command.add_argument('--focus', required=True, action='append')
        elif action == 'plan':
            command.add_argument('--previous', type=Path)
            command.add_argument('sources', type=Path, nargs='+')
        elif action == 'evaluate':
            command.add_argument('--limit', type=int)
    try:
        print(json.dumps(run(parser.parse_args()), indent=2, ensure_ascii=False))
    except ImportError:
        parser.error('archive audit requires Python 3.14 with compression.zstd')
    except (ValueError, OSError, EOFError, KeyError, TypeError, AttributeError, sqlite3.Error) as error:
        parser.error(str(error))


if __name__ == '__main__':
    main()
