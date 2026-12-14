---
name: apexlang
description: OCI の開発環境で APEXlang アプリを作成・修正し、ADB へのインポートと動作確認まで行う。
---

# OCI APEXlang アプリ開発

`/apexlang` にアプリの作成・修正を依頼されたら、`/home/opc/projects/apex-study/AGENTS.md` を読み、実装から動作確認まで同じ依頼の中で実行する。コマンド例は Grok Build が実行するために使う。

1. 依頼から対象アプリと実行先を特定する。`grok --db-session` で起動した場合は `adb-sql` に読み取り専用 SQL を渡し、接続を確認する。配備済みの既定の Workspace と解析スキーマは `APEXLAB`。
2. APEXlang のソースと必要な DB セットアップ SQL を作成・検証する。
3. 対象 ADB に接続して必要な DB セットアップを適用し、SQLcl で `apex import` を実行する。DB セッションがある場合は `adb-sql` に一連の SQLcl コマンドを渡す。修正と再試行では、対象 Workspace で確認した同じアプリ ID を使う。
4. インポート結果を確認して実行 URL を開き、主要機能を試す。問題を修正したら、同じアプリに反映して再確認する。

認証で続行できないときは、実際に確認した接続の状態と、続行に必要な認証操作だけを利用者に伝える。認証後は未完了の工程を再開する。構文検証だけで作成・修正を完了扱いにしない。

Oracle 公式のスキルは `~/.local/share/oracle-skills/apex/` にある。`apexlang-router/SKILL.md` を参照し、対象 APEX に合う 26.1 または 26.2 の inventory とサンプルを選ぶ。コンパイルとデプロイの仕様は `apexlang-compile/SKILL.md` と `apexlang-deploy/SKILL.md` で確認する。DB への反映は、この環境で認証済みの SQLcl 接続を使い、必要な SQL、検証、インポートを明示的に実行する。作成・修正の進め方と完了条件は、このスキルと開発環境の `AGENTS.md` に従う。
