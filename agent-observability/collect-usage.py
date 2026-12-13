#!/usr/bin/env python3
"""Collect native Codex, Claude Code and Pi logs without hooks or model calls."""
import argparse
import json
from pathlib import Path
import sqlite3
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from usage_store import collect, default_root, discover, prune, source_roots


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=default_root())
    parser.add_argument("--sources", type=Path, help="JSON object mapping runtime names to log directories")
    parser.add_argument("--once", action="store_true", help="Run one bounded pass (the default)")
    parser.add_argument("--dry-run", action="store_true", help="Preview source discovery or pruning without changing the DB")
    parser.add_argument("--prune-days", type=int, help="Prune observations older than N days and VACUUM; do not collect logs")
    parser.add_argument("--max-mib", type=int, default=256)
    args = parser.parse_args()
    if args.max_mib < 1:
        parser.error("--max-mib must be positive")
    if args.prune_days is not None and args.prune_days < 1:
        parser.error("--prune-days must be positive")
    if args.prune_days is not None and (args.once or args.sources is not None):
        parser.error("--prune-days cannot be combined with --once or --sources")
    try:
        if args.prune_days is not None:
            result = prune(args.root.expanduser(), args.prune_days, dry_run=args.dry_run)
        else:
            roots = source_roots(args.sources)
            if args.dry_run:
                files, sources = discover(roots)
                result = {"sources": sources, "files": len(files)}
            else:
                result = collect(args.root.expanduser(), roots, max_bytes=args.max_mib * 1024 * 1024)
    except (OSError, ValueError, OverflowError, sqlite3.Error) as error:
        print(json.dumps({"state": "error", "reason": type(error).__name__}))
        return 1
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 1 if result.get("state") in {"partial", "already_running"} else 0


if __name__ == "__main__":
    raise SystemExit(main())
