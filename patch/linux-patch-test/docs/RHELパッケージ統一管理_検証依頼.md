# Google Cloud上のRHELパッケージ統一管理（閉域Yumサーバ）構成 検証依頼

> このドキュメントは、構成案の妥当性をAIに検証してもらうためのものです。
> 固有の情報（ホスト名・IPアドレス・顧客名・製品名など）は `<...>` でマスクしています。

---

## 1. 依頼内容

Google Cloud上の閉域システムで、RHELサーバのパッケージ（パッチ）を1台のYum管理サーバで集め、統一して配る標準的な構成指針をまとめたいと考えています。
以下の **2. 前提** と **3. 構成案（仮説）** について、**4. 検証してほしい論点** に答えてください。

- 実現できるか（できる／できない／条件付きでできる）と、その根拠を示してください（Red Hat、Google Cloudの公式ドキュメントなど）
- できない、またはリスクが大きい場合は、代わりの構成案を出してください
- 推測の部分と、確認済みの事実を分けて書いてください

---

## 2. 前提（環境）

### 2-1. 全体

| 項目 | 内容 |
|---|---|
| クラウド | Google Cloud（Compute Engine、IaaS） |
| リージョン | `<REGION>`（すべて単一ゾーン、シングル構成） |
| ネットワーク | 閉域。クライアントサーバはインターネットにも、Google CloudのRHUIにも直接出られない |
| Yum管理サーバだけ | RHUI（Google Cloudが提供するRed Hat Update Infrastructure）に接続できる前提（経路は要確認：外部IP／Cloud NAT／プロキシなど） |
| RHELのライセンス形態 | Google Cloudの従量課金RHELイメージ（PAYG）。RHUIでパッケージを取得する。Red Hatのサブスクリプション（subscription-manager／CDN）やSatelliteは使っていない |
| 参考 | 別のクラウド環境（Azure）で同じ仕組みの実績があり、設計書の一部（RHEL10のリポジトリ定義など）はそこから流用している |

### 2-2. サーバ一覧（マスク済み）

| 役割 | OS | 備考 |
|---|---|---|
| Yum管理サーバ（`<YUM_HOST>`／`<YUM_IP>`） | **RHEL 8.8** | httpdでリポジトリを公開。現状はシステムディスク300GBのみで、データディスクなし |
| 中継サーバA（監視製品） | RHEL 8.8 | クライアント |
| 中継サーバB（セキュリティ製品） | RHEL 8.8 | クライアント |
| 構成管理サーバ（Ansible） | **RHEL 10.2** | クライアント |
| 将来追加するサーバ | RHEL 9.x | 予定 |
| その他 | Windows Server 2022 | 別途WSUSで管理（対象外） |

### 2-3. Yum管理サーバの設計（現状）

| 項目 | 設定 |
|---|---|
| 公開ディレクトリ | `/repo`（httpdのDocumentRoot）の下に `/repo/RHEL8`、`/repo/RHEL9`、`/repo/RHEL10` |
| httpd | `ServerName <YUM_IP>:80`、`DocumentRoot /repo`、Options Indexes FollowSymLinks／Require all granted |
| /etc/yum.conf | gpgcheck=1、installonly_limit=3、best=True、skip_if_unavailable=False、ip_resolve=4 |
| RHEL8用のrepo定義 | `/etc/yum.repos.d/rh-cloud.repo`（RHUIの標準定義。baseos・appstream・codeready-builder・highavailability・supplementaryのrpms／debug／sourceをすべてenabled=1） |
| RHEL9用のrepo定義 | `/etc/yum.repos.d/rh9-rh-cloud.repo`（`rhui-rhel-9-for-$basearch-*`。baseos・appstreamは有効、codeready・supplementaryは無効） |
| RHEL10用のrepo定義 | `/etc/yum.repos.d/rh10-rh-cloud.repo`（`rhui-rhel-10-for-x86_64-*-eus-rhui-*`。**EUS**のリポジトリ名で、すべてenabled=1。他クラウド環境から流用） |
| 同期方法 | 未記載（`dnf reposync`を使う想定） |

---

## 3. 構成案（仮説）

### 仮説A：RHEL8.8のYum管理サーバ1台で、複数バージョンのパッケージを集める
- Yum管理サーバはRHEL 8.8で構築する
- **RHEL 10.2のGPG鍵**（とRHEL10のrepo定義）をYum管理サーバに置けば、RHEL8とRHEL10の両方のリポジトリから、RHEL8.8のサーバ上でパッケージを集められる（`dnf reposync`）と考えている
- 将来はRHEL9も同じやり方で追加する

### 仮説B：クライアントはYum管理サーバだけを参照する
- 各クライアントには、Yum管理サーバをリポジトリとするrepo定義を置く（例：`baseurl=http://<YUM_IP>/RHEL8/...`）
- 標準のrepo定義（RHUIの`rh-cloud.repo`、Googleの`google-cloud.repo`）は**無効化**（enabled=0）する
- これだけで閉域内のパッケージ更新が成り立つと考えている

