# OCI上のAPEXlangアプリ開発

## 作業のゴール

**アプリの作成・修正を依頼されたら、Grok Build 自身が依頼されたアプリを作成し、対象の ADB にインポートして、実行 URL で主要機能が動くことを確認する。** この一連の作業を同じ依頼の中で進める。利用者にコマンドの実行を引き渡すのは、利用者が手順だけを求めた場合に限る。

1. 依頼から対象アプリと実装する機能を判断する。新規ならひな形を生成し、修正なら既存のソースとアプリIDを確認する。接続先は `~/adb-connection.txt` と現在のADB設定で特定する。
2. APEXlangソースと必要なDBセットアップSQLを作成・編集し、SQLclで検証する。接続が必要になる前に利用可能なSQLcl接続を確認し、準備中も `sql -L /nolog` で実行できる工程を進める。
3. 対象の解析スキーマに接続して、必要なDBセットアップを適用・確認し、SQLclで `apex import` を実行する。新規アプリでは作成されたIDを記録し、修正では指定対象のIDに反映する。
4. 実行URLを開いて、依頼された主要操作を確認する。失敗したら原因を調べ、依頼の範囲内で修正して同じアプリIDへ反映し、再確認する。

ソース生成、構文検証、SQLファイルの作成は途中の工程である。認証や操作権限で止まる場合は、試したことと続行に不可欠な操作だけを伝える。認証や承認が済んだら、Grok Build が同じ作業の続きから再開する。

日本語で回答する。作業の起点はVM上の `/home/opc/projects/apex-study`。ホーム直下の `~/apex-study` からも移動できる。アプリはその配下に置く。現在の環境で確認済みの初期準備は再実施しない。
画面は日本語にする。アプリに `globalization.primaryLanguage: ja` と `languageDerivedFrom: appPrimaryLanguage` を置き、カレンダーの月名は初期化関数の `pOptions.locale = "ja"` で合わせる。

## 配備時の初期設定と確認

1. Resource Managerでデプロイする。既定の `initialize_apex = true` では、AnsibleがDBユーザー・Workspace・APEX画面用ユーザーをすべて `APEXLAB` で作成する。
2. CREATE SESSION・DWROLE・DATA quota unlimitedを設定し、APEX 26.1以上、APEXLABでのDB接続、Workspaceの関連付け、APEXアカウントのパスワードを検証する。
3. 検証結果は `/var/lib/apexlang/apex-ready.json`。`adb_ocid` と `adb_name` が `/etc/apexlang/config.json` と一致し、`database_login_verified` / `apex_account_password_verified` がtrueなら、その時刻に初期設定確認済み。WebでWorkspaceを作成させたり、同じ権限を再付与させたりしない。
4. `/home/opc/projects/apex-study` で `grok` を起動してアプリを作成する。Project OCIDとAPIキーは配備時に設定済みなので、利用者に質問しない。

**初期パスワードは、DB ADMIN・DB APEXLAB・APEX画面用APEXLABですべて同じ。RMで指定したADB ADMINパスワードを使う。** 実値は初期化完了・失敗時にVMから削除する。通常の設定・AGENTS.md・プロンプト・ログ・永続ファイルには含めない。SQLclの保存接続は作成しない。ADB ADMINパスワードは `/home/opc/.apexlang-secrets/` にも置かない。

DBの変更とインポートは対象ADBの解析スキーマ `APEXLAB` で実行する。起動時にDB認証をしたセッションでは、Grok Build が `adb-sql` にSQLclコマンドを標準入力で渡す。最初に読み取り専用の確認を行う。

```bash
adb-sql <<'SQL'
select user from dual;
@/opt/apexlang/verify-apex.sql
SQL
```

この接続で `APEXLANG_CONNECTED` と `APEXLAB` を確認したら、必要なDBセットアップ、接続ありの検証、インポートを続ける。別のセッションを使う場合は、SQLcl の `connmgr list` で対象のADBとユーザーに対応する保存接続を確認し、`connect -name <接続名>` を使う。Resource Manager のスタック変数や state の参照権限は、接続のために追加しない。

