#!/usr/bin/env python3
"""Count matching input lines and show bounded, numbered context."""
import argparse
import re
import sys


def summarize(lines, pattern):
    examples = []
    last = None
    groups = {}
    other = 0
    total = hits = 0
    previous = None
    for total, line in enumerate(lines, 1):
        text = line.removesuffix('\n')
        current = (total, text if len(text) <= 400 else text[:400] + ' … [truncated]')
        if last is not None and last[0] + 1 == total:
            last[1].append(current)
        match = pattern.search(text)
        if match:
            hits += 1
            window = [previous, current] if previous else [current]
            last = (total, window)
            if hits <= 3:
                examples.append(window)
            if pattern.groups:
                key = match[1]
                if key is not None and len(key) <= 120 and (key in groups or len(groups) < 8):
                    groups[key] = groups.get(key, 0) + 1
                else:
                    other += 1
        previous = current
    if hits > 3:
        examples.append(last[1])
    print(f'lines={total} matched={hits} sampled={len(examples)}')
    for key, count in groups.items():
        print(f'group {key!r}={count}')
    if other:
        print(f'other matches={other}')
    shown = 0
    for window in examples:
        for number, text in window:
            if number > shown:
                print(f'{number}: {text}')
                shown = number


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pattern', help='Python regex. The first capture groups matches by type.')
    args = parser.parse_args()
    try:
        pattern = re.compile(args.pattern)
    except (re.error, OverflowError) as exc:
        parser.error(str(exc))
    summarize(sys.stdin, pattern)


if __name__ == '__main__':
    main()
