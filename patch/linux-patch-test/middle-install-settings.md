# ミドルウェアをクライアントに入れるための Yum サーバ／クライアントの設定

- 作成日: 2026-12-18
- 対象のパッケージ: httpd、squid、crond（cronie）、rsyslog、datadog-agent、ds_agent、podman
- 対象の VM: Yum サーバ（RHEL 8.10）、クライアント RHEL 8.10、クライアント RHEL 10.2 EUS（すべて x86_64）
- 確認の方法: 稼働中の検証環境で、**読み取りだけ**のコマンドを実行した（`dnf repoquery`、`dnf module list`、`rpm -q`、`curl -I` など）。インストールもダウンロードもしていない
- 表記: **確認済み**＝実機で確かめた、**推測**／**要確認**＝実機では確かめていない（各社の資料で確認が必要）

## 1. 結論

| パッケージ | 提供元 | RHEL 8 | RHEL 10.2 | ローカル repo の今の状態 | 追加で必要なこと |
|---|---|---|---|---|---|
| cronie（crond） | RHUI BaseOS | 1.5.2-10.el8 | 1.7.0-14.el10 | **導入済み**（イメージに標準で入っている） | なし。今の更新手順で足りる |
| rsyslog | RHUI **AppStream**（RHEL 8 も 10 も BaseOS ではない） | 8.2102.0-15.el8_10.7 | 8.2510.0-5.el10_2.4 | **導入済み**。ただしローカル repo の版は古い（RHEL 8 は `.5`、RHEL 10 は `_2.2`） | 次の更新でダウンロードすれば新しい版が入る |
| httpd | RHUI AppStream | 2.4.37-65（**モジュール `httpd:2.4`**） | 2.4.63-13.el10_2.10 | ローカル repo に**ない** | Yum サーバでダウンロードして追加する |
| squid | RHUI AppStream | 4.15-10（**モジュール `squid:4`**） | 6.10-12.el10_2.2 | ローカル repo に**ない** | 同上 |
| podman | RHUI AppStream | 4.9.4-39（**モジュール `container-tools:rhel8`**） | 5.8.2-13.el10_2 | ローカル repo に**ない** | 同上。依存が多い（conmon、crun、containers-common、container-selinux など） |
| datadog-agent | **Datadog の repo**（RHUI にはない） | `yum.datadoghq.com/stable/7/x86_64` | 同じ repo（EL 共通） | ない | Yum サーバに Datadog の repo を追加して取得、ローカル repo を新しく作る。動かすには Datadog への通信経路も必要 |
| ds_agent | **Trend Micro**（公開 yum repo はない。推測） | 管理サーバ／ダウンロードセンターから RPM を取る | 同左（RHEL 10 の対応版は要確認） | ない | RPM を手で Yum サーバに置き、ローカル repo を新しく作る。管理サーバへの通信経路も必要 |

RHUI にある 5 つ（cronie、rsyslog、httpd、squid、podman）は、**今の Yum サーバとクライアントの設定を変えずに**、ダウンロードするパッケージを足すだけで入れられる見込みです。設定の追加が必要なのは、サードパーティの 2 つ（datadog-agent、ds_agent）だけです。

