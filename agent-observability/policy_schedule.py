"""Local observations and weekly offline excerpt trials. Persist counts only."""
from collections import Counter
from datetime import date, datetime, time, timedelta, timezone
import hashlib
import json
from pathlib import Path
import re

from policy_eval import read, save_private_json
from usage_native import text_content, timestamp
from usage_store import MAX_LINE

JST = timezone(timedelta(hours=9))
DAY = timedelta(days=1)
WEEK = 7 * DAY
LARGE = 4000
LABEL = re.compile(r'\b(ERROR|WARN(?:ING)?|FAIL(?:ED|URE)?|FATAL|PANIC|CRITICAL|EXCEPTION|TRACEBACK)\b', re.I)


def outputs(runtime, row):
    if runtime == 'codex':
        payload = row.get('payload')
        if (row.get('type') == 'response_item' and isinstance(payload, dict)
                and payload.get('type') in ('function_call_output', 'custom_tool_call_output')):
            yield payload.get('call_id'), text_content(payload.get('output'))
        return
    message = row.get('message')
    if not isinstance(message, dict):
        return
    content = message.get('content')
    if runtime == 'pi' and message.get('role') == 'toolResult':
        yield message.get('toolCallId'), text_content(content)
    if runtime == 'claude-code' and row.get('type') == 'user' and isinstance(content, list):
        for block in content:
            if isinstance(block, dict) and block.get('type') == 'tool_result':
                yield block.get('tool_use_id'), text_content(block.get('content'))


def records(roots, start, end, issues):
    since = datetime.combine(start, time.min, JST).timestamp()
    seen = set()
    available = False
    for runtime, paths in roots.items():
        for directory in map(Path, paths):
            if not directory.is_dir():
                continue
            available = True
            for path in directory.rglob('*.jsonl*'):
                if path.is_symlink() or not path.is_file() or not path.name.endswith(('.jsonl', '.jsonl.zst')):
                    continue
                if path.stat().st_mtime < since:
                    continue
                opener = open
                if path.suffix == '.zst':
                    if path.with_suffix('').is_file():
                        continue
                    from compression import zstd
                    opener = zstd.open
                with opener(path, 'rb') as stream:
                    while line := stream.readline(MAX_LINE + 1):
                        if len(line) > MAX_LINE:
                            while line and not line.endswith(b'\n'):
                                line = stream.readline(MAX_LINE + 1)
                            issues['oversized_rows'] += 1
                            continue
                        try:
                            row = json.loads(line)
                        except (ValueError, UnicodeError, RecursionError):
                            issues['invalid_rows'] += 1
                            continue
                        if not isinstance(row, dict):
                            continue
                        for call, text in outputs(runtime, row):
                            if not text:
                                continue
                            ts = timestamp(row.get('timestamp'))
                            if not ts or not isinstance(call, str) or not call:
                                issues['unusable_outputs'] += 1
                                continue
                            day = datetime.fromisoformat(ts).astimezone(JST).date()
                            if start <= day < end and (runtime, call) not in seen:
                                seen.add((runtime, call))
                                yield day, runtime, text
    if not available:
        raise ValueError('no transcript directories available')


def samples(text, limit, match_window):
    hits, original = [], []
    for line in text.splitlines():
        match = LABEL.search(line)
        if not match:
            continue
        label = match[0].upper()
        original.append((label, min(len(line), 400), match.end() <= 400))
        # Shift the window left near end-of-line so the budget stays comparable.
        start = max(0, min(len(line) - 400, match.start() - 180)) if match_window else 0
        excerpt = line[start:start + 400]
        visible = LABEL.search(excerpt)
        hits.append((label, len(excerpt), bool(visible and visible[0].upper() == label)))
    if not hits:
        return None
    if len(original) > 4:
        original = original[:3] + original[-1:]
    kinds = {label for label, _, _ in hits}
    picked = {0, len(hits) - 1}
    labels = {hits[i][0] for i in picked if hits[i][2]}
    for i, (label, _, visible) in enumerate(hits):
        if visible and len(picked) < limit and label not in labels:
            picked.add(i)
            labels.add(label)
    for i in range(len(hits)):
        if len(picked) >= limit:
            break
        picked.add(i)

    def score(rows):
        missing = len(kinds.difference(label for label, _, visible in rows if visible))
        return Counter(missed_outputs=int(missing > 0), missed_labels=missing,
                       excerpt_chars=sum(length for _, length, _ in rows), outputs=1)

    return score(original), score([hits[i] for i in sorted(picked)])


def tick(root, roots, as_of):
    today = date.fromisoformat(as_of) if as_of else datetime.now(JST).date()
    monday = today - today.weekday() * DAY
    start = monday - WEEK
    weekly = root / 'weeks' / f'{start}.json'
    previous = root / 'weeks' / f'{start - WEEK}.json'
    prior = read(previous) if previous.exists() else {}
    limit = prior.get('next_limit', 4)
    match_window = prior.get('next_match_window', False)
    days = {}
    for offset in range((today - start).days):
        day = start + offset * DAY
        if not (root / 'days' / f'{day}.json').exists():
            days[day] = {}
    status = dict(as_of=str(today), days_written=[], weeks_written=[], model_calls=0)
    run_week = not weekly.exists()
    if not days and not run_week:
        return status
    issues = Counter()
    baseline, candidate = Counter(), Counter()
    unique = set()
    for day, runtime, text in records(roots, start if run_week else min(days), today, issues):
        daily = days[day].setdefault(runtime, Counter()) if day in days else None
        if daily is not None:
            daily.update(outputs=1, chars=len(text), large=int(len(text) >= LARGE))
        if len(text) < LARGE:
            continue
        scores = samples(text, limit, match_window)
        if scores is None:
            continue
        before, after = scores
        if daily is not None:
            daily.update(with_labels=1, missed_outputs=before['missed_outputs'])
        if run_week and day < monday:
            key = hashlib.sha256(text.encode('utf-8', errors='replace')).digest()
            if key not in unique:
                unique.add(key)
                baseline.update(before)
                candidate.update(after)
    for day, values in days.items():
        save_private_json(root / 'days' / f'{day}.json', dict(day=str(day), runtimes=values))
        status['days_written'].append(str(day))
    if run_week:
        # Vary just one parameter on the next non-overlapping week; never deploy.
        next_limit = limit
        next_window = match_window
        outcome = 'no_data'
        if unique:
            outcome = 'hold'
            if candidate['missed_outputs'] and not match_window:
                next_window = True
            elif candidate['missed_outputs'] and limit < 8 and candidate['excerpt_chars'] <= baseline['excerpt_chars']:
                next_limit += 1
            elif candidate['excerpt_chars'] > baseline['excerpt_chars'] and limit > 4:
                next_limit -= 1
            if (candidate['missed_outputs'] < baseline['missed_outputs']
                    and candidate['excerpt_chars'] <= baseline['excerpt_chars'] and not issues):
                outcome = 'review'
        save_private_json(weekly, dict(start=str(start), end_exclusive=str(monday), limit=limit,
                                      match_window=match_window, next_match_window=next_window,
                                      baseline=baseline, candidate=candidate, outcome=outcome,
                                      next_limit=next_limit, model_calls=0, scan_issues=issues))
        status['weeks_written'].append(str(start))
    status['scan_issues'] = issues
    return status
