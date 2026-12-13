---
name: notion-workspace-maintenance
description: ローカルNotionの既存メモを参照・調査し、確認済みの横断知識をMarkdown・metadata・索引へ保存、訂正、削除するときに使う。
---

# ローカルNotionの参照と保守

workspace設定からknowledge baseを特定し、ルートの `AGENTS.md` を読む。
この環境の既定候補は `~/Documents/Notion`。索引 `personal-workspace-memo/_index.md` と対象タグの `README.md` から必要なメモを絞る。
コード、テスト、実行ログ、正式な契約を一次情報とし、メモと食い違う場合は根拠を確認する。
参照だけの依頼ではファイルを変更しない。

保存するのは、複数の作業で繰り返し使う横断知識と正本への案内に限る。
API・設計の正本は製品repositoryに置き、一回限りのPR・CI・job ID・deploy結果や正本の全文を複製しない。
履歴の保存が明示された場合は、観測日・適用範囲・正本・更新または廃止条件を付けて分ける。

作業branchで得た知識は、既定branchへのマージ後にそのrevisionを読み直して反映する。
未マージの内容は作業報告や一時文書へ残す。既定branchですでに確認できる誤記は訂正できる。
依頼に含まれない不一致を見つけた場合は、対象・根拠・訂正案を示し、確認後に更新する。

本文、`.meta.yml`、`_index.md`、関連リンクを一組として更新・削除し、既存の無関係な変更を保持する。
秘密情報は保存しない。knowledge baseが別Git repositoryなら、その指示と既存変更を確認し、製品repositoryの承認を引き継がない。
stageはcommit準備の依頼範囲に限定し、local commitは差分を示して明示承認を得る。
push・PR・Notion SaaS同期はそれぞれ別の明示承認を必要とする。

完了時は変更文書、根拠、commit・SaaS同期の実施有無を報告する。
