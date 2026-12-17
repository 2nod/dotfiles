# Hermes Agent（Linux / systemd --user）

実行環境は[公式版](https://github.com/NousResearch/hermes-agent)の stable を共有する。Dotfiles では独自の Python、依存ロック、切替スクリプトを管理しない。

## 新規構築

公式リリースの `scripts/install.sh` を取得し、内容と対象バージョンを確認してから一般ユーザーで実行する。

```bash
bash scripts/install.sh --channel stable --no-gateway-service --dir "$HOME/.hermes/hermes-agent"
~/.local/bin/hermes update --plan
```

プロファイル、認証情報、履歴、スキル、ジョブ、systemd の個別設定は別途非公開で復元する。同じ Bot の旧 Gateway を停止してからプロファイルごとに `hermes --profile NAME gateway install` を実行する。停止中のプロファイルは起動しない。

## 更新

端末で `hermes update --plan` の Git 版・対象サービスを確認し、処理中のジョブがない時間に `hermes update --backup` を実行する。事前にユーザーデータとユニット・ドロップインも別途保全する。設定移行と同梱スキルの同期が起きることがある。

更新後は `hermes --profile NAME gateway status`、実行中の PID と各プロファイルの `gateway_state.json`、Telegram の実返信、ローカル API の待受を確認する。失敗時は対象サービスを停止し、互換性のある旧版と対応するデータ・ユニットを復元して `systemctl --user daemon-reload` 後に一つずつ起動する。新しい履歴を上書きしないこと。
