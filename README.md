[![Deploy to Oracle Cloud](https://oci-resourcemanager-plugin.plugins.oci.oraclecloud.com/latest/deploy-to-oracle-cloud.svg)](https://cloud.oracle.com/resourcemanager/stacks/create?zipUrl=https%3A%2F%2Fgithub.com%2Fkazuitox%2Foci-apex-dev-grok-build%2Freleases%2Flatest%2Fdownload%2Foci-apex-dev-grok-build.zip)

# Grok Buildで開発するOCI APEXlangラボ環境の構築

## 概要

このスタックは、Grok Build で Oracle APEX アプリを開発する環境を OCI 上に構築します。開発 VM で `grok` を起動し、アプリの要件を伝えると、APEXlang のソースを生成・編集できます。SQLcl でソースを検証し、Autonomous Database（ADB）にインポートしたアプリをブラウザで確認できます。

Resource Manager でデプロイすると、Grok Build と SQLcl を備えた Oracle Linux VM、APEX 付きの ADB、接続用のネットワークが作られます。既定では APEX の開発用ワークスペースも作成します。Grok 4.7 の推論に使うプロジェクトと API キーは Chicago リージョンの OCI Generative AI に作成します。

デプロイには、OCI Generative AI を利用できる有償 OCI テナンシが必要です。

## 構成

| 対象 | 作成する内容 |
| --- | --- |
| 開発VM | VM.Standard.E4.Flex または VM.Standard.E5.Flex / **2 OCPU・16 GB** / Oracle Linux 8.10 x86_64 / 公開IPv4 |
| Boot Volume | 50 GB、Balanced（10 VPU/GB） |
| ADB | Autonomous Database Serverless、Transaction Processing。**有料2 ECPU・20 GB**、LICENSE_INCLUDED、CPU/Storage自動拡張は無効。26ai（19cも選択可） |
| VCN | 既定10.60.0.0/16、VM用Public Subnet 10.60.0.0/24、RM用Private Subnet 10.60.1.0/24 |
| ネットワーク | Internet Gateway、Route Table、専用Security List、Resource Manager Private Endpoint |
| Wallet取得用IAM（任意） | 開発VMに当該ADBのWallet取得だけを許可するポリシー。作成APIはホームリージョンへ送信 |
| OCI Generative AI | 選択した既存コンパートメントに IAM ポリシー、Chicago の Project と API キーを配置 |
| VMのツール | Oracle JDK 21 x86_64、SQLcl 26.2.2.233.1901、Grok Build CLI、Node.js 22、Git、Python 3.11、OCI SDK |
| VM構成処理 | Ansible Core 2.19.8をVM上で実行。タスク進捗とPLAY RECAPをRMのApplyログへ表示 |
| APEX初期設定 | 既定でAnsibleがDBユーザー・Workspace・APEX画面用ユーザーを `APEXLAB` で作成。初期パスワードはRMのADB ADMINと同じ |
| APEXスキル | `/apexlang` にこの環境の開発手順を登録。Oracle公式の構文資料・補助ツールは別途配備 |

ADB付属のAPEX/ORDSを使用します。別のDBサーバーやORDSサーバーは作成しません。VMはCLI用で、GUI/VNCサーバーは導入しません。

```mermaid
flowchart LR
    R[Resource Manager Apply] --> P[RM Private Endpoint]
    P -->|SSH 22 / VMのプライベートIP| V
    C[指定CIDRのPC] -->|SSH 22 / Internet Gateway| V[OL8 x86_64 VM\n2 OCPU / 16 GB]
    C -->|HTTPS 443 / ADB ACL| A[ADB Serverless\nAPEX / Database Actions]
    C -->|mTLS 1522 + Wallet / ADB ACL| A
    V -->|SQLcl mTLS 1522| I[Internet Gateway]
    I -->|VM公開IP /32をADB ACLで許可| A
    V -->|HTTPS 443| O[OCI Generative AI / 配布サイト]
```

ADBは公開エンドポイントです。ADBのアクセス制御リスト（ACL）へ、入力した外部接続元CIDRと **VMの公開IPv4 /32** を設定します。`0.0.0.0/0` を指定した場合、ACLはこのCIDRのみになります。VMからADBへの通信はInternet Gatewayを経由します。VMを置換して公開IPが変わった場合も、接続元を限定していれば同じApplyでADB ACLを更新します。ADBアクセスの可否はVMのSecurity Listだけでなく、このADB側ACLでも制御します。

公開サブネットの同じルート表にInternet Gatewayと「All Services」宛てService Gatewayは併用できないため、Service Gatewayは作成しません。[Oracleの既知のネットワーク制約](https://docs.oracle.com/en-us/iaas/Content/Network/Reference/known_issues_for_networking.htm)

| 通信 | 許可 |
| --- | --- |
| RM Private Endpoint → VM | RM専用サブネットからVMへのTCP 22。Endpoint側の送信先はVMのプライベートIP /32のみ |
| 外部 → VM | 入力したIPv4 CIDRからのTCP 22のみ |
| 外部 → ADB | 入力したIPv4 CIDR。HTTPS 443およびmTLS 1522。DB接続にはWalletとDB認証も必要 |
| VM → ADB | TCP 1522の送信を許可。送信先は動的なADB公開エンドポイントに対応するため0.0.0.0/0。ADB側ACLは通常VM公開IP /32も許可し、接続元に0.0.0.0/0を指定した場合は全IPv4を許可。HTTPSは共通443ルールで許可 |
| VM → 外部 | TCP 80/443。OSパッケージ、ツール、GitHub、OCI API、OCI Generative AIへの通信 |
| VM → OCIローカルサービス | 169.254.169.254へのDNS UDP/TCP 53、NTP UDP 123 |
| その他のVM着信 | Path MTU Discovery用ICMP Type 3 Code 4のみ、送信元を限定せず許可 |

Security Listはstatefulです。ADB用ポートをVMの着信ルールに追加する必要はありません。VCNのデフォルトSecurity Listはこのサブネットへ関連付けません。

## 料金と前提

ADBは有料のTransaction Processing（2 ECPU・20 GB）で作成します。OCI Generative AIの推論には、モデルと利用量に応じた料金が別途発生します。[ADBのECPU・ストレージ設定](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/autonomous-compute-models.html)

VM・ADB・VCNは指定リージョン、Generative AIのProjectとAPIキーはChicagoに作成します。すべてスタックで選択した既存コンパートメントを使います。IAMポリシーの管理APIはホームリージョンへ送り、ホームリージョンはリージョン購読情報から自動取得します。[OCIのIAMとホームリージョン](https://docs.oracle.com/en-us/iaas/Content/Identity/Tasks/managingregions.htm)

APEXlangには**APEX 26.1以降**が必要です。ADB上のAPEXバージョンをTerraformから任意に固定・更新することはできないため、作成後に付属のSQLで確認します。ADBのDBバージョン26aiとAPEXのバージョンは別です。[SQLclのAPEXlang前提条件](https://docs.oracle.com/en/database/oracle/sql-developer-command-line/26.1/sqcug/prerequisites-apexlang.html)

DBバージョンの提供状況は配置リージョンで確認してください。26aiを選べない場合は、提供されている19cを選び、そのADBのAPEXが26.1以降であることを確認してください。[ADB作成時のバージョンとリージョン条件](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/autonomous-provision.html)

Oracle JDK 21はOCIの `ol8_oci_included` リポジトリから `jdk-21-headless` をdnfで導入します。Javaの参照先はRPMが管理する `/usr/java/jdk-21` です。以前のtar.gz版を導入したVMでも、再ApplyでRPM版へ切り替えます。旧 `/opt/apexlang/jdk` は削除しません。

SQLclはx86_64のJDKで実行します。Grok Buildは公式インストーラーでLinux x86_64版をopcとして導入し、Apply時にバージョンを確認します。[Grok Build公式手順](https://docs.grok.com/build/overview)

## Resource Managerでのデプロイ

1. スタックの作成画面を開く前に、OCI コンソール上部で Compute・ADB の配置リージョンを選びます。大阪に配置する場合は `ap-osaka-1` を選びます。Grok Build の推論用に、テナンシの Chicago（`us-chicago-1`）へのサブスクリプションも必要です。
2. README 冒頭の **Deploy to Oracle Cloud** ボタンでスタックの作成画面を開きます。ボタンは最新の GitHub リリースから `oci-apex-dev-grok-build.zip` を取得します。作成画面の「名前」は編集できます。手動でアップロードする場合は `python3 scripts/build_zip.py` を実行し、`dist/oci-apex-dev-grok-build.zip` を使います。
3. Terraform は 1.5.x を選びます。作業ディレクトリの選択が表示される場合は、ZIP のルートを選びます。
4. 既存のコンパートメントと開発VMの可用性ドメインを選びます。「Computeシェイプ」で E4 または E5 を選び、シェイプに対応する標準 Oracle Linux 8.10 x86_64 イメージを選びます。`Administrators` グループに属さない実行者は、[デプロイ担当者向けの IAM ポリシー](#administrators-グループに属さない場合の-iam-ポリシー)を事前に付与してもらいます。
5. **Plan**で確認し、**Apply**します。ApplyログにAnsibleのTASKとPLAY RECAPが表示されます。VMのセットアップ後、TerraformがこのVM用の API キーを確認し、推論権限を作成します。

既存の A1 スタックを更新する場合は、x86_64 のイメージを指定し直してください。開発VMの作業ファイルを退避し、適用前に Plan で VM とブート・ボリュームへの影響を確認してください。

### Folderを選択する場合

作業ディレクトリ `APEXlang` をそのまま選ぶと、ローカル検証で生成された `.terraform` が含まれ、Resource Managerが `An invalid .terraform directory was found in this folder` と表示する場合があります。`.gitignore` はResource Managerのフォルダアップロードには適用されません。

Folder を使う場合は、ZIP を空のフォルダへ展開し、展開先の `schema.yaml` と `.tf` ファイルが直下にあるフォルダを選んでください。

`.terraform/` はローカル実行用キャッシュなのでアップロードしません。一方、`.terraform.lock.hcl` はプロバイダーのバージョン・チェックサムを固定する別のファイルで、配布物に含めています。

| 入力 | 指定内容 |
| --- | --- |
| Compute・ADB の配置リージョン | OCI コンソール上部で選択。VM、ADB、ネットワーク、Resource Manager の Private Endpoint に共通。Grok Build の推論先は Chicago 固定 |
| 開発VMの可用性ドメイン | 配置リージョンの一覧から希望のシェイプに空きがある AD を指定。Plan／Apply の出力 `deployment_availability_domain` で確認できます。 |
| Computeシェイプ | `VM.Standard.E4.Flex`（既定）または `VM.Standard.E5.Flex`。どちらも **2 OCPU・16 GB** 固定 |
| コンパートメント | ネットワーク、VM、ADB、Generative AI Project・API キーを配置する既存コンパートメント |
| 名前接頭辞（Prefix） | 既定 `apexlang`。ADBの自動名にも使用。IAMポリシー名にはスタックごとに異なる識別子を付加。既存スタックの更新では維持 |
| イメージ | 選択したシェイプに対応する **Oracle提供の標準Oracle Linux 8.10 x86_64 / UEK7** |
| SSH公開鍵 | 例：`ssh-ed25519 AAAA...`。秘密鍵は入力しない |
| 許可CIDR | ご自宅・会社等のグローバルIPv4 CIDR。複数はカンマ区切り。例示の `203.0.113.10/32` は実際の接続元に置換 |
| ADB名を自動生成する | **既定は有効**。Prefixの英数字部分の先頭最大6文字＋8桁のランダム値で生成 |
| 固定データベース名 | 自動生成を無効にした場合のみ使用。**同一テナンシ・同一リージョン全体で一意**の名前。別コンパートメントのADBとも重複不可 |
| 共通の初期パスワード | ADMINとAPEXLABで共用。12〜30文字、大文字・小文字・数字を含む。二重引用符・制御文字・`admin`・`apexlab`は不可 |
| Wallet自動取得IAM | 通常は有効。対象コンパートメントにIAMポリシーを作成できない場合は無効にして手動配置 |
| APEX自動初期化 | 既定は有効。APEXLABのDBユーザー・Workspace・APEXユーザーを作成し、共通パスワードを設定。手動Walletの場合は無効にする |

接続元CIDRの入力は必須で、IPv6と不正なCIDRを拒否します。`0.0.0.0/0` も指定でき、その場合はVMのSSH（TCP 22）とADBの公開エンドポイントを全IPv4からアクセス可能にします。検証後は接続元を絞ったCIDRへ戻し、Plan/ApplyでSecurity ListとADB ACLを更新してください。自宅等のグローバルIPが変わった場合も、同様にスタック変数を更新してください。

**既存スタックで旧エラー文言が出る場合**：変数だけでなく、スタックのTerraform構成が旧版です。同じスタックを「編集」し、構成ソースの「.Zipファイル」へ `dist/oci-apex-dev-grok-build.zip` をアップロードして保存してください。ZIPは最新のソースから `python3 scripts/build_zip.py` で再生成します。変数を `0.0.0.0/0` に更新した後、Planで変更内容を確認してApplyします。スタックを新規作成するとTerraform stateが別になるため、既存環境の変更には同じスタックを使用してください。[Oracleのスタック構成更新手順](https://docs.oracle.com/en-us/iaas/Content/ResourceManager/Tasks/update-stack-tf-config.htm)

イメージのOCIDは選択した値に固定します。次回Apply時に「最新イメージ」が変わったという理由だけでVMが置換されることを防ぎます。フォームで候補が表示されない場合は、コンパートメントのイメージ参照権限と、選択したリージョン・シェイプに対応するOL8イメージを確認してください。

### Administrators グループに属さない場合の IAM ポリシー

Resource Manager でスタックを作成し、Plan・Apply・Destroy を実行する担当者には、スタックとジョブの操作権限に加え、Terraform が作成・参照・削除する OCI リソースの権限が必要です。以下は、スタックと作成先リソースを同じ既存の専用コンパートメントに置く場合の例です。テナンシ管理者がデプロイ担当者を専用の IAM グループに追加し、ホームリージョンのルートコンパートメントでポリシーを作成します。`<DEPLOYER_GROUP_OCID>` と `<LAB_COMPARTMENT_OCID>` は、それぞれそのグループと作成先コンパートメントの実際の OCID に置き換えてください。 [Resource Manager の権限](https://docs.oracle.com/en-us/iaas/Content/Security/Reference/resourcemanager_security.htm)・[OCI IAM ポリシー構文](https://docs.oracle.com/en-us/iaas/Content/Identity/Concepts/policysyntax.htm)

```text
Allow group id <DEPLOYER_GROUP_OCID> to inspect tenancies in tenancy
Allow group id <DEPLOYER_GROUP_OCID> to inspect compartments in tenancy
Allow group id <DEPLOYER_GROUP_OCID> to read app-catalog-listing in tenancy

Allow group id <DEPLOYER_GROUP_OCID> to manage orm-stacks in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to manage orm-jobs in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to manage orm-private-endpoints in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to read orm-work-requests in compartment id <LAB_COMPARTMENT_OCID>

Allow group id <DEPLOYER_GROUP_OCID> to manage instances in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to read instance-images in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to use volumes in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to inspect volume-attachments in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to manage virtual-network-family in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to manage autonomous-databases in compartment id <LAB_COMPARTMENT_OCID>

Allow group id <DEPLOYER_GROUP_OCID> to manage policies in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to manage generative-ai-project in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to read generative-ai-work-request in compartment id <LAB_COMPARTMENT_OCID>
Allow group id <DEPLOYER_GROUP_OCID> to inspect generative-ai-apikey in compartment id <LAB_COMPARTMENT_OCID>
```

- **テナンシでの参照**は、リージョン購読、コンパートメントと可用性ドメインの選択、Compute 起動時のイメージカタログ参照に使います。 [IAM の権限一覧](https://docs.oracle.com/en-us/iaas/Content/Identity/Reference/iampolicyreference.htm)・[Compute の権限](https://docs.oracle.com/en-us/iaas/Content/Identity/Reference/corepolicyreference.htm)
- **スタックとインフラの管理**は、Resource Manager のジョブ実行、Private Endpoint の作成完了待ちと到達可能 IP の取得、VM・ブート・ボリューム・VCN・ADB の構成に使います。スタックを別のコンパートメントに置く場合は、`orm-stacks` と `orm-jobs` の付与先をスタックのコンパートメントにします。Private Endpoint はこの構成では VCN 側のコンパートメントに作成します。 [Resource Manager の API 権限](https://docs.oracle.com/en-us/iaas/Content/Identity/policyreference/resourcemanagerpolicyreference.htm)・[ADB の IAM ポリシー](https://docs.oracle.com/en/cloud/paas/autonomous-database/serverless/adbsb/autonomous-database-iam-policies.html)
- **Generative AI** では、担当者が Chicago の Project を作成・管理し、作業リクエストで完了を確認します。担当者の API キー権限は一覧取得です。キーの発行・更新・削除は開発 VM のインスタンスプリンシパルが担当し、推論時の Responses API は発行した API キーの権限で呼び出します。 [Project の権限](https://docs.oracle.com/en-us/iaas/Content/generative-ai/project-permissions.htm)・[作業リクエストの権限](https://docs.oracle.com/en-us/iaas/Content/generative-ai/work-request-permissions.htm)・[API キーの権限](https://docs.oracle.com/en-us/iaas/Content/generative-ai/api-key-permissions.htm)

`manage policies` は、Terraform が開発 VM と Grok 用 API キーに権限を付与するために必要です。Wallet 自動取得を無効にしても、Grok 側の IAM ポリシーは作成します。この権限で対象コンパートメントに付く他のポリシーも編集できるため、専用コンパートメントで委任してください。組織のルールで委任できない場合は、権限を持つ担当者が Apply・Destroy を実行します。 [ポリシーのアタッチ先と管理権限](https://docs.oracle.com/en-us/iaas/Content/Identity/policieshow/Policy_Attachment.htm)

**デプロイ後に開発環境だけを使う利用者**は、許可済みの接続元から `opc` に SSH する鍵と、DB・APEX にログインする `APEXLAB` の認証情報を使います。VM での `grok` 起動に利用者個人の OCI IAM 権限や Generative AI API キーの発行は不要です。Resource Manager のジョブや state は DB の初期パスワードなどの機密情報にアクセスできるため、デプロイ担当者に参照を限定し、利用者には VM の接続先と APEX URL を共有します。 [Resource Manager の state へのアクセス](https://docs.oracle.com/en-us/iaas/Content/Security/Reference/resourcemanager_security.htm)

### ADB名の自動生成と固定名

表示名と接続用の内部名を分けています。Prefixが `apexlang`、生成値が `3f82c901` の例：

| 用途 | 名前 |
| --- | --- |
| OCIコンソールの表示名 | **`APEXLANG-3F82C901`** |
| DB内部名・SQL接続 | `APEXLA3F82C901` |
| SQLclのサービス | `apexla3f82c901_low` |

DB内部名にはハイフンを使用できないため英数字のみとし、表示名にはPrefix全体とハイフンを使います。[OracleのDB命名条件](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/autonomous-provision.html)

ランダム値は `random_id.adb_suffix` としてTerraform stateに保存します。通常のPlan/Applyで毎回生成し直すことはありません。同じPrefixでも新しいstateでは別の値が生成され、衝突の可能性を小さくします。値が必ず一意になる保証ではありません。stateを失うと同じ名前を再現できないため、復旧時も既存スタックのstateを維持してください。[HashiCorp Random Providerのstate保持仕様](https://registry.terraform.io/providers/hashicorp/random/latest/docs)

表示名は **`adb_display_name`**、内部名はResource Managerの出力 **`adb_database_name`**、SQLclの接続サービスは **`adb_low_service`** で確認できます。生成した名前をADB、VM内の設定、SQLclサービス名に共通で使用します。自動生成が有効な場合、`adb_name` の固定値は使用しません。

固定名を使う場合は、`generate_adb_name = false` とし、`adb_name` に未使用のDB名を指定してください。自動生成の切り替えやPrefixの変更はDB名を変えるため、作成後は設定を維持します。

IAMポリシー名にはPrefixに加え、Terraform stateにあるSSH公開鍵から算出した識別子を使用します。複数スタックで同じPrefixを使ってもポリシー名を区別し、同じスタックの再Applyでは同じ名前を使います。旧構成で固定名のポリシーを作成済みの場合は、Planでスタック管理下のポリシーを新しい名前に置き換えます。

### Resource ManagerからのAnsible実行

参考リポジトリ [oci-hpc-trial-pack](https://github.com/kazuitox/oci-hpc-trial-pack/blob/master/controller.tf) のように、Terraformの `file` と `remote-exec` でPlaybookをVMへ転送して実行します。AnsibleはVM上でlocalhostに対して動くため、追加の管理VMは不要です。

Resource Manager Private Endpointのreachable IP経由でVMのプライベートIPへ接続します。VMへの公開SSHは入力CIDRに限定したままで、RM用にインターネット全体からのSSHを開く必要はありません。[OracleのPrivate Remote Exec](https://docs.oracle.com/en-us/iaas/Content/ResourceManager/Tasks/private-endpoints.htm)

処理順は、VM作成 → ADB・Wallet取得IAMの準備 → Private Endpoint経由の接続 → 最小限のOS初期化待ち → Ansible導入 → Playbook実行です。cloud-initはOSのSSHアクセス設定だけに使い、SQLclやGrok Build等の導入はAnsibleの個別タスクに分けています。

Ansible起動前に `glibc-langpack-en` を導入し、実行プロセスの `LANG` と `LC_ALL` を `en_US.UTF-8` に設定します。`locale charmap` が `UTF-8` であることを確認し、結果をApplyログへ表示します。AnsibleはUTF-8のロケールを必須とするため、`LC_ALL=C` では起動できません。[Oracle Linuxのロケール設定](https://docs.oracle.com/en-us/iaas/oracle-linux/systemd/systemd-systemd-utilities.htm)

1.4.6では、対話シェルでも `LANG=en_US.UTF-8` と `LC_ALL=en_US.UTF-8` を既定にします。`/etc/profile.d/apexlang.sh` に設定し、opcの `~/.bashrc` の末尾にもAnsible管理の `APEXLANG LOCALE` ブロックを配置します。既存の `.bashrc` は保持し、再Applyでもブロックは重複しません。新しいSSHログインや対話Bashで有効になり、起動済みのセッションでは `source /etc/profile.d/apexlang.sh` を実行して反映できます。

Applyログには次のようなタスク名が表示されます（表示例）。

```text
TASK [Install OS packages]
TASK [Install Oracle JDK 21 headless from the OCI repository]
TASK [Make SQLcl distribution readable by development users]
TASK [Install Grok Build CLI as opc]
TASK [Prepare the APEX application workspace]
TASK [Seed Grok Build project instructions without overwriting user edits]
TASK [Verify installed tool versions]
TASK [Verify SQLcl starts and executes commands as opc]
TASK [Acquire this database wallet with bounded retries]
TASK [Verify wallet service and ADB TCP 1522 reachability]
PLAY RECAP
localhost : ok=... changed=... unreachable=0 failed=0
```

標準出力はRMログとVMの `/var/log/apexlang-ansible.log` に保存します。パッケージダウンロード中は、同じタスク名のまましばらく待つことがあります。Ansibleの失敗コードやタイムアウトはApplyへ伝えます。`tee` の成功でエラーを隠しません。

SQLcl 26.2.2の公式ZIPには、一般ユーザーが読めない `0640` のJARが含まれます。rootで展開したままではopcが本体クラスを読み込めないため、SQLcl配布ディレクトリに `u=rwX,go=rX` を設定します。通常のJARは `0644`、起動スクリプトとディレクトリは `0755` になり、所有者はrootのままです。この権限変更の対象はSQLcl配布ファイルだけです。

SQLclのバージョン確認はopcで行い、さらに同じユーザーで `/nolog` による起動・`prompt`・`exit` を確認します。60秒以内に正常終了して `APEXLANG_SQLCL_READY` が出力された場合のみツールをREADYにします。この確認ではDBへログインしません。

構成処理はVMとは別の `terraform_data.configure` で管理しています。失敗後は原因を解消して同じスタックを再Applyすると構成処理を再試行します。Playbook・ヘルパー・DB設定・Grok Buildバージョンの変更時も再実行します。成功済みの同じ設定で意図的に再実行する場合は、Terraformの入力変数 `provision_revision` を `2` などへ変更します。VMの再作成は不要です。

### SSH鍵とIAM権限

VM作成時にユーザーの公開鍵と、Terraformが生成したRM用のED25519公開鍵を登録します。生成した秘密鍵はTerraformのSSH接続で使います。**生成鍵はTerraform stateに保存されます。** スタック変数・stateへのアクセス権を限定してください。

デプロイ担当者の OCI 権限は [IAM ポリシー例](#administrators-グループに属さない場合の-iam-ポリシー)を参照してください。

Wallet取得用のIAMポリシーは、**開発VMのOCID**、**当該ADBのOCID**、**GenerateAutonomousDatabaseWallet操作**を一致条件にします。対象VMをポリシーで直接指定するため、動的グループの作成は不要です。Wallet取得はIAM反映待ちを考慮して30秒間隔で最大120回再試行し、成功しない場合はApplyを失敗させます。ZIP形式やWallet内容の検証に失敗した場合は、再試行せずApplyを失敗させます。[OCIのIAM条件変数](https://docs.oracle.com/en-us/iaas/Content/Identity/policyreference/policyreference_topic-General_Variables_for_All_Requests.htm)

WalletのHTTPレスポンスは `iter_content()` で読み、HTTPのgzip/deflate圧縮を解除したデータをZIPとして検証します。受信サイズの上限はHTTP圧縮を解除した後の16 MiBです。圧縮を解除せず `raw.stream(..., decode_content=False)` で読むと、有効なWalletでも `BadZipFile` になる場合があります。[Requestsのストリーム読み取り仕様](https://requests.readthedocs.io/en/latest/user/quickstart/#raw-response-content)

リトライ回数だけでは原因を判断できないため、Wallet取得に限り、各回の失敗段階・例外の種類・HTTPステータス・OCIエラーコードをRMログへ表示します。例外本文やWalletパスワードは表示しません。以下は表示例で、特定のエラーが発生することを意味しません。

```text
WALLET RETRY: stage=generate_wallet error=ServiceError http_status=404 code=NotAuthorizedOrNotFound
```

`stage=instance_principal` はVMの認証情報取得、`generate_wallet` はWallet生成APIの呼び出し、`download_wallet` はレスポンスの読み取り、`validate_wallet` はZIP形式・内容の検証、`local` は設定読み込みやファイル保存などを示します。401/403/404は認証・権限・対象ADBを確認し、429/5xxはサービス側の一時的な制限・障害も確認してください。HTTPステータスが `None` の場合は例外の種類も確認します。

旧構成でWallet取得用の動的グループを作成済みのスタックでは、Planにそのグループの削除とIAMポリシーの更新が表示されます。動的グループの上限でApplyが停止したスタックは、修正版のZIPに構成を差し替え、同じスタックでPlan／Applyを再実行します。

## 作成後の確認

**通常の構成では、今回のApplyジョブの成功とAnsibleの `PLAY RECAP` により、ツール導入・Wallet取得・ADBのTCP 1522到達を確認できます。** 初期化状況を確認するためだけのVMログインは不要です。RM出力の `provisioning_status` も参照できますが、過去の出力が残る場合があるため、今回のジョブの成否を基準にしてください。

1.5.0ではRMのApply中にAPEX初期設定と接続確認まで実行します。ソース生成・接続不要の検証そのものはDBログインなしでも実行できます。共通の初期パスワードは初期化中のみVMへ渡し、完了・失敗時に一時ファイルを削除します。

```bash
ssh -i /path/to/private_key opc@<VM_PUBLIC_IP>
adb-connect ADMIN
```

詳細調査が必要なときだけVMで `apexlang-status` または `sudo tail -n 100 /var/log/apexlang-ansible.log` を使用します。すでに開いているSSHセッションでは `source /etc/profile.d/apexlang.sh` でPATHを反映します。

`adb-connect` で `ClassNotFoundException: oracle.dbtools.raptor.scriptrunner.cmdline.SqlCli` が出る場合、まず `ls -l /opt/apexlang/sqlcl/lib/dbtools-sqlcl.jar` で権限を確認します。`root root` の `-rw-r-----` であれば、以下をopcのSSHセッションから実行してSQLcl配布ファイルの権限を修正できます。

```bash
sudo chmod -R u=rwX,go=rX /opt/apexlang/sqlcl
LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8 /usr/local/bin/sql -s -L /nolog <<'SQL'
prompt APEXLANG_SQLCL_READY
exit
SQL
```

`APEXLANG_SQLCL_READY` が表示されたら `adb-connect ADMIN` を再実行します。`sudo` は権限変更にだけ使用し、SQLclや `adb-connect` はopcで実行してください。

Walletは `/home/opc/.adb/wallet.zip`（opc所有、0600）へ保存します。API取得時のWalletパスワードは実行中に生成し、永続化しません。手動で更新する場合は `sudo apexlang-fetch-wallet --force` を使用できます。

### IAM作成を無効にした場合

`create_wallet_iam = false` と `initialize_apex = false` を指定します。

ADBのOCI ConsoleでDB接続 → インスタンスWalletをダウンロードし、指定CIDRの端末から転送します。ファイル名中の `<ADB_NAME>` は出力 `adb_database_name` の値に置換してください。

```bash
scp -i /path/to/private_key Wallet_<ADB_NAME>.zip opc@<VM_PUBLIC_IP>:/home/opc/
ssh -i /path/to/private_key opc@<VM_PUBLIC_IP>
sudo apexlang-fetch-wallet --from-file /home/opc/Wallet_<ADB_NAME>.zip
unlink /home/opc/Wallet_<ADB_NAME>.zip
apexlang-status
```

この場合、Applyの成功はツール導入までを示し、Wallet・ADB接続のタスクはスキップします。ツール導入と手動Wallet配置の両方を確認してください。外部PCから直接SQL接続する場合も、Consoleから取得したWalletと指定CIDRの接続元を使用します。

## APEXlangを使い始める

### 初回準備からアプリ作成までの順序

1. **RMでデプロイ**し、Applyの成功を確認する。既定の `initialize_apex = true` では下記のDB・APEX初期設定も完了してから成功になります。
2. VM に `opc` で SSH し、[開発ディレクトリで `grok --db-session` を起動](#grok-buildへ渡す作業ディレクトリとagentsmd)します。端末のプロンプトで DB ユーザー `APEXLAB` のパスワードを1回入力すると、そのセッション中は Grok Build が `adb-sql` で DB を操作できます。
3. **`/apexlang` でアプリの要件を伝える**。Grok Build がソースを生成・検証し、必要な SQL を適用してアプリをインポートします。DB へ接続せずに作業する場合は `grok --no-db-session` を使えます。
4. Grok Build がアプリの実行URLを確認し、利用できるブラウザ操作ツールで主要機能を試します。

| 用途 | ユーザー・Workspace | 初期パスワード |
| --- | --- | --- |
| ADB管理 | DBユーザー `ADMIN` | RMで入力する `adb_admin_password` |
| SQLcl・アプリの解析スキーマ | DBユーザー `APEXLAB` | 同じパスワード |
| APEX画面の開発・管理 | Workspace `APEXLAB` / ユーザー `APEXLAB` | 同じパスワード |

RMの入力は共通パスワード1つです。APEXLABにも使用するため、12〜30文字、大文字・小文字・数字を含み、二重引用符・制御文字・`admin`・`apexlab`を含まない値を指定します。ADBとAPEXで有効なパスワードポリシーに合わない場合は該当タスクで停止し、ポリシーを弱めません。APEXアカウントの初回パスワード変更要求は無効にし、入力したパスワードで使い始められるようにします。

RM出力 `apex_url` のWorkspaceログイン画面では、Workspace名とユーザー名の両方に `APEXLAB` を指定します。SQLclではVMのBashから `adb-connect APEXLAB` を実行し、同じパスワードを対話入力します。これらの名前やパスワードの実値をGrok Buildへのプロンプトに入力する必要はありません。

### AnsibleによるAPEX初期設定

SQLcl・Wallet・TCP 1522の確認後に、VM上で以下を順番に実行します。

| RMで確認できる工程 | 処理・検証 |
| --- | --- |
| `preflight` | ADMIN認証、APEX管理ロール、APEX 26.1以上の確認 |
| `schema` | APEXLAB作成、CREATE SESSION・DWROLE付与、DATAのquota unlimited |
| `workspace` | Workspace APEXLAB作成、解析スキーマAPEXLABとの関連付け確認 |
| `account` | APEX画面用APEXLAB作成、管理者権限・共通パスワードのAPI検証 |
| `verify` | 共通パスワードでAPEXLABへ実際にDB接続し、権限・quota・Workspaceの可視性を確認 |

作成済みの対象は再利用し、不足する権限・容量設定を補います。既存のパスワードやWorkspaceの関連付けは勝手に変更せず、不一致ならApplyを失敗させます。同じ値で再Applyしたときに、ユーザーやWorkspaceを削除して作り直す処理はありません。ADMINパスワードを変更して再Applyしても、APEXLABの既存パスワードを自動変更する機能ではありません。新規環境の初期設定を対象とし、旧版VMへの移行処理は含みません。

検証成功後に `/var/lib/apexlang/apex-ready.json` を記録します。ADB OCID・DB名・スキーマ・Workspace・ユーザー名・確認時刻を含み、パスワードは含みません。`apexlang-status` とGrok Buildは `/etc/apexlang/config.json` の接続先と照合します。これは記録時点のDB/API検証であり、ブラウザログインや作成アプリの動作確認とは別です。

実装は `playbooks/apex.yml`、`playbooks/apex-step.yml`、`vm/bootstrap-apex.py`、`sql/bootstrap-*.sql` です。Ansibleの秘密入力を扱うタスクは `no_log: true`、SQLclへのSQLは標準入力で渡します。SQLclの生出力はログへ転送せず、工程名・成否・ORA/PLS/SP2番号だけを報告します。パスワードは別ファイルでSSH転送し、root限定の `/run` 一時領域へ移して利用後に削除します。SQLclの一時ホームも通常のopcホームから分離して削除します。異常な電源断・強制終了では通常の終了処理が動かない場合があるため、転送先も0700/0600で制限します。ADMINパスワードはTerraform stateに含まれます。

エラー時は同じRMスタックのログで停止工程と番号を確認します。SQLエラー・成功マーカー欠落・タイムアウトは失敗になります。作成後の接続確認が失敗した場合もApplyを成功扱いしません。

| 番号 | 確認対象 |
| --- | --- |
| ORA-01017 | 現在のADB・ユーザー・入力パスワード。既存APEXLABとADMINのパスワードが異なる場合も含む |
| ORA-20041 | ADBのAPEXが26.1以上か |
| ORA-20042 | 既存APEXLABがロック・期限切れでないか |
| ORA-20043 | Workspace APEXLABにスキーマAPEXLABが関連付けられているか |
| ORA-20044 | ADMINセッションのAPEX_ADMINISTRATOR_ROLE |
| ORA-20045 / 20046 | 既存APEXユーザーの管理者権限／パスワード一致 |
| ORA-20047〜20051 | 接続先ユーザー・CREATE SESSION・DWROLE・DATA quota・Workspace可視性 |

自動初期化を使わない場合だけ `initialize_apex = false` にします。`create_wallet_iam = false` の手動Wallet構成では、自動初期化も無効にする必要があります。以降の手動準備手順はこの場合だけ使用してください。

[OracleのADB Workspaceスクリプト作成例](https://blogs.oracle.com/apex/how-to-script-workspace-provisioning-on-oracle-autonomous-database)、[ADBで利用できるAPEX管理API](https://docs.oracle.com/en/cloud/paas/autonomous-database/serverless/adbsb/apex-notes-autonomous.html)、[APEXアカウント作成API](https://docs.oracle.com/en/database/oracle/apex/26.1/aeapi/CREATE_USER-Procedure.html)

### Grok Buildへ渡す作業ディレクトリとAGENTS.md

Ansible が `/home/opc/projects/apex-study` と、その中の `AGENTS.md` を opc 所有で配置します。ホーム直下の `~/apex-study` からも同じ作業ディレクトリに移動できます。配布元は [apex-study/AGENTS.md](apex-study/AGENTS.md) です。

`/apexlang` には、アプリの実装から DB 反映・動作確認までを実行する、この環境専用のスキルを登録します。Oracle公式の構文資料・補助ツールは `~/.local/share/oracle-skills/apex/` にあり、`apexlang-router` が APEX 26.1・26.2 の資料を選びます。既存スタックに反映する場合は構成 ZIP を更新して Plan・Apply し、Grok Build を起動し直してください。VM で `readlink ~/.agents/skills/apexlang` を実行すると、リンク先 `/opt/apexlang/skills/apexlang` を確認できます。

起動時に入力した DB パスワードはセッションのメモリーに保持します。`adb-sql` が `APEXLAB` で接続する間だけ使い、保存接続は作成しません。ブラウザ操作ツールやアプリのログインが利用できる場合は、Grok Build がインポート後に画面操作を試します。

`~/adb-connection.txt` には、今回の ADB のリージョン、DB 名、OCID、SQLcl の接続コマンド、TNS サービス名、Wallet の場所、APEX と Database Actions の URL が入ります。APEX 自動初期化を有効にした場合は Workspace と開発用ユーザーも記載します。SQLcl は `adb-connect APEXLAB` または `adb-connect ADMIN` で起動し、パスワードは端末のプロンプトで入力します。

1.5.0ではAPEXLABの初期設定をAnsibleで実行します。準備完了は現在のADBに対応する `apex-ready.json` とApply結果で確認し、別環境の成功を流用しません。アプリ・SQLcl保存接続は作成しません。既存アプリは実ファイルで判断します。

**Grok Build自身によるひな形生成・構文検証は `sql -L /nolog` で行えます。Workspace名、パスワード、SQLcl保存接続はこの工程では不要です。** Workspaceは初回準備で作成し、反映先は既存設定・DB接続先から解決します。初回準備で手動接続に成功しても、Grok Buildが再利用できる保存接続が作られるわけではありません。DB反映の認証や対象を解決できない場合は、その工程を未実行として報告します。

初回準備が済んだら、VM の端末で次のコマンドを実行してください。

```bash
cd ~/projects/apex-study
grok --db-session
```

端末のプロンプトに `APEXLAB` の DB パスワードを入力してから、`/apexlang` で作りたいアプリを伝えてください。パスワードは Grok Build のチャットに入力しません。

```text
/apexlang アプリのエイリアスを studyapp にして、タスクを登録・一覧表示・編集できるアプリを作成してください。ADB へのインポートと動作確認まで進めてください。
```

既に生成したアプリがあれば「対象は `/home/opc/projects/apex-study/testapp`」のように指定します。Grok Buildは実ファイルがある場合に既存アプリを使い、なければDB未接続で新規生成します。`testapp` は配備時に作成されるものではありません。

Grok Buildは **AGENTS.mdを置いた `apex-study` で起動** してください。`grok inspect` のルール一覧で `AGENTS.md` を確認できます。作業ディレクトリが未信頼で表示されない場合は、配備された場所と指示の内容を確認してから、そのディレクトリで `grok --trust` を起動してください。Gitのプロジェクトルートがない場合、子ディレクトリからの起動では親の `AGENTS.md` を読み込めないことがあります。 [Grok Buildのルール読み込み](https://docs.grok.com/build/features/project-rules)・[プロジェクトの信頼設定](https://docs.grok.com/build/features/hooks)

再Apply時は既存のAGENTS.mdと作成済みアプリを保持します。AGENTS.mdをVM上で編集しても上書きしません。そのため、配布元のAGENTS.mdを更新しても既存ファイルには自動反映されません。Terraform転送と配布ZIPに含めるのは `apex-study/AGENTS.md` だけで、この配下にローカルで作成したアプリや資格情報は含めません。

### 自動初期化を無効にした場合の手動Workspace・スキーマ準備

`initialize_apex = false` の場合だけ行います。先にResource Manager出力の `apex_url` からAPEX管理画面を開き、WorkspaceとDatabase User `APEXLAB` を作成・関連付けてください。新規Database Userのパスワードを設定します。その後、VMのBashでADMINとして現在のADBへ接続します。

```bash
adb-connect ADMIN
```

ADMINのDBパスワードはSQLclのプロンプトで入力します。シェルの引数や履歴には含めません。接続後、次を実行します。APEXLABが存在することが前提です。

```sql
grant create session to APEXLAB;
grant dwrole to APEXLAB;
alter user APEXLAB quota unlimited on data;

select privilege
from dba_sys_privs
where grantee = 'APEXLAB'
  and privilege = 'CREATE SESSION';

select granted_role, default_role
from dba_role_privs
where grantee = 'APEXLAB'
  and granted_role = 'DWROLE';

select tablespace_name, max_bytes
from dba_ts_quotas
where username = 'APEXLAB'
  and tablespace_name = 'DATA';

exit
```

確認結果はCREATE SESSION、DWROLE、DATA表領域のMAX_BYTES=-1（上限なし）です。DWROLEにもCREATE SESSIONが含まれますが、直接付与することで `DBA_SYS_PRIVS` の対象ユーザーの行として確認できます。DWROLEだけでは容量割当は設定されません。UNLIMITEDはユーザーのDATA利用上限を外す設定で、ADBのストレージ容量を増やす指定ではありません。上限を設ける場合は `quota 500M on data` 等へ変更できます。[ADBのロール・権限](https://docs.oracle.com/en/cloud/paas/autonomous-database/serverless/adbsb/manage-users-privileges.html)

次にVMのBashで開発用ユーザーとして接続します。

```bash
adb-connect APEXLAB
```

入力するのは、APEX画面で新規Database Userに設定した **APEXLABのパスワード** です。SQLcl内で確認します。

```sql
show user
@/opt/apexlang/verify-apex.sql
exit
```

APEX 26.1未満ならそのADBへのインポートは進めず、ADBでのAPEX提供状況を確認してください。ソースの検証で使用したAPEXlangバージョンとの整合も確認します。

APEXにログインするWorkspaceユーザーと、SQLclで使うDatabase Userは役割が異なります。アプリ開発にはWorkspaceへ割り当てた**Database User**で接続します。手動設定では、これらの操作でパスワードを対話入力します。自動初期化が有効なら、初期パスワードはRMのADMINパスワードと共通です。[ADBでのWorkspace作成](https://docs.oracle.com/en/cloud/paas/autonomous-database/serverless/adbsb/apex-create-workspace.html)

作成したDatabase Userで `ORA-01045` が出る場合は、ADMIN接続のSQLclから `GRANT CREATE SESSION TO APEXLAB;` を実行し、開発用ユーザーで接続し直します。`APEXLAB` は実際のDatabase User名へ置換します。Workspace名・Database User名は別々に確認してください。

`ORA-01017` の場合は、ユーザー名・パスワード・接続先・認証条件を確認します。Wallet取得成功は開発用ユーザーの存在や認証を保証しません。現在のADBへADMINで接続し、次の読み取り専用SQLでユーザーの存在と状態を確認できます。0行ならそのADBにAPEXLABはありません。行があってもパスワードの正しさは別途確認が必要です。[OracleのORA-01017解説](https://docs.oracle.com/en/error-help/db/ora-01017/)

```sql
select username, account_status
from dba_users
where username = 'APEXLAB';
```

### 手動でVMのSQLclからWorkspaceを作成する場合

既定の自動初期化では以下のAPI処理も実行済みなので、手動で重ねて実行しません。Workspace作成はGUIだけに限定されません。ADBでは `APEX_INSTANCE_ADMIN.ADD_WORKSPACE` が利用可能で、VMの `adb-connect ADMIN` から呼び出せます。実処理はADB上で行われ、VMへのAPEX/ORDS追加導入は不要です。[ADBで利用可能なAPEX管理API](https://docs.oracle.com/en/cloud/paas/autonomous-database/serverless/adbsb/apex-notes-autonomous.html)

以下は **Database User APEXLABが既にあり、同名Workspaceはまだない場合** の例です。スキーマの作成・権限付与は前段で別途行います。Workspace名をAPEXLABとする例であり、現在の環境に存在するという意味ではありません。GUIで作成済みなら重ねて実行しません。

```sql
begin
  apex_instance_admin.add_workspace(
    p_workspace          => 'APEXLAB',
    p_primary_schema     => 'APEXLAB',
    p_additional_schemas => null
  );
end;
/
commit;
```

このAPIはWorkspaceを指定スキーマに関連付ける処理です。DBユーザーの作成や、APEX画面へログインする開発者アカウントの準備は別に扱います。[ADD_WORKSPACE API](https://docs.oracle.com/en/database/oracle/apex/26.1/aeapi/ADD_WORKSPACE-Procedure.html)

### Grok Buildの自動設定と動作確認

Grok Build は Chicago の OCI Generative AI Responses API で `xai.grok-4.7` を呼び出します。OCI Generative AI は推論リクエストを xAI へ転送します。 [Oracle の Grok 4.7 モデル情報](https://docs.oracle.com/en-us/iaas/Content/generative-ai/x-ai-grok-4-7.htm)

ツール実行の承認モードは、`~/.grok/config.toml` の `[ui]` に `permission_mode = "always-approve"` を初期値として設定します。`permission_mode` を設定済みの場合は、その値を使います。 [Grok Build の承認モード](https://docs.grok.com/build/features/permissions)

1. ApplyでTerraformが選択した既存コンパートメントにProjectを作成します。Ansibleから起動するVM上のヘルパーがインスタンスプリンシパルでAPIキーを発行し、Grok BuildにProject OCIDを設定します。Terraformはキーのメタデータからこのスタックのキーを特定し、そのキーのOCIDにResponses APIの権限を付けます。[OracleのAPIキー権限設定](https://docs.oracle.com/en-us/iaas/Content/generative-ai/add-api-permission.htm)
2. VMに `opc` でSSHして `grok` を実行します。標準の `~/.grok/config.toml` に `grok-4.7` を1件登録します。推論レベルの初期値は `high` で、起動後に Grok Build 内で変更できます。構成を更新したVMでは、以前に自動登録した推論レベル別のモデル項目が削除されます。[Grok Buildのモデル設定](https://docs.grok.com/build/settings/reference)
3. Applyで取得したAPIキーの実値はVMの `opc` 専用ファイル（権限 `0600`）に保持します。`grok` の起動時に読み込み、起動する CLI の環境にだけ `OCI_GENAI_API_KEY` を設定します。有効期限後の起動時は、同じAPIキーのシークレットを再生成します。Terraform state、RMの出力・ログ、Grok Buildの `config.toml` には実値を含めません。
4. `grok` での起動に対応する前にデプロイしたVMでは、`apex-grok` で同じキーを使って起動できます。既存スタックにも反映する場合は、同じスタックの構成ZIPを更新してPlan・Applyし、再度SSHでログインしてください。

#### 以前のスタックで専用の子コンパートメントを作成済みの場合

旧構成でTerraformが管理している `oci_identity_compartment.grok` は、この構成へ更新するとPlanで削除対象になります。子コンパートメントを残す場合は、最後に実行したApplyまたはImportジョブの詳細から最新stateを取得します。失敗したApplyで作成されたリソースもstateに含まれていることを確認してください。stateを安全なローカルディレクトリにバックアップし、コピーに対して `terraform state rm -state=terraform.tfstate oci_identity_compartment.grok` を実行します。変更後のstateを同じスタックへImportしてから構成ZIPを更新し、Planで子コンパートメントの削除が計画されていないことと、Projectの配置先を確認します。[Resource Managerのジョブstate取得](https://docs.oracle.com/en-us/iaas/Content/ResourceManager/Tasks/get-job-tf-state.htm)・[stateのImport](https://docs.oracle.com/en-us/iaas/Content/ResourceManager/Tasks/create-job-import.htm)

Oracle公式スキルは 2026年12月14日に確認した `main` のコミットに固定しています。`~/.local/share/oracle-skills/apex/` に、バージョン選択、26.1・26.2 用の構文資料とサンプル、共通のコンパイル・デプロイスキルを配備します。取得コミットはApplyログと `/var/lib/apexlang/oracle-skills-commit.txt` に記録します。 [Oracle公式の固定コミット](https://github.com/oracle/skills/tree/ee12fa7d60f6cfd4ec67dc60656a85bde451096a/apex)

### 旧版 1.5.1 のスキル取得エラーと復旧

2026-09-22にOracle公式 `oracle/skills` をGitHub APIとGitで確認したところ、既定ブランチは `add-mle-javascript-skill-to-index`（`4e91e91590124502af8255d05594319445e9f39a`）で、このブランチには `apex/apexlang/SKILL.md` がありませんでした。`main` の [b94ccf4dec34b27859c2378fa71ba2bad884f2fe](https://github.com/oracle/skills/commit/b94ccf4dec34b27859c2378fa71ba2bad884f2fe) には存在します。既定ブランチの変更日時と、ユーザーの失敗したVMが取得したコミットは未確認です。

旧設定はブランチ未指定のため既定ブランチを取得し、`Require the APEXlang skill` で停止する状態を、実際の公開リポジトリとローカルのAnsibleで再現しました。1.5.1では `provisioning.tf` の `oracle_skills_revision` を上記の確認済みコミットに固定しています。Gitの `version` と `refspec` に同じSHAを指定し、既定ブランチの変更や `main` の更新から取得内容を切り離します。

取得処理は `update: true` とし、すでに別ブランチを取得した浅いcloneからも固定コミットを取得・checkoutします。`force: false` のため、追跡対象ファイルに利用者の編集がある場合は上書きせず停止します。その場合は変更内容を確認・保全してから再実行してください。将来スキルを更新する場合は、新しいコミットの内容と配置を確認して `oracle_skills_revision` を変更し、配布ZIPを再作成します。

今回のエラーから復旧する手順：

1. 同じResource ManagerスタックのTerraform構成を、1.5.1の配布ZIPで更新します。
2. 既存のリージョン・イメージ・DB名等の設定を維持します。
3. PlanでVM・ADBの削除や置換がないことを確認します。変更した構成とファイルのハッシュにより、`terraform_data.configure` の再実行が検出されます。
4. Applyし、`Oracle APEXlang skills: requested=..., checked_out=...`、スキル確認の成功、後続のWallet・APEX初期化の結果を確認します。

この修正の確認は、ローカルのGit・Ansibleによる取得・復旧テストです。修正版のApply、Wallet取得、APEX初期化の完走は別途確認が必要です。

### 記事の開発フローへ進む

VM上で、DBへ接続せずにソース作成を開始できます。以下は新規の `studyapp` を生成する例です。同名のディレクトリ・ファイルが存在する場合は生成せず、その内容を確認して編集してください。

```bash
cd ~/projects/apex-study
sql -L /nolog
```

SQLcl内でスターターを作成します。

```sql
apex generate -alias studyapp -dir ./studyapp
apex validate -input ./studyapp
exit
```

SQLcl 26.2.2を使ったローカル検証では、DB未接続でひな形が生成され、`Validation successful` を確認しました。使用されたAPEXlangバージョンは `26.1.0+3102`、`deployments/default.json` は空のJSONオブジェクトでした。ADBの実バージョン確認やDB接続を伴う検証とは区別します。[SQLclのAPEXlangコマンド](https://docs.oracle.com/en/database/oracle/sql-developer-command-line/26.1/sqcug/apexlang.html)

生成物を確認し、親の `/home/opc/projects/apex-study` でGrok Buildを起動して対象アプリを指定します。Grok Buildがこの生成・検証操作を実行しても構いません。Workspace名や保存済みSQLcl接続がないために、手動DB接続を要求して止める必要はありません。

編集後も `sql -L /nolog` から `apex validate` で検証します。ADBへ反映する段階では、初回準備で確認したAPEXLAB・Workspaceを使い、`~/projects/apex-study` から `adb-connect APEXLAB` で接続して次を実行します。接続先が変わっていないことと、APEXLABで接続できることが前提です。

```sql
apex validate -input ./studyapp
apex import -input ./studyapp
```

生成・検証・インポートの詳細は[Oracle公式SQLclワークフロー](https://docs.oracle.com/en/database/oracle/sql-developer-command-line/26.1/sqcug/common-workflows.html)を参照してください。Grok Buildによる無人DB変更に使う資格情報やSQLcl保存接続は、このインフラ構築では作成しません。

## 運用と削除

- **秘密情報**：共通パスワードはTerraformのsensitive変数ですが、Resource Managerのstateには含まれます。初期化中だけVMへ渡し、通常の設定・AGENTS.md・RM出力には実値を含めません。スタック変数・state・ジョブの参照権限を限定してください。VMのuser-dataにはDBパスワード、OCI Generative AI APIキー、Wallet本体を含めません。
- **ソフトウェア更新**：SQLclとOCI SDK、OCI Providerはソースで固定。JDKはOCIの `ol8_oci_included` リポジトリから `dnf install jdk-21-headless` で導入し、Node.jsはOL8の22ストリーム、Oracleスキルは `oracle_skills_revision` のコミットに固定、Grok Buildは選択バージョンです。確認したバージョンとスキルのコミットをApplyログ・VM内の記録へ残します。
- **構築後の再Apply**：構成やPlaybookの変更でAnsibleが再実行され、設定・ヘルパー・Grok Build等を反映します。JDKはdnfで導入状態を確認し、導入済みなら再利用します。Javaの更新は `dnf update jdk-21-headless` で行えます。導入済みのSQLclは再利用し、バージョンを確認します。同じ設定の再実行は `provision_revision` を変更します。
- **A1容量不足**：`Out of host capacity` は別ADを選択してPlan/Applyするか、容量の空きを待ちます。別AD・別イメージへの変更はVM置換になるため、Planで確認してください。
- **Wallet取得失敗**：Applyログで失敗タスクを確認し、IAM反映、対象ADB OCIDに対するWallet取得権限、稼働状態、Internet Gateway経路とHTTPS送信を確認して再Applyします。例外全文やWalletパスワードはログへ出しません。
- **IAMポリシー名の重複**：旧構成で `PolicyAlreadyExists` が出た場合は、修正版のZIPに差し替え、同じスタックでPlan／Applyします。既存の同名ポリシーを取り込む手順は不要です。
- **ADBへの接続失敗**：`1522`への送信ルール、Internet Gatewayルート、VMの現在の公開IP /32を含むADB ACL、Wallet、DBユーザー名を確認します。APEXの403等ではブラウザの接続元グローバルIPとACLを確認します。

### 環境の削除

1. 必要な DB データと VM 内の開発ファイルを保存します。後で削除する Grok 用 API キーの OCID は、Apply の出力 `grok_api_key_id` で確認できます。旧構成では、IAM の `*-grok-key` ポリシーの `request.principal.id` で確認できます。
2. 旧構成のスタックでは、同じスタックを編集して修正版の構成 ZIP をアップロードします。`Run apply` のチェックを外して保存し、**Destroy** を実行します。Destroy は OCI API で VM、Boot Volume、ADB、ネットワーク、IAM ポリシー、Generative AI Project などを削除します。VM への SSH は不要です。選択済みの既存コンパートメントは残ります。スタックのレコードを削除する場合は、Destroy の成功を確認してから実行します。 [スタックのTerraform構成を更新する手順](https://docs.oracle.com/en-us/iaas/Content/ResourceManager/Tasks/update-stack-tf-config.htm)
3. VM で発行した API キーは残るため、Chicago リージョンの **Generative AI → API keys** で、控えた OCID のキーを削除します。Destroy でスタックのキー専用 IAM ポリシーも削除されます。 [Generative AI APIキーの削除手順](https://docs.oracle.com/en-us/iaas/Content/generative-ai/delete-api-key.htm)

## ソースとローカル検証

```text
versions.tf / .terraform.lock.hcl    TerraformとOCI / Random / TLS Provider
variables.tf / schema.yaml          入力とResource Managerフォーム
data.tf                             ホームリージョン・イメージの確認
naming.tf                           ADBの自動命名と固定名の切り替え
network.tf / database.tf            ネットワーク・ADB ACL
compute.tf / iam.tf                 VM・Wallet取得用IAM
generative_ai.tf                    Generative AI Project・API キー・IAM
provisioning.tf                     RM Private Endpoint・SSH接続・同期実行
playbooks/                          Ansibleによる導入・設定・検証
scripts/run-ansible.sh               OS初期化待ち・Ansible起動・終了コード伝播
vm/                                 Wallet取得・接続・ネットワーク確認ヘルパー
sql/                                APEX初期設定・接続・権限・バージョン確認
apex-study/AGENTS.md                 アプリ作成用ディレクトリのGrok Build向け案内
scripts/build_zip.py                 許可リスト方式のZIP作成
tests/                              OCIへ接続しないローカル検証
```

ZIPの再生成：

```bash
python3 scripts/build_zip.py
```

`.terraform`、state、実値のtfvars、秘密鍵、Wallet、Git管理情報はZIPに含めません。検証の実行方法と実施結果は `tests/README.md` を参照してください。修正版の実環境でのPlan/Apply、OL8 x86_64でのAnsible実行、ADB接続、APEXアプリの生成・インポートは未検証です。

## 参考資料

- [元のQiita記事](https://qiita.com/ssfujita/items/68bb52511e97222f5b0b)
- [Oracle APEX公式スキル](https://github.com/oracle/skills)
- [公開サブネットからInternet Gateway経由でADBへ接続する構成](https://docs.oracle.com/en/cloud/foundation/cloud_architecture/network/autonomous.html)
- [Internet GatewayとService Gatewayのルート制約](https://docs.oracle.com/en-us/iaas/Content/Network/Reference/known_issues_for_networking.htm)
- [ADBのIAM Policy](https://docs.oracle.com/en-us/iaas/autonomous-database-serverless/doc/autonomous-database-iam-policies.html)
- [Resource Managerのschema.yaml](https://docs.oracle.com/en-us/iaas/Content/ResourceManager/Concepts/terraformconfigresourcemanager_topic-schema.htm)
- [Oracle Linux 8のNode.js 22パッケージ](https://linux.oracle.com/errata/ELSA-2026-105066.html)
