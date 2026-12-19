# Tutor ATSU Sync（Omarchy 用ローカル Anki アドオン）

`profile.omarchy = true` の環境のみ `pkgs.unstable.anki` とローカルアドオン（`~/.local/share/Anki2/addons21/tutor_atsu_sync/`）を Home Manager で配置します。ポートは使いません。

## 動作概要

- Anki 起動 5 秒後と 5 分ごとに、GUI スレッド上で以下の条件をすべて満たすときだけ実行します。
  - `deckBrowser` 画面かつモーダル非表示・バックグラウンド処理中でない
  - AnkiWeb ログイン済み（`pm.sync_auth() is not None`）
  - 対象プロファイルフォルダ内（`pm.profileFolder()`）に有効化ファイル `tutor-atsu-sync.enabled` が存在
  - ローカル設定 `~/.local/share/anki-tutor/source.json` が存在し、`job_id` が 12 桁小文字 hex に厳密一致（不備時は何もしない）
- 参照元とカード生成:
  - `~/.hermes/profiles/english-tutor/cron/output/<job_id>/YYYY-MM-DD_HH-MM-SS.md` の最後の `## Response` 以下から、`**ターゲット（ATSU #53）:**` の番号（`1..120`）と、同じ番号に紐づく専用行 `ANKI_PAIR: ["english", "日本語"]` だけを抽出します。
  - `~/.hermes/profiles/english-tutor/cron/references/atsueigo-120-expressions.md` の `53. **expression** — example (PDF p.37)` から表（英語表現）と裏（教材例文）を既存 Basic 互換ノートで生成します。
  - 任意のローカルファイル `~/.local/share/anki-tutor/ja.json`（`{"53": ["意味", "例文の和訳"]}`）がある番号は、裏を「**意味**（太字）・空行・英語例文・改行・例文和訳」で生成します。
  - 任意のローカルファイル `~/.local/share/anki-tutor/personal.json`（`{"53": [["英語", "日本語"], ...]}`、新しい順）と上記 `ANKI_PAIR:` 行（`ANKI_PAIR:` を優先）から重複を除いた直近最大 3 件の英日ペアを取り込み、`source.json` の `label`（既定: `自分なら`、HTML エスケープ済み）を見出しとして裏面の教材例文・訳の後に追加します。
- サブデッキ・タグ・同期:
  - 番号に応じて 5 つのサブデッキ（`Tutor::ATSU::01 初級編`・`02 中上級編`・`03 よく使う表現 Part1`・`04 よく使う表現 Part2`・`05 よく使う表現 Part3`）を自動作成し、新規追加先および既存 `Tutor::ATSU` 自動カードの移動先とします。
  - 重複防止タグ `tutor::atsu::053`（3 桁ゼロ埋め）と教材区分タグ `Tutor::教材::...` を付与し、追加または更新があったときだけ通常同期を実行します。全同期（Upload / Download）の自動選択は行いません。
- AnkiWeb へ転送されるデータと対象外データ:
  - AnkiWeb へ転送されるのは、該当番号の英語表現・教材例文・任意ローカル訳（`ja.json`）・直近最大 3 件の英日ペア（`ANKI_PAIR:` / `personal.json`）・タグのみです。
  - 日記本文、`## Response` 内の通常文章（`ANKI_PAIR:` 専用行以外）、最後の `## Response` より前の内容、`1..120` 以外の番号、認証情報は一切抽出・転送しません。
- 手編集保護と入力消失への耐性:
  - 生成裏面末尾に表裏本文の SHA-256 チェックサム HTML コメント（`<!-- tutor-atsu-sha256:... -->`）を付与します。手編集されたノート、別デッキへ移動済みのノート、同番号タグが複数存在するノートは更新もデッキ移動もしません。
  - `ja.json` / `personal.json` / `ANKI_PAIR:` が後から消失しても、既存カードの和訳や英日ペアは削除しません。

## 初回セットアップ手順

1. Home Manager を適用する（例: `nix run .#switch -- agent-host-omarchy`）。
2. Anki を起動して AnkiWeb へログインし、**初回同期を手動で完了**させる（既存の基本 / Basic ノートタイプが揃った状態にする）。
3. ローカル設定 `~/.local/share/anki-tutor/source.json` を作成する（`job_id` は対象の 12 桁小文字 hex に置換）:

   ```bash
   mkdir -p "$HOME/.local/share/anki-tutor"
   cat <<'EOF' > "$HOME/.local/share/anki-tutor/source.json"
   {
     "job_id": "0123456789ab",
     "label": "自分なら"
   }
   EOF
   ```

4. 対象プロファイルフォルダ内にローカル有効化ファイルを作成する（例: プロファイル名が `User 1` の場合）:

   ```bash
   touch "$HOME/.local/share/Anki2/User 1/tutor-atsu-sync.enabled"
   ```

5. 次回の定期実行（最大 5 分）または Anki 再起動後の `deckBrowser` 画面で自動追加・更新・通常同期が動きます。

## 停止・注意点

- 一時停止したい場合は有効化ファイルを削除します:

  ```bash
  rm -f "$HOME/.local/share/Anki2/User 1/tutor-atsu-sync.enabled"
  ```

- 万一 Anki から全同期ダイアログが表示された場合は、自動選択されないため手動で内容を確認して操作してください。
