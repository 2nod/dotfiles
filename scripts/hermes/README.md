# Hermes native (Linux x86_64 glibc)

前提: Bash、GNU coreutils、tar、uv (Home Manager)、依存取得用ネットワークまたはキャッシュ。`~/.local/share/hermes-sources/` の `0.14.0.tar.gz`（同梱 skills なしの現行ソース）と `python-3.12.13.tar.gz`（再配置可能な CPython）を別途非公開でバックアップし、同じ場所に復元する。Git だけでは復元不可。`~/.hermes` の認証・データも別途保護する。

```bash
cd ~/dotfiles/scripts/hermes
./test.sh ~/.local/share/hermes-sources/0.14.0.tar.gz # 一時 HOME で検証
./install.sh # 新規のみ。既存版は上書きしない
./doctor.sh 0.14.0 # 実行環境・依存・import検証
./update.sh 0.14.0 # ~/.local/bin/hermes のみ切替
./rollback.sh 0.14.0 # 保存済みの版を指定
```

新バージョンは信頼できるソース直下をアーカイブし、Python アーカイブと同じ場所に保存する。別環境で必要な追加機能を含めて検証後、`<版>.source` に Python 版、ソース SHA256、Python SHA256 を空白区切りで記録。`<版>.lock` に uv pip freeze のうち本体の editable 行を除いた `名前==版` 一覧を保存。旧定義を残し `version` と test.sh の対象版を更新。install 失敗時は未使用の作成途中ディレクトリだけを退避して再試行。update はダウンロードしない。`type -a hermes` で PATH 優先順位を確認。

## Gateway は別途、外部端末から作業

CLI 切替は既存の systemd --user サービスには反映されない。旧版・unit・drop-in・プロファイルのデータを非公開で退避。停止中のサービスは起動しない。稼働中で処理のない1件を選び、停止・旧PID消滅確認後、ExecStart、WorkingDirectory、PATH の旧版パスのみ新版に合わせ、引数とプロファイルを保持。systemctl --user daemon-reload 後に対象だけ起動。MainPID・実行パス・gateway_state.json・接続・実返信と unit 再生成の有無を確認してから次へ。不調なら停止し旧unitとdrop-inを復元、再読込・再起動し再確認。指示を受けているGateway自身はそのセッションから停止しない。CLIだけ戻してもGatewayやデータは戻らない。