利用できる接続がなければ、利用者に開発ディレクトリで `grok` を起動し直し、端末のプロンプトにDBパスワードを入力するよう依頼する。APEXが手動で初期化された場合は `grok --db-session` で認証を指定する。アプリのソースを保持し、認証後は未実行の工程から再開する。パスワードは起動中のセッションで `adb-sql` が使う。チャットへの入力や、資格情報を扱う内部ファイルの読み取り・表示は行わない。

Workspace名・解析スキーマ名・APEX画面用ユーザー名は `APEXLAB` と確定している。これらの名前をユーザーへ質問しない。名前だけを根拠に、接続や初期設定まで完了したと判断しない。

`initialize_apex = false`、確認ファイルがない、またはADBが一致しない場合は、自動準備が確認できていないと報告する。ソース作成・構文検証は進められる。手動初期化が必要な場合はREADMEの手順を使い、可否確認だけでDBを変更しない。

再Applyは作成済みユーザーとWorkspaceを再利用する。既存パスワード・Workspace関連付けが異なる場合に削除・上書き・リセットはしない。READYは最後の検証記録であり、現在のブラウザログイン・アプリ動作の検証を意味しない。

## 設定値と実環境の状態を区別する

| 項目 | このプロジェクトの扱い |
| --- | --- |
| 解析スキーマ名 | `APEXLAB`。初回準備で作成・権限付与する対象。名前は聞き直さず、準備の完了は現在の環境の報告・実行結果で判断する |
| Workspace名 | `APEXLAB`。Ansibleの自動初期化で作成・検証。名前の質問は不要 |
| アプリalias | ユーザーの指定を使う。指定がなければ機能に合う未使用のaliasを選ぶ |
| 既存アプリ | 依頼と作業ディレクトリの実ファイルから特定する |
| SQLcl保存接続 | 配備では作成しない。ソース生成・接続不要の検証には不要 |
| DB接続とAPEXバージョン確認 | 現在の接続先での実行結果がある場合だけ確認済みとする |

過去の別ADB・別VMでの接続成功やアプリ生成を、現在の環境の完了状態として扱わない。
ADBのOCID・DB名は `/etc/apexlang/config.json` で確認し、過去ログのDB名を接続先へ流用しない。
Terraform/Ansibleは既定でAPEXLABのDBユーザー・Workspace・APEXユーザーまで作成する。アプリとSQLcl保存接続は作成しない。初期設定の実行結果は現在のADBと確認ファイルの照合で判断する。
`APEXLAB` という設定名を知っていることと、現在のADBにそのユーザーが作成済みであることを混同しない。

Workspace名を `なし`、`none` 等で埋めない。既定は実際に作成する `APEXLAB`。既存アプリの有効な設定は保持する。

## 環境とツール

