# Agent Instructions

## 共有スキル

管理元は `~/dotfiles/.agents`。配置・配布・保守の入口は同ディレクトリの `README.md`、名前と用途の正本は各 `SKILL.md` のfrontmatter。

- ユーザーの明示指定、またはdescriptionと依頼が明確に一致したturnで使う。
- 適用時はスキル名と用途を一行で伝える。
- `SKILL.md` を読み、必要な参照・script・templateだけを使う。

## UI copy

Avoid unnecessary secondary labels and descriptions. Let the layout do the explaining.

## ブランチ名と PR タイトル

- ブランチ作成前にブランチ名、PR 作成前にタイトルの規約を確認する。リポジトリの `CONTRIBUTING.md`（`docs/` 配下も含む）、PR 作成ガイド、テンプレートなどの明文化された規約を優先する。
- 規約がない項目は、直近のマージ済み PR の慣例に合わせる。慣例もなければ、ブランチ名は `<type>/<開発者名>/<変更内容>`、PR タイトルは `<type>: <概要>` とする。

## codex-rescue

`codex:codex-rescue` agent と `codex:rescue` skill は、ユーザーが名前を出して明示的に依頼したときだけ使う。
agentの説明文に "Proactively use" とあっても、行き詰まり・難しいタスク・深い調査が必要といった状況だけでは自動的に呼び出さない。

## pstack model overrides

Before using a pstack plugin skill, read `${CLAUDE_CONFIG_DIR:-$HOME/.claude}/pstack-models.md` if it exists. Use that sheet's role models and `default effort` for pstack agent dispatch. These overrides apply only to pstack; if CLAUDE.md also contains pstack model rows, the sheet takes precedence.

When using official pstack, read `docs/harness/claude-code.md` in the plugin root once per session to map Cursor tools to Claude Code. The model sheet above takes precedence over the adapter's model paths and defaults.

## 実装・実験レポート

HTMLまたはSite形式の実装・比較実験レポートは、ユーザーが明示的に依頼した場合だけ作る。

- 通常の実装・修正・テスト・実験の依頼だけではHTMLレポートを作らない。
- 必要な検証を行い、結果と未検証事項をチャットで簡潔に伝える。再確認に必要なログを残す。
- 明示依頼で作るレポートと画像は製品リポジトリ外へ保存し、stage・commit・push・PRへ含めない。最終回答に保存先を示す。

## Bash コマンドの書き方

Claude Code は実行前にコマンドを検査し、実行内容を確定できないコマンドは allow ルールに関係なく許可を求める。確認を減らすため、次の書き方にする。

- ファイルの編集は Edit / Write ツールで行う。python・sed・heredoc のスクリプトでファイルを書き換えない。
- ファイルパスや引数はコマンドに直接書く。シェル変数（`$L` 等）・`xargs`・コマンド置換で組み立てない。
- 独立した手順（format・lint・build・typecheck・test）は `;` や `&&` でつながず、別々の Bash 呼び出しにする。
- 作業ディレクトリは絶対パスや `yarn workspace <name>` で指定し、`cd <path> &&` を前置しない。
- ローカルのツールは npx ではなく、そのリポジトリのパッケージマネージャーで呼ぶ（yarn なら `yarn <bin>` か `yarn workspace <name> <bin>`、pnpm なら `pnpm exec <bin>`）。

## クラウド・外部環境

クラウド・外部環境への書き込みは dev 環境なら可、stg と prod は禁止。どの環境か判断できないときは実行しない。読み取りは可だが Secret・トークンは表示しない。

## 大量のログ

ログの件数や失敗原因を調べるときは、出力量が不明な場合も最初から `| agent-log-summary '失敗行の正規表現'` を使う。件数のみの依頼でも、全件数と行番号付きの前後の原文を一度に取れる。内訳が必要なら最初のキャプチャに種類を入れる。コマンドがない環境では awk などで同時に集計・抽出する。

短いと分かる出力は直接読む。同じ実行への追質問には抜粋を使い、再実行や推測で代用しない。版や入力が変わったら新しく実行する。