- **別のシステムで実装するときに必要なもの**（決めること、Yum サーバ、ネットワーク、クライアント、作業の順番、運用）は [8 章](#8-別のシステムで実装するときに必要なもの)
- **インストールできなくなる要因**は [9 章](#9-インストールできなくなる要因)

> 「9 章の A5」などは、9 章の表の番号（A1〜A7、B1〜B5、C1〜C5）を指します。8 章のクライアントの項目（C1〜C7）とは別の番号です。

## 2. 確認した事実

### 2-1. Yum サーバ（RHUI での提供元）（確認済み）

`dnf repoquery --latest-limit=1` の結果です。RHEL 10.2 は `rh10-rh-cloud.repo`（`enabled=0`）を一時的に有効にして確かめました。

| パッケージ | RHEL 8（RHUI） | repo | RHEL 10.2 EUS（RHUI） | repo |
|---|---|---|---|---|
| cronie | 1.5.2-10.el8 | baseos | 1.7.0-14.el10 | baseos-eus |
| rsyslog | 8.2102.0-15.el8_10.7 | appstream | 8.2510.0-5.el10_2.4 | appstream-eus |
| httpd | 2.4.37-65.module+el8.10.0+25535 | appstream | 2.4.63-13.el10_2.10 | appstream-eus |
| squid | 7:4.15-10.module+el8.10.0+25179 | appstream | 7:6.10-12.el10_2.2 | appstream-eus |
| podman | 4:4.9.4-39.module+el8.10.0+25312 | appstream | 7:5.8.2-13.el10_2 | appstream-eus |
| datadog-agent、ds_agent | なし | — | なし | — |

### 2-2. RHEL 8 のモジュール（確認済み）

| モジュール | 既定のストリーム | Yum サーバ自身 | クライアント RHEL 8 |
|---|---|---|---|
| httpd | 2.4 | `2.4 [d][e]`（有効。サーバ自身が httpd を使っている） | `2.4 [d]`（未有効。インストール時に既定で有効になる） |
| squid | 4 | `4 [d][e]`（有効。サーバ自身が Squid を使っている） | `4 [d]` |
| container-tools | rhel8 | 未有効（既定の rhel8 として扱われる） | 未有効（`rhel8 [d]`） |

- Yum サーバでの `repoquery` の結果は、**モジュールの絞り込みあり・なし（`--disable-modular-filtering`）で同じ**でした。サーバのモジュールの状態がクライアントの既定と同じなので、HISTORY（2026-12-18）に書いた「サーバ自身のモジュールの絞り込みで、クライアントが使うストリームのパッケージが落ちる」問題は、**既定のストリームを使う限り起きません**。
- クライアントが既定でないストリーム（例：`container-tools:4.0`）を使う場合は、Yum サーバでそのストリームを指定してダウンロードする必要があります（例：`dnf download --disable-modular-filtering`、または `dnf module` でストリームを指定。未検証）。
- ローカル repo の `appstream` には modules.yaml が入っていて、クライアントで `dnf module list` を実行すると 3 つのモジュールが見えました。
- RHEL 10 にはモジュールがありません（クライアント 10.2 で `dnf module list` を実行すると「No matching Modules」）。

### 2-3. ローカル repo とクライアントの今の状態（確認済み）

| 項目 | クライアント RHEL 8 | クライアント RHEL 10.2 |
|---|---|---|
| 有効な repo | `local-rhel8-baseos`、`local-rhel8-appstream` だけ | `local-rhel10-baseos`、`local-rhel10-appstream` だけ |
| `rh-cloud.repo`、`google-cloud.repo` | すべて `enabled=0` | すべて `enabled=0` |
| 導入済み | cronie-1.5.2-10.el8、rsyslog-8.2102.0-15.el8_10.5 | cronie-1.7.0-14.el10、rsyslog-8.2510.0-5.el10_2.2 |
| サービス | crond・rsyslog は enabled | 同左 |
| httpd、squid、podman、datadog-agent、ds_agent | 未導入。`dnf list --available` を実行しても、ローカル repo に**1 件もない** | 同左 |
| インターネットへの直接通信 | タイムアウト（閉域） | 同左 |
| Squid（10.30.0.10:3128）経由の `yum.datadoghq.com` | **403**（Squid の ACL が Microsoft Update のドメインだけを許可している） | 同左 |

Yum サーバの `/repo/` には `RHEL8/{baseos,appstream,appstream-nomod}`、`RHEL10/{baseos,appstream,google}`、`keys` があります。サードパーティ用のディレクトリと repo 定義はまだありません。

### 2-4. Yum サーバからサードパーティへの到達性（確認済み、HEAD だけ）

| URL | 応答 |
|---|---|
| `https://yum.datadoghq.com/stable/7/x86_64/repodata/repomd.xml` | 200 |
| `https://keys.datadoghq.com/DATADOG_RPM_KEY_CURRENT.public` | 200 |

Yum サーバは Cloud NAT を通って Datadog の repo に届きます。Trend Micro の配布元は、URL がまだ決まっていないので確かめていません。

## 3. Yum サーバの設定

### 3-1. RHUI のパッケージ（httpd、squid、podman、rsyslog、cronie）：設定の変更はいらない

今のダウンロードスクリプトの「追加で入れたいパッケージ」に名前を渡すだけです。スクリプトは `--resolve --alldeps` で依存もすべて取ります。

```bash
# RHEL 8（モジュールの既定のストリームで取得。modules.yaml も取り込み直される）
sudo bash rhel8-download.sh /tmp/rhel8-client.list httpd squid podman
# RHEL 10.2
sudo bash rhel10-download.sh /tmp/rhel102-client.list httpd squid podman
```

- cronie と rsyslog はクライアントの一覧（`rpm -qa`）に入っているので、一覧のパッケージとして最新版が取られます。追加の指定はいりません。
- podman の依存（`dnf repoquery --requires --resolve` で確かめた分）：conmon、containernetworking-plugins、containers-common、container-selinux、crun、fuse-overlayfs、iptables、nftables、podman-catatonit、podman-plugins、runc、shadow-utils-subid、slirp4netns など。どれも baseos／appstream にあるので、振り分けの処理はそのまま使えます（推測。実際のダウンロードはしていない）。
- **RHEL 8 で既定でないストリームを使う場合**は、ダウンロードの前に Yum サーバでストリームを指定する必要があります（2-2 を参照）。

### 3-2. datadog-agent（新規：Datadog の repo）

| 設定 | 内容 |
|---|---|
| `/etc/yum.repos.d/datadog.repo`（新規） | `baseurl=https://yum.datadoghq.com/stable/7/x86_64/`、**`enabled=0`**（取得のときだけ `--enablerepo` で使う。理由は `skip_if_unavailable=False` と同じ）、`gpgcheck=1`、`repo_gpgcheck=1`、`gpgkey=` に Datadog の公開鍵（複数。値は Datadog の資料で要確認） |
| ダウンロード | `dnf download --disablerepo='*' --enablerepo=datadog datadog-agent`（依存は RHEL 標準のものだけの見込み。要確認） |
| ローカル repo（新規） | `/repo/thirdparty/datadog/` に置いて `createrepo_c`。EL 共通の repo なので、RHEL 8 と RHEL 10 で 1 つを共用できる見込み（推測） |
| GPG 鍵の公開 | Datadog の公開鍵を `/repo/keys/` に置く |
| SELinux | `restorecon -R /repo`（`httpd_sys_content_t` が付くこと。付いていないと 403） |

### 3-3. ds_agent（新規：Trend Micro の RPM を手で置く）

| 設定 | 内容 |
|---|---|
| RPM の入手 | Deep Security Manager／Vision One（Server & Workload Protection）の管理画面、または Trend Micro のダウンロードセンターから、OS の版ごとの RPM（`Agent-Core-RedHat_EL8-*.x86_64.rpm` など）を取る（**要確認**：入手方法と RHEL 10 の対応版） |
| ローカル repo（新規） | `/repo/thirdparty/trend/el8/`、`/repo/thirdparty/trend/el10/` に分けて置き、`createrepo_c` を実行する（Agent の RPM は OS の版ごとに別） |
| GPG 鍵 | Trend Micro の署名鍵を `/repo/keys/` に置く（要確認。署名されていない場合は、その repo だけ `gpgcheck=0` にするかどうかを判断する） |

## 4. クライアントの設定

### 4-1. RHUI のパッケージ：設定の変更はいらない

`local-rhel8.repo`／`local-rhel10.repo` はそのままで構いません。Yum サーバにパッケージが入れば、そのまま `dnf install httpd squid podman` で入る見込みです。

- RHEL 8 で既定でないストリームを使う場合だけ、先に `dnf module enable container-tools:4.0` などを実行します。
- `dnf.conf` を変える必要はありません。

### 4-2. サードパーティのパッケージ：repo の定義を新しく作る

```ini
# /etc/yum.repos.d/local-thirdparty.repo（例。RHEL 8 の場合）
[local-datadog]
name=Local Datadog Agent 7 (10.30.0.10)
baseurl=http://10.30.0.10/thirdparty/datadog/
enabled=1
gpgcheck=1
repo_gpgcheck=0          # createrepo_c で作り直したメタデータは署名されていないため
gpgkey=http://10.30.0.10/keys/<Datadog の鍵>

[local-trend]
name=Local Trend Micro Agent (10.30.0.10)
baseurl=http://10.30.0.10/thirdparty/trend/el8/   # RHEL 10 は el10
enabled=1
gpgcheck=1
gpgkey=http://10.30.0.10/keys/<Trend Micro の鍵>
```

- `skip_if_unavailable=False` なので、Yum サーバにディレクトリを作る前にこの repo を有効にすると、`dnf` 全体が失敗します。**Yum サーバ側を先に作ってから**クライアントに置きます。
- Datadog の repo の定義は、公式のままだと `repo_gpgcheck=1` です。Yum サーバでメタデータを作り直すと署名がなくなるので、ローカル repo では `repo_gpgcheck=0` にして、パッケージの署名（`gpgcheck=1`）だけを確かめます。

## 5. Yum の外で必要になること（インストールした後で動かすため）

Yum の設定とは別に、閉域のクライアントでは次の通信経路が必要になります（どれも要確認。今は Squid の ACL で拒否される）。

| パッケージ | 動かすときに必要な通信 | 方法の候補 |
|---|---|---|
| datadog-agent | Datadog の取り込み用エンドポイント（HTTPS）に送る | Squid の ACL に Datadog のドメインを追加し、`datadog.yaml` の `proxy:` に Squid を設定する。または Datadog のプロキシ用のエージェントを別に置く |
| ds_agent | 管理サーバ（DSM／Vision One）へのハートビート、有効化、パターンファイルの更新 | Squid 経由、またはリレー Agent を置く |
| podman | コンテナイメージのレジストリ（`registry.redhat.io` など） | Squid 経由、またはプライベートレジストリを置く |
| httpd、squid、cronie、rsyslog | なし（rsyslog でリモートにログを送る場合は送り先への経路） | — |

## 6. パッチ運用で気をつけること

- **ds_agent とカーネル**：Deep Security Agent はカーネルの版に合わせたモジュールを使います。対応していないカーネルに更新すると、保護機能が止まることがあります。カーネルの更新は、Agent が対応しているかを確かめてから行う必要があります（**要確認**：Trend Micro のサポートするカーネルの一覧）。
- **rsyslog は AppStream**：BaseOS だけをダウンロードすると更新が漏れます。今のスクリプトは両方の repo を扱うので問題ありません。
- **datadog-agent の版**：Datadog の repo は Red Hat のサイクルと関係なく更新されます。Yum サーバで取る版を決めてから（例：`datadog-agent-7.xx.x`）ダウンロードすると、クライアントで入る版がそろいます。
- **RHEL 10 の対応**：datadog-agent と ds_agent が RHEL 10.2 に対応しているか、また署名のアルゴリズムが RHEL 10 の暗号ポリシーで受け付けられるか（SHA-1 の署名は拒否される）は、実機で確かめていません。

## 7. まだ確かめていないこと（実機で確かめる場合の手順）

| # | 内容 | 方法 | 費用 |
|---|---|---|---|
| 1 | httpd、squid、podman の RHEL 8／10 でのダウンロードとインストール | 3-1 のスクリプトを実行し、クライアントで `dnf install` | Cloud NAT のデータ処理料（数百 MB 程度の見込み） |
| 2 | datadog-agent をローカル repo から入れる | 3-2、4-2 | 同上（約 200MB の見込み） |
| 3 | ds_agent | RPM の入手方法が決まってから | — |
| 4 | RHEL 8 で既定でないストリーム（container-tools:4.0 など）の取得 | `--disable-modular-filtering` などで取り、クライアントで `module enable` してから install | 少ない |

## 8. 別のシステムで実装するときに必要なもの

この検証環境（Google Cloud、Yum サーバ 1 台＋閉域のクライアント）と同じ構成を別のシステムで作り、7 つのパッケージを入れられるようにするための一覧です。値は検証環境のものです（`10.30.0.10` などは置き換える）。

### 8-1. 先に決めること

| # | 決めること | 検証環境での値 | 決めないとどうなるか |
|---|---|---|---|
| D1 | パッケージの取得元 | Google Cloud の PAYG イメージの **RHUI**（証明書は VM に付いてくる） | Google Cloud 以外（オンプレ、他社クラウド）では RHUI の証明書がない。**subscription-manager で登録した RHEL（Red Hat CDN）か Satellite** を取得元にする必要がある（その場合 repo ID と URL が変わる） |
| D2 | クライアントの OS の版とアーキテクチャ | RHEL 8.10、RHEL 10.2 EUS、x86_64 | 版ごとに配布用 repo を分ける必要がある。EUS は取得元の URL が違う |
| D3 | RHEL 8 のモジュールのストリーム | 既定（httpd:2.4、squid:4、container-tools:rhel8） | 既定でないストリームを使うなら、Yum サーバでの取り方が変わる（9 章の A5） |
| D4 | datadog-agent の版（メジャー 7 のどの版か） | 未定 | Datadog の repo は Red Hat と関係なく更新されるので、版を決めないとクライアントごとに版がばらつく |
| D5 | ds_agent の入手方法、版、管理サーバ（DSM／Vision One）の場所 | 未定 | RPM が手に入らない。RHEL 10 に対応した版があるかも要確認 |
| D6 | クライアントから外への経路（Datadog、Trend Micro、コンテナレジストリ） | なし（Squid は Microsoft Update だけ） | インストールできても動かない（5 章） |

### 8-2. Yum サーバ

| # | 必要なもの | 具体的な内容 | 参考 |
|---|---|---|---|
| Y1 | OS | RHEL 8（RHEL 8 と 10 の両方を配るため。RHEL 8 の dnf でも RHEL 10 のメタデータを読めることは確認済み） | RESULTS T4 |
| Y2 | パッケージ | `httpd`、`createrepo_c`、`dnf-plugins-core`、`yum-utils`、`policycoreutils-python-utils`（Squid を置くなら `squid`） | `scripts/yum-server-setup.sh` |
| Y3 | 取得元への通信 | RHUI（`rhui.googlecloud.com`）または Red Hat CDN、`yum.datadoghq.com`、`keys.datadoghq.com`、Trend Micro の配布元への HTTPS（検証環境では Cloud NAT） | 2-4 |
| Y4 | RHUI の repo の有効／無効 | x86_64 の baseos／appstream の rpms だけ有効。aarch64・debug・source などは無効 | yum-patch-settings-modification.md |
| Y5 | RHEL 10 を取るための設定 | RHEL 10 の証明書・秘密鍵・CA を `/etc/pki/rhui-rhel10/` に、GPG 鍵を `/etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10` に置く。`/etc/yum.repos.d/rh10-rh-cloud.repo`（URL に `10.2` を直接書く、`enabled=0`） | `scripts/yum-server-rhel10-repo.sh` |
| Y6 | Datadog の repo の定義 | `/etc/yum.repos.d/datadog.repo`（`enabled=0`、`gpgcheck=1`、Datadog の鍵） | 3-2 |
| Y7 | Trend Micro の RPM | OS の版ごとの Agent の RPM と署名鍵 | 3-3 |
| Y8 | 配布用のディレクトリ | `/repo/RHEL8/{baseos,appstream}`、`/repo/RHEL10/{baseos,appstream}`、`/repo/thirdparty/datadog`、`/repo/thirdparty/trend/{el8,el10}`、`/repo/keys` | — |
| Y9 | httpd の設定 | `/etc/httpd/conf.d/repo.conf`：`DocumentRoot "/repo"`、`Require ip <クライアントのネットワーク>`。`welcome.conf` を無効にする | `scripts/yum-server-setup.sh` |
| Y10 | SELinux | `semanage fcontext -a -t httpd_sys_content_t '/repo(/.*)?'`。ファイルを置くたびに `restorecon -R /repo` | 9 章の A6 |
| Y11 | ダウンロード用のスクリプト | `rhel8-download.sh`／`rhel10-download.sh`（両方の repo を有効にして `--resolve --alldeps` で取り、repo ごとに振り分け、`createrepo_c --update`、RHEL 8 は modules.yaml を `modifyrepo_c` で取り込む）。サードパーティ用は新しく作る | `scripts/` |
| Y12 | ディスク | 必要な分だけ取る運用なら小さくてよい（容量の見積もりは disk_size.md） | disk_size.md |
| Y13 | プロキシ（必要なら） | Squid の ACL にクライアントが使う宛先を追加（Datadog の取り込み用ドメイン、Trend Micro の管理サーバ、レジストリ） | 5 章 |

### 8-3. ネットワーク

| # | 必要なもの | 具体的な内容 |
|---|---|---|
| N1 | クライアント → Yum サーバ | tcp/80（httpd）。プロキシを使うなら tcp/3128 |
| N2 | Yum サーバ → インターネット | 8-2 の Y3 の宛先への HTTPS |
| N3 | クライアント → 外 | 原則拒否。D6 で決めた宛先だけ、プロキシかリレーを通して許可 |

### 8-4. クライアント

| # | 必要なもの | 具体的な内容 | 参考 |
|---|---|---|---|
| C1 | 標準の repo を無効にする | `rh-cloud.repo`、`google-cloud.repo` をすべて `enabled=0`（ファイルは消さない） | `scripts/client-rhel8-local-repo.sh` |
| C2 | 配布用 repo の定義 | `/etc/yum.repos.d/local-rhel8.repo`（RHEL 10 は `local-rhel10.repo`）：baseos と appstream、`gpgcheck=1`、`gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release` | 同上 |
| C3 | サードパーティの repo の定義 | `/etc/yum.repos.d/local-thirdparty.repo`（`local-datadog`：`repo_gpgcheck=0`、`local-trend`：OS の版ごとの URL） | 4-2 |
| C4 | GPG 鍵 | Red Hat の鍵はイメージに入っている。Datadog と Trend Micro の鍵は `gpgkey=http://<Yum サーバ>/keys/...` で配るか、`rpm --import` で入れる | 9 章の C1 |
| C5 | RHEL 8 のモジュール | 既定のストリームなら何もしない。既定でないなら、インストールの前に `dnf module enable <名前>:<ストリーム>` | 2-2 |
| C6 | `dnf.conf` | 変更しない（`gpgcheck=1`、`best=True`、`skip_if_unavailable=False` のまま） | — |
| C7 | 動かすための設定 | `datadog.yaml` の `api_key`・`site`・`proxy`、ds_agent の有効化（管理サーバの URL とトークン）、podman のレジストリ（`registries.conf` かプロキシの環境変数） | 5 章 |

### 8-5. 作業の順番

順番を守らないと、`skip_if_unavailable=False` のせいで dnf 全体が止まります（9 章の B2）。

1. **Yum サーバ**：初期設定（Y1〜Y10）
2. **Yum サーバ**：クライアントのパッケージ一覧（`rpm -qa --qf '%{NAME}.%{ARCH}\n'`）をもらい、ダウンロードする。
   - RHUI のパッケージ：`rhel8-download.sh <一覧> httpd squid podman`（RHEL 10 は `rhel10-download.sh`）
   - Datadog と Trend Micro の RPM を `/repo/thirdparty/...` に置いて、`createrepo_c` を実行する
   - 鍵を `/repo/keys/` に置き、`restorecon -R /repo` を実行する
3. **Yum サーバ**：`curl -I http://<Yum サーバ>/<各 repo>/repodata/repomd.xml` で、どの repo も 200 を返すことを確かめる
4. **クライアント**：C1〜C4 を行い、`dnf clean all && dnf repolist` で配布用 repo だけが見えることを確かめる
5. **クライアント**：（RHEL 8 で既定でないストリームを使う場合だけ）`dnf module enable`
6. **クライアント**：`dnf --refresh install httpd squid podman datadog-agent ds_agent`（cronie と rsyslog は入っている）
7. **クライアント**：C7 を設定してサービスを起動する。動作は 5 章の通信経路ができてから確かめる

### 8-6. 運用（パッチを当てるたびに）

| # | 作業 | 理由 |
|---|---|---|
| O1 | クライアントのパッケージ一覧を取り直してからダウンロードする | 一覧にない依存が落ちないように |
| O2 | RHEL 8 では毎回 modules.yaml を取り込み直す（スクリプトが行う） | 新しいモジュールの版がクライアントで見えるように |
| O3 | ds_agent が新しいカーネルに対応しているかを確かめてから、カーネルを配る | 保護機能が止まらないように（6 章） |
| O4 | datadog-agent は決めた版だけを置く | 版がばらつかないように |
| O5 | RHEL 10 の証明書が使えるかを確かめる（403 なら RHEL 10 のインスタンスから取り直す） | RHUI クライアントの更新で証明書が入れ替わるため（9 章の A7） |
| O6 | クライアントでは `dnf --refresh` を使う | 古いメタデータのキャッシュで新しい版が見えないのを防ぐ |

## 9. インストールできなくなる要因

「何をすると、または何をしないと入らないか」の一覧です。**確認済み**はこれまでの検証で実際に起きたもの、**推測**は実機で確かめていないものです。8 章の各項目は、これらを避けるためにあります。

### 9-1. Yum サーバ側（RHUI のパッケージ）

| # | 何をすると／何をしないと | 結果 | 根拠 |
|---|---|---|---|
| A1 | Yum サーバでダウンロードしない | クライアントで `No match for argument` | 確認済み（2026-12-18 の状態） |
| A2 | `--resolve` だけで依存を取る（`--alldeps` を付けない） | Yum サーバ自身に入っている依存が取られず、クライアントで依存エラー | 確認済み（T5：nginx の perl 依存が欠けた） |
| A3 | 依存の取得を repo ごとに分けて実行する | 依存先が別の repo にあると失敗 | 確認済み（T5：libxslt） |
| A4 | RHEL 8 で modules.yaml を取り込み直さない | モジュールのパッケージの扱いが崩れ、既定でないストリームの版が選ばれることがある | 確認済み（T7） |
| A5 | クライアントが既定でないストリームを使うのに、Yum サーバは既定のストリームで取る | そのストリームのパッケージが配布用 repo になく、入らない | 推測（サーバ側のモジュールの絞り込み） |
| A6 | ファイルを置いた後で `restorecon` をしない | httpd が 403 を返し、dnf 全体が失敗 | 確認済み（SELinux の試験） |
| A7 | RHEL 10 用の RHUI の証明書が古くなったまま | Yum サーバで RHEL 10 のパッケージを取れない（403） | 推測（T8 で、RHUI クライアントの更新により証明書と鍵が入れ替わるのを見ている。コピーした証明書がいつ使えなくなるかは未確認） |

### 9-2. クライアント側

| # | 何をすると／何をしないと | 結果 | 根拠 |
|---|---|---|---|
| B1 | Yum サーバにパッケージを足した直後に、キャッシュを更新しない | 古いメタデータを見て `No match` になる。`dnf --refresh` か `dnf clean metadata` が必要 | 推測（dnf のキャッシュの仕様） |
| B2 | Yum サーバにまだ無い repo を先に有効にする | `skip_if_unavailable=False` なので、関係ないパッケージのインストールまで止まる | 推測（設定から明らか） |
| B3 | `rh-cloud.repo` の更新などで RHUI の repo がまた有効になる | 閉域で RHUI に届かず、dnf 全体が失敗 | 推測（T8 では上書きされなかったが、将来の版で上書きされない保証はない） |
| B4 | 前にモジュールを無効化した、または別のストリームを有効にした（failsafe を含む） | 目当ての版が隠れて入らない | 確認済み（T7：nginx:1.14 の failsafe で候補が絞られた） |
| B5 | 新しい版の依存が配布用 repo の一部にしかない | `best=True` なので、古い版に戻さずエラーになる | 推測 |

### 9-3. サードパーティ（datadog-agent、ds_agent）

| # | 何をすると／何をしないと | 結果 | 根拠 |
|---|---|---|---|
| C1 | GPG 鍵を配らない、または足りない（Datadog は鍵が複数ある） | `gpgcheck=1` で署名を検証できずに失敗 | 推測 |
| C2 | Datadog の公式の repo 定義をそのまま使う（`repo_gpgcheck=1`） | `createrepo_c` で作り直したメタデータには署名がないので失敗 | 推測 |
| C3 | RHEL 10 で、SHA-1 で署名された RPM を入れる | RHEL 10 の暗号ポリシーで拒否される | 推測（各社の署名方式は要確認） |
| C4 | ds_agent の RPM の OS の版を間違える | 依存エラー、またはインストールできても動かない | 推測 |
| C5 | ds_agent が対応していないカーネルに更新する | インストールはできても、保護機能が動かない | 推測（Trend Micro の対応表は要確認） |

### 9-4. インストールできても動かないもの

| パッケージ | 原因 | 根拠 |
|---|---|---|
| datadog-agent、ds_agent、podman | 外への通信経路がない（今の Squid は Microsoft Update のドメインだけを許可） | 確認済み（クライアントから Squid 経由で 403） |

特に気をつけたいのは **A2**（依存の取り漏れ）、**B1**（クライアントのキャッシュ）、**B2**（準備中の repo のせいで dnf 全体が止まる）です。どれも、一見関係ないところで失敗します。