| 項目 | 設定・確認先 |
| --- | --- |
| 実行ユーザー | `opc`。SQLclとGrok Buildはsudoで起動しない |
| VM | Oracle Linux 8 / x86_64、2 OCPU / 16 GB |
| DB | OCI Autonomous Database。APEXとORDSはADB側のマネージドサービス |
| DB構成 | `/etc/apexlang/config.json` の `adb_ocid`、`adb_name`、`region`、`auto_wallet` |
| SQL接続サービス | 設定ファイルの `adb_name` に `_low` を付ける |
| Wallet | `/home/opc/.adb/wallet.zip`。opc所有、0600。DBユーザーの作成やパスワード認証を代替しない |
| Grok BuildによるDB操作 | `grok` の起動時に認証し、Grok Build が `adb-sql` でSQLclを実行する |
| 手動の対話DB接続 | `adb-connect APEXLAB` |
| SQLcl | `/usr/local/bin/sql` → `/opt/apexlang/sqlcl`。構築時の指定は26.2.2.233.1901 |
| Java | `/usr/java/jdk-21`、JDK 21 |
| Grok Build | `grok` |
| `/apexlang` | `/home/opc/.agents/skills/apexlang/SKILL.md`。この環境の作成・反映手順 |
| Oracle公式の構文資料・補助ツール | `/home/opc/.local/share/oracle-skills/apex/`。`apexlang-router/SKILL.md` から対象バージョンの資料を選ぶ |
| シェル設定 | `/etc/profile.d/apexlang.sh`。LANG / LC_ALLは `en_US.UTF-8` |
| 構築状況 | `apexlang-status`、`/var/lib/apexlang/tool-versions.txt`、`/var/lib/apexlang/apex-ready.json` |
| APEXの入口 | Resource Managerの出力 `apex_url`、またはOCIコンソールのADB → APEX |
| スキル検査 | `/usr/bin/python3.11` |
| コンパイラ属性の照会 | `--compiler-oracle-home /opt/apexlang/sqlcl` |

Walletは通常AnsibleがInstance Principalで取得する。`auto_wallet=false` なら手動配置が必要だが、DB未接続のソース生成・検証は進められる。
`apexlang-status` のtools/wallet READYだけをDB認証・Workspace確認済みと解釈しない。apex READYは最後のDB/API検証記録で、アプリやブラウザの確認ではない。
VMへORDSを追加インストールする必要はない。
`apexlang format` がシステムの `python3` で失敗しても、`apex validate` と `/usr/bin/python3.11` のスキル検査が通ればソース工程は続ける。

## ソース作成の開始手順

1. このファイル、対象アプリの既存の指示・README・要件を読む。
2. Oracle公式のAPEXlang構文資料・補助ツールを利用する。アプリ作成・修正時の実行順と完了条件は、このファイルと環境専用の `/apexlang` スキルに従う。
3. 作業ディレクトリ内で `application.apx`、`pages/`、`deployments/default.json` の実在を確認する。既存アプリがあればユーザーの指定に従って使い、再生成しない。
4. 新規ならユーザーの要件からaliasと出力先を決め、同名のディレクトリやファイルがないことを確認して、下記のDB未接続の手順で生成する。
5. `.apx` を編集して接続不要の検証を実行する。保存接続がないことやプロンプトでWorkspace名が未指定であることを理由に、この工程を止めない。

VMのBashで実行する例（`studyapp` は選んだaliasへ置換する）：

```bash
source /etc/profile.d/apexlang.sh
cd /home/opc/projects/apex-study
if [ -e ./studyapp ] || [ -L ./studyapp ]; then
  echo 'studyapp already exists; inspect and edit it instead of generating over it.'
else
  sql -s -L /nolog <<'SQL'
apex generate -alias studyapp -dir ./studyapp
apex validate -input ./studyapp
exit
SQL
fi
```

`apex` はSQLcl内のコマンドであり、Bashで `apex` だけを実行しない。
`apex generate` は既存ファイルを上書きし得るため、生成先の事前確認を必須とし、`-force` を使わない。
パスに空白や特殊文字を含めず、ユーザーの文章をそのままSQLclコマンドへ埋め込まない。
SQLclの終了コードだけで成功と判断せず、生成ファイルの実在と検証出力の `Validation successful`、エラー・警告を確認する。

SQLcl 26.2.2でDB未接続の生成・検証を確認済み。接続がない旨と使用するAPEXlangバージョンの表示は、生成失敗を意味しない。
この場合、SQLclが対応するAPEXlangバージョンを使うため、ADB側APEXとの整合はインポート段階で別途確認する。
生成された `deployments/default.json` が空のJSONオブジェクトでも、構文検証を進められる。Workspaceを埋めるためだけにユーザーへ質問しない。
`.apex/apexlang.json` の `mmdVersion` を、検証エラーを回避する目的で変更しない。

