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
