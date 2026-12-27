# Pi Restore Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 手動 switch で Pi の不足パッケージだけを復元する。

**Architecture:** `flake.nix` の switch 成功後に `pi/restore.py` を呼ぶ。Pi が packages を管理し、検索の除外設定だけを追加する。

**Tech Stack:** Nix、Python 標準ライブラリ、Pi CLI。

---

- [x] `nix/tests/pi-restore.py` に隔離 HOME・擬似端末での復元と再実行テストを作成。`python3 nix/tests/pi-restore.py` で未実装の失敗を確認。
- [x] `pi/restore.py` で `packages.txt` と設定・導入先を比較。承認後 `pi install --no-approve` を逐次実行し、設定を再読込。重複時だけ除外を原子的に保存。
- [x] `flake.nix` に `${pkgs.python3}/bin/python3 ${./pi}/restore.py` を接続。`nix/modules/home/programs/agents/pi.nix` の手順も更新。
- [x] 上記テスト、`nix-instantiate --parse flake.nix`、隔離した実 Pi での再実行、`git diff --check` を確認しローカルにコミット。実機 switch はしない。