スキルの既定手順がWorkspace名・保存接続・Live DB検証を要求しても、ソース作成と接続不要の検証では本プロジェクトの手順を優先する。
必須入力がないスキルの生成・Live DB用ツールを仮値で呼ばず、SQLclの `generate` / `validate` とスキルの構文資料を使う。
接続不要の検証成功をLive DB検証成功とは報告しない。

## 編集と検証

- 機能要件から画面・操作・ナビゲーションとデータモデルを整理して実装する。
- 既存テーブル・列・キーは提供DDLやメタデータで確認する。DBへ接続できなければ既存構造を推測しない。新規アプリ用のテーブル、ビュー、トリガー、パッケージ、権限、初期データは、それぞれDBセットアップSQLとして設計する。適用前は未適用と明示し、同じ依頼のDBセットアップ工程で適用する。
- アプリ内のSQL（リージョン・プロセス・検証・LOV・共有コンポーネント等）を確認し、参照する表、ビュー、パッケージ、権限その他の依存物と、それらを作成・投入するセットアップSQLを特定する。アプリ定義だけから既存DB構造を推測しない。
- 生成物・インストール済みスキル・SQLclヘルプで構文と属性を確認し、存在しないキーやAPEXlang構文を作らない。
- 既存の認証・認可設定やアプリを保持し、編集後に再検証する。
- APEXアプリを修正した際は、`apex import -input <アプリディレクトリ> -id <既存アプリID>` で対象のIDを明示し、既存アプリを更新する。IDは現在のWorkspaceと対象アプリで確認し、修正時にID未指定でインポートして別アプリを作成しない。
- パスワード、Walletの内容、秘密鍵、`OCI_GENAI_API_KEY` の内容を読み出してチャット・ソース・ログへ載せない。
- 日付項目、`appFormatMasks.date`、初期値、検証SQLの `to_date` は `YYYY-MM-DD` で揃える。
- 検証SQLでは日付項目を暗黙変換しない。

### 入力項目のラベルと値が重なる問題

カスタムCSSでフォームを再デザインする場合、`@/required-floating` や `@/optional-floating` のフローティングラベルを使うと、入力済みの値や選択リストの値とラベルが重なることがある。

- フォームを独自デザインにする場合、入力項目は原則 `@/optional-above` を使い、ラベルを入力欄の上に固定表示する。
- 優先度・状態などの選択リストも同じ方式に統一する。
- CSSだけでフローティングラベルの位置を補正しない。実行時のDOM構造やテーマCSSにより、セレクタが効かない場合がある。
- 必須制約はラベルテンプレートではなく、`validation { valueRequired: true }` で維持する。
- 編集後は、空欄時と値入力・選択後の両方をブラウザで確認する。

### モーダルフォームで登録しても一覧へ反映されない問題

APEXlangのモーダルフォームでは、ボタンの `databaseAction: insert` だけでは十分ではない。フォームの初期化・保存・ダイアログ終了を明示するプロセスが必要である。

フォームページには、次の3プロセスを必ず定義する。

```apexlang
process initialize-record (
    name: レコード初期化
    type: formInitialization
    formRegion: @form-region
    execution {
        sequence: 10
        point: beforeHeader
    }
)

process process-record (
    name: レコード保存
    type: formAutoRowProcessing
    formRegion: @form-region
    execution {
        sequence: 10
    }
    successMessage {
        successMessage: 保存しました。
    }
)

process close-dialog (
    name: ダイアログを閉じる
    type: closeDialog
    execution {
        sequence: 50
    }
    serverSideCondition {
        type: requestIsContainedInValue
        value: CREATE,SAVE,DELETE
    }
)
```