---

## 4. 検証してほしい論点

### 4-1. 仮説Aについて（最重要）
1. RHUIからパッケージを取得するときのアクセス制御（認証）は、何で行われているか。RHUIクライアントのパッケージが入れる**TLSクライアント証明書（エンタイトルメント）**か、**GPG鍵**か
   - ※こちらの見立て（未検証）：GPG鍵はパッケージ署名の検証にしか使わず、リポジトリにアクセスできるかどうかはクライアント証明書で決まる。そのため、GPG鍵を転送してもアクセス権の問題は解決しない可能性がある
2. Google CloudのRHUIで、**RHEL8インスタンスの証明書を使ってRHEL9／RHEL10のリポジトリにアクセスできるか**。証明書はメジャーバージョンごとか、OSをまたいで使えるか
3. RHEL10用のrepo定義を、RHEL8に向けて変換して使えるか。具体的には次の扱い
   - RHUIのエンドポイントとクライアント証明書のパス（`sslclientcert`／`sslclientkey`／`sslcacert`）
   - `$releasever`（RHEL8上では「8」に展開される）、`$basearch`
   - RHEL10のRHUIクライアントパッケージ（証明書）をRHEL8に入れることは技術的にできるか、規約上許されるか
4. RHEL10の署名鍵（`RPM-GPG-KEY-redhat-release`。新しい鍵が加わっていればそれも）で署名されたパッケージを、RHEL8のrpm／dnfで検証・同期できるか
5. RHEL10のリポジトリについて
   - Google Cloudの標準（PAYG）RHEL10イメージで、**EUSリポジトリ（`*-eus-rhui-*`）は使えるか**。非EUSの正しいリポジトリIDは何か
   - EUSを使う場合、`$releasever`の固定（例：10.2）が必要か
6. 仮説Aが成り立たない場合の代わりの案と、それぞれの長所・短所
   - 例：バージョンごとに同期用インスタンスを立てる／同期専用の一時インスタンスで取得して、Yum管理サーバに転送する／Satelliteを使う／Red Hatサブスクリプション（CDN）で`--releasever`を指定して同期する
7. 従量課金（PAYG）のRHUIで取得したパッケージを、閉域内の別のPAYGインスタンスに配ることについて、ライセンス・規約上の注意点はあるか

### 4-2. 仮説Bについて
1. クライアント側で、標準のrepo定義を無効化する正しい方法
   - `enabled=0`にする／repoファイルを消す／RHUIクライアントパッケージを外す、のどれがよいか。OSを更新したときにrepoファイルが上書きされて再び有効にならないか
   - `google-cloud.repo`（google-compute-engine、google-cloud-sdk）の扱い。ゲスト環境のパッケージ更新をどうするか
2. ローカルリポジトリの定義は、**リポジトリ（baseos、appstreamなど）ごとにbaseurlを分ける**必要があるか（reposyncがrepoidごとにサブディレクトリとrepodataを作る点との関係）
3. 独自のrepo定義を標準のrepoファイル（例：google-cloud.repo）に追記するのは問題があるか。専用ファイルにすべきか
4. gpgcheck=1で使うときの`gpgkey`の指定方法
5. カーネルの更新方針（`exclude=kernel*`にするかどうか）の考え方

### 4-3. 同期・運用について
1. RHEL8のAppStreamのモジュールメタデータ（modules.yaml）を残すために、`dnf reposync --download-metadata`は必須か。`createrepo`で作り直すと何が問題になるか
2. 同期するリポジトリの推奨範囲（baseos、appstreamだけで足りるか。codeready-builder、supplementary、highavailability、debug、sourceは必要か）
   - highavailabilityは通常のRHUIでアクセスできるか。`skip_if_unavailable=False`のとき同期全体が失敗しないか
3. 容量の見積もりの考え方（`--newest-only`にした場合と、旧版も残す場合）。データディスクを分けるべきか
4. httpd周りで必要な設定（`<Directory "/repo">`、SELinuxの`httpd_sys_content_t`、firewalld、Google CloudのVPCファイアウォール、アクセス元の制限）
5. 同期の自動化（cron／systemd timer）、失敗の検知、クライアントへの配布との関係（WSUSの承認サイクルとの整合）

---

## 5. 答えの形式（希望）

1. 論点ごとに次の表にまとめてください。

| 論点No | 結論（できる／できない／条件付き） | 根拠（公式ドキュメントのURLなど） | 確度（確認済み／推測） | 補足・代わりの案 |
|---|---|---|---|---|

2. 最後に「Google Cloud上で、RHEL 8／9／10の混在環境を閉域で統一管理するときの推奨構成」を、構成図（テキストで可）と設定例（サーバ側の同期コマンド、クライアント側のrepoファイル）付きで示してください。