- `formAutoRowProcessing` がないと、保存成功のように見えてもDBへ登録・更新されない。
- `closeDialog` がないと、保存後に親画面の `apexafterclosedialog` が発火せず、一覧・サマリーが更新されない。
- 親画面では、モーダルを開くボタンまたはリンクが属するリージョンごとに `apexafterclosedialog` を監視し、一覧リージョンを `refresh` する。
- 新規登録ボタンと一覧内の編集リンクで親リージョンが異なる場合は、それぞれに更新用のDynamic Actionを定義する。
- 検証は `apex validate` だけで完了とせず、実際に「登録 → ダイアログが閉じる → 一覧に新規行が表示される」までブラウザで確認する。
- 編集ドロワーは、クラシック・レポートの列リンク、またはカレンダーの `settings.viewEditLink` で開く。
- Interactive Report の編集ボタン、リージョンの `link`、Interactive Report 列の `type: link` は使わない。
- 検索バー横の編集ボタンに置換文字列を付けても、選択行の主キーは渡らない。
- ブラウザでは、開いたドロワーに主キーと既存値が入っていることまで確認する。

編集後の検証はVMのBashからGrok Build自身が実行する：

```bash
sql -s -L /nolog <<'SQL'
apex validate -input /home/opc/projects/apex-study/studyapp
exit
SQL
```

対象パスを実際のアプリへ置換する。失敗したら原因を調べて修正し、再検証する。
DBオブジェクトの存在・権限・実際のAPEXバージョンとの整合・ブラウザ動作は、この検証だけでは確認できない。
完了報告には、実装した機能、DBセットアップの結果、インポートしたアプリのIDと実行URL、ブラウザで確認した操作を記載する。権限や認証などの理由で工程を実行できない場合は、完了した工程と続行に必要な情報や操作を示す。

## DBセットアップとアプリインポート

初回準備で確認した、現在のADBの開発用ユーザー・認証・Workspace・APEXバージョンを使う。準備済みという現在の環境の報告があれば、再作成・再付与を要求しない。
解析スキーマは `APEXLAB`。名前を質問し直さず、現在のADBの設定と整合することを確認する。
有効な保存接続がある場合はそれを利用できるが、この構築では保存接続を用意しない。
`adb-connect` は対話接続用であり、保存接続の代わりにはならない。共通パスワードは初期化時のみ渡し、完了後はVMに保存していない。
認証の準備が必要な間も、ソース生成・編集・接続不要の検証を進める。認証が済んだらDBセットアップとインポートを続ける。

DBユーザーの有無を管理者として確認する必要がある場合は、利用できる `ADMIN` 接続で読み取り専用SQLを実行する。`APEXLAB` で接続して作業できる場合はこの確認を省略する。確認SQL：

```sql
select username, account_status
from dba_users
where username = 'APEXLAB';
```

0行なら現在のADBにAPEXLABは存在しない。行があってもパスワードの正しさやログイン成功までは証明しない。
`ORA-01017` はユーザー名・パスワード・接続先・認証条件を確認するエラー。ログだけで「パスワード入力ミス」や「ユーザー不在」と断定しない。
`ORA-01045` はCREATE SESSION権限不足。01017と混同しない。
既存ユーザーを削除・再作成したり、パスワードを勝手に変更したりしない。必要な初回設定はDBセットアップの範囲で扱う。

開発用ユーザーで接続できたら `@/opt/apexlang/verify-apex.sql` でAPEX 26.1以上を確認する。
Workspace名は質問せず、既存設定・接続先から反映先を解決する。解決できなければインポートは実行せず理由を報告する。
Workspace名をユーザーに入力させないことと、APEXアプリの実行先Workspaceそのものが不要であることを混同しない。

対象が解決できたら、Grok Buildが次の順で実行する。アプリ内のSQLが必要とするDBオブジェクトを特定し、新規アプリ用のセットアップSQLがなければ依頼の範囲内で作成する。各コマンドには、確認済みのパスとオブジェクト名を指定する。

現在のADBを確認して、`adb-sql` または前述の保存接続を使う。検証・インポート・確認に同じSQLcl接続が必要な場合は、一連のコマンドをまとめて `adb-sql` の標準入力に渡す。各工程の出力を読み、検証が失敗した場合は修正してからインポートする。

DBセットアップが必要な場合は、解析スキーマで接続したSQLcl内で適用前の状態を確認する。対象名はアプリ内SQLとセットアップSQLから特定した名前へ置換する：

```sql
select object_name, object_type, status
from user_objects
where object_name in ('<TABLE_OR_VIEW_OR_TRIGGER_OR_PACKAGE>')
order by object_type, object_name;

select table_name
from user_tables
where table_name = '<TABLE_NAME>';
```

次に、DBセットアップSQLを適用する。テーブルだけでなく、ビュー、トリガー、パッケージ、必要な権限、初期データをこの工程で明示的に適用する。Supporting Objectsの自動適用に依存しない：

```sql
@/home/opc/projects/apex-study/db/studyapp/setup.sql
```

セットアップSQLはアプリディレクトリの外に置く。上記は例であり、実際には確認済みのセットアップSQLの絶対パスへ置換する。一意制約と同じ列へ、別の索引を作らない。複数アプリが `APEXLAB` を共有する場合、フォームの `whereClause` と行トリガーで所有者を `sys_context('APEX$SESSION','APP_USER')` に固定する。適用後、同じ対象を再照合し、オブジェクトが期待する型・`VALID` 状態であること、初期データが期待件数または識別子で存在すること、必要な権限が満たされることを確認する。例：

```sql
select object_name, object_type, status
from user_objects
where object_name in ('<TABLE_OR_VIEW_OR_TRIGGER_OR_PACKAGE>')
order by object_type, object_name;

select count(*) as initial_data_count
from <TABLE_NAME>;
```

DBセットアップの適用と照合が完了したら、同じSQLcl接続内でアプリを検証・インポートする。DBセットアップが不要なアプリも、接続先とWorkspaceを確認して検証・インポートに進む。新規アプリの場合は、`deployments/default.json` 等に別環境のアプリID・Workspace・解析スキーマが残っていないことと、対象Workspaceでエイリアスが未使用であることを確認する。次は初回の新規アプリ作成時の例：

```sql
apex validate -input /home/opc/projects/apex-study/studyapp -workspace APEXLAB
apex import -input /home/opc/projects/apex-study/studyapp -workspace APEXLAB -schema APEXLAB
```

既存アプリの修正時は、インポートに `-id` を必ず付ける。Grok Buildが現在のWorkspaceで確認した既存アプリIDとアプリディレクトリを指定して実行する：

```sql
apex import -input <アプリディレクトリ> -workspace APEXLAB -schema APEXLAB -id <既存アプリID>
```

検証成功後にインポートする。依頼されたアプリの実装に必要なDB変更と、そのアプリへのインポートは同じ依頼の中で実行する。依頼の対象外となるアプリやデータへの変更が必要なら、その変更の前に確認する。
部分適用・再実行では、初回専用のユーザー作成、権限初期化、表作成、初期データ投入等のスクリプトを安易に再実行しない。実行済みの状態、スクリプトの冪等性、影響範囲を確認し、必要な差分SQLだけを対象として明示してから適用する。
SQLclの `Import successful` と対象Workspaceのアプリ一覧を照合し、アプリIDとエイリアスを記録する。インポートでタイムアウトした場合も、再試行する前にアプリ一覧を確認する。作成済みの対象が見つかったら同じIDを指定して続ける。

## アプリの動作確認と完了条件

利用できるブラウザ操作ツールで実行URLを開く。認証が必要な場合は既存のログイン済みセッションを使うか、必要なログイン操作だけを利用者に依頼する。トップページと、依頼で追加・変更した主要操作を実行して結果まで確認する。登録フォームなら、テスト用のデータを保存し、それが一覧に表示されることを確認する。

問題が出たら原因を調べ、依頼の範囲内で修正し、同じアプリIDで再インポートして確認をやり直す。インポートと主要操作を確認できたら、アプリID・実行URL・確認した操作を報告する。ブラウザを操作できない、またはログインできない場合も、インポートとアプリIDの確認までは進める。その場合は、実行URLと未確認の操作を報告する。HTTP応答やログイン画面の表示だけでは操作確認にしない。

## アプリ用デモアカウントのパスワード管理

ユーザーがVM内テキストファイルでの保管を明示的に希望した場合に限り、アプリ用デモアカウントのランダムパスワードを次の方針で扱う。

- 保存先はGit管理外の `/home/opc/.apexlang-secrets/` 配下とする。
- ディレクトリは `0700`、パスワードファイルは `opc` 所有・`0600` とする。
- ランダム値は十分な長さで生成し、コマンド出力・Grok Buildのチャット・ソース・README・AGENTS.md・ログへ値そのものを出さない。
- Grok Buildはパスワードファイルの内容を読み出したり表示したりしない。値の確認はユーザーがVMの対話端末で行う。
- ファイルにはパスワードだけを保存し、ファイル名から対象アプリ・ユーザーを識別できるようにする。
- 既存のAPEXユーザーに対して `APEX_UTIL.CREATE_USER` を再実行してパスワード更新を試みない。重複時はWorkspace管理画面で対象ユーザーのパスワードを再設定・ロック解除する。
- パスワードの削除・ローテーションは、ユーザーから明示的な依頼があった場合にだけ行う。

## APEX URLとアプリURL

- `~/adb-connection.txt` の `APEX URL` を使う。この値は配備時に対象ADBから取得したもので、Resource Managerの `apex_url` 出力と同じ接続先を示す。
- ADBの公開APEX URLには `oraclecloudapps.com` を含む場合がある。
- アプリのフレンドリーURLは次の形式：
  `https://<apex-host>/ords/r/<workspace-lowercase>/<app-alias-lowercase>/<page-alias-lowercase>`
- APEX Builder／Workspace管理は `apex_url`（例: `/ords/apex`）から開く。アプリ実行URLのログイン画面にはユーザー管理メニューはない。

## Grok Buildの起動位置

この `AGENTS.md` がある `/home/opc/projects/apex-study` で `grok` を起動し、対象アプリの子ディレクトリを指定する。`grok inspect` でこのファイルがルール一覧に出ることを確認する。作業ディレクトリが未信頼で表示されない場合は、配備されたディレクトリと指示の内容を確認したうえで、そのディレクトリから `grok --trust` を起動する。
Gitのプロジェクトルートがない場合、子ディレクトリで起動しても親の `AGENTS.md` が自動で読まれるとは限らない。
子ディレクトリで起動する場合は指示の読み込みを確認し、既存の指示ファイルを上書きしない。

## 参考

- [Oracle SQLclのAPEXlangコマンド](https://docs.oracle.com/en/database/oracle/sql-developer-command-line/26.1/sqcug/apexlang.html)
- [Oracle SQLclのAPEXlangワークフロー](https://docs.oracle.com/en/database/oracle/sql-developer-command-line/26.1/sqcug/common-workflows.html)
- [Oracle APEXlangスキル](https://github.com/oracle/skills/tree/main/apex/apexlang)
- [ORA-01017](https://docs.oracle.com/en/error-help/db/ora-01017/)
- [ADBでのWorkspace作成](https://docs.oracle.com/en/cloud/paas/autonomous-database/serverless/adbsb/apex-create-workspace.html)
- [ADBのロール・権限](https://docs.oracle.com/en/cloud/paas/autonomous-database/serverless/adbsb/manage-users-privileges.html)
- [ADBで利用可能なAPEX管理API](https://docs.oracle.com/en/cloud/paas/autonomous-database/serverless/adbsb/apex-notes-autonomous.html)
- [Grok BuildのAGENTS.md読み込み規則](https://docs.grok.com/build/features/project-rules)
