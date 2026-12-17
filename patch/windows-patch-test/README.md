# 中間パッチ構成（WSUS / AD）検証：Windows

閉域の Windows Server に、本番・災対それぞれの WSUS からパッチを配る構成を Google Cloud 上で検証する。

- 作成日: 2026-12-15
- 状態: **構築と OS 設定が完了（2026-12-15）。T0〜T4 の主な項目を確認済み（[RESULTS.md](RESULTS.md)）。環境は稼働中（destroy 前）**
- 経緯: Linux（Yum）と同じディレクトリで進めていたが肥大化したため分けた。Linux 側は [../linux-patch-test](../linux-patch-test/)
- 料金: [COST.md](COST.md)／経緯: [HISTORY.md](HISTORY.md)／結果: [RESULTS.md](RESULTS.md)
- 確認テスト: [patch-settings-checks.md](patch-settings-checks.md)／パッチ適用手順: [patching.md](patching.md)／接続方法: [connections.md](connections.md)
- OS 設定の方法は `../../azure-sandbox-2/vm/ad-wsus/`（Azure の AD＋WSUS 検証）の PowerShell を元にした

## 1. 全体像

```
                              Microsoft Update
                          ▲                        ▲
                 Cloud NAT（東京）            Cloud NAT（大阪）
                          │                        │
 ┌─ VPC wsp-vpc ──────────┼────────────────────────┼──────────────────────────┐
 │ 本番 h：asia-northeast1（東京）       │ 災対 d：asia-northeast2（大阪）      │
 │ ┌ wsp-h-wsus-subnet 10.50.0.0/24 ┐   │ ┌ wsp-d-wsus-subnet 10.50.10.0/24 ┐ │
 │ │ wsp-h-wsus  10.50.0.10          │   │ │ wsp-d-wsus  10.50.10.10          │ │
 │ │  WSUS(WID) :8530  W: 100GB      │   │ │  WSUS(WID) :8530  W: 100GB       │ │
 │ └──────────────▲──────────────────┘   │ └──────────────▲───────────────────┘ │
 │                │ :8530（GPO WSUS-Prod）│                │ :8530（GPO WSUS-DR） │
 │ ┌ wsp-h-srv-subnet 10.50.1.0/24 ─┐    │ ┌ wsp-d-srv-subnet 10.50.11.0/24 ─┐  │
 │ │ （閉域：VPC 内と KMS だけ）     │    │ │ （閉域：VPC 内と KMS だけ）      │  │
 │ │ wsp-h-dc   10.50.1.10  DC・DNS ◀┼────┼─┼▶ wsp-d-dc  10.50.11.10 DC・DNS │  │
 │ │ wsp-h-cli  10.50.1.20           │ 複製│ │ wsp-d-cli  10.50.11.20          │  │
 │ │  OU=Prod                        │    │ │  OU=DR                          │  │
 │ └─────────────────────────────────┘    │ └─────────────────────────────────┘  │
 └──────────────────────────────────────────────────────────────────────────────┘
   ドメイン corp.wsp.test（NetBIOS: WSP）、AD サイト Tokyo／Osaka
   ローカル端末 → IAP（35.235.240.0/20）→ tcp:22（SSH、CLI での設定）／tcp:3389（RDP、画面での確認）
```

| VM | 拠点 | 役割 | マシンタイプ | ディスク |
|---|---|---|---|---|
| `wsp-h-wsus` | 本番（東京） | WSUS（WID）。Microsoft Update と同期 | e2-standard-2（2 vCPU／8GB） | ブート 50GB pd-balanced＋データ 100GB pd-standard |
| `wsp-d-wsus` | 災対（大阪） | 同上 | 同上 | 同上 |
| `wsp-h-dc` | 本番（東京） | フォレストの最初の DC、DNS | e2-standard-2 | ブート 50GB |
| `wsp-d-dc` | 災対（大阪） | 追加の DC、DNS（サイト Osaka） | e2-standard-2 | ブート 50GB |
| `wsp-h-cli` | 本番（東京） | クライアント（メンバーサーバ）。OU=Prod → GPO `WSUS-Prod` → wsp-h-wsus | e2-standard-2 | ブート 50GB |
| `wsp-d-cli` | 災対（大阪） | クライアント（メンバーサーバ）。OU=DR → GPO `WSUS-DR` → wsp-d-wsus | e2-standard-2 | ブート 50GB |

OS はすべて Windows Server 2025 Datacenter（`windows-cloud/windows-2025` の最新。2026-12-15 時点で `windows-server-2025-dc-v20261210`）。

## 2. 前提と判断

| # | 項目 | 判断 | 理由／代わりの案 |
|---|---|---|---|
| 1 | 本番と災対の置き場所 | 本番 = 東京（asia-northeast1）、災対 = 大阪（asia-northeast2）。同じプロジェクト、同じ VPC | ほかの検証と同じ割り当て（h = 東京、d = 大阪）。VPC はグローバルなので、DC の複製や GPO の確認がそのままできる |
| 2 | AD の構成 | **1 つのフォレスト・ドメインに DC を 2 台**（本番が最初の DC、災対が追加の DC）。AD サイトを Tokyo／Osaka に分け、サブネットを割り当てる | 「AD サーバ 2 台（本番・災対）」を、DR 用の DC がある 1 ドメインと解釈した。サイトを分けると、各クライアントは自拠点の DC を使う。**別々のフォレストにする場合は設計を変える（要確認）** |
| 3 | GPO の分け方 | OU `PatchTargets/Prod` と `PatchTargets/DR` を作り、GPO `WSUS-Prod`（→ wsp-h-wsus）と `WSUS-DR`（→ wsp-d-wsus）をそれぞれにリンク。クライアントは参加時に OU を指定する | 依頼どおり「GPO を分けて本番・災対の WSUS に向ける」。サイトにリンクする方法もあるが、OU のほうが対象を明示できる |
| 4 | WSUS の上流 | **2 台とも Microsoft Update と直接同期する（独立）**。Cloud NAT 経由、プロキシなし | いちばん単純な形。**災対を本番の下流（レプリカ）にする案もある**（承認を本番に揃えられる）。必要なら追加の検証項目にする（要確認） |
| 5 | WSUS の同期範囲 | 製品は Windows Server 2025（WSUS 上の名前は `Microsoft Server Operating System-24H2`）だけ。分類は重要・セキュリティ・更新プログラムのロールアップ・更新。言語は英語・日本語。自動同期はしない | メタデータを小さく保つ。ファイルは承認したものだけ取る（検証では原則承認しない） |
| 6 | クライアントの設定（GPO） | `WUServer`＝`WUStatusServer`＝`http://wsp-<h|d>-wsus.corp.wsp.test:8530`、`UseWUServer=1`、`AUOptions=2`（ダウンロード前に通知）、`DoNotConnectToWindowsUpdateInternetLocations=1`、`SetPolicyDrivenUpdateSourceFor*=1`、検出は 1 時間ごと | 検証中に勝手にインストール・再起動させない。2022 以降は更新の種類ごとのソースも WSUS に固定する |
| 7 | 閉域 | DC とクライアントのサブネットは NAT なし。外向きは **VPC 内と KMS（35.190.247.13:1688）だけ許可**、それ以外は拒否 | 「インターネットにも Windows Update にも出られない」を再現する。WSUS のサブネットだけ NAT で出られる |
| 8 | ライセンス認証（KMS） | 閉域のサブネットでも **限定公開の Google アクセスを有効** にし、KMS への 1688 番だけ許可する | 外部 IP のない Windows が GCE の KMS に届くには必要とされる。ほかの Google API はファイアウォールで拒否するので閉域は崩れない（T0 で認証されるか確認する） |
| 9 | VPC 内の通信 | 10.50.0.0/16 の中は全部許可 | AD（DNS、Kerberos、LDAP、SMB、RPC の動的ポート）、DC 間の複製、WSUS の 8530 を個別に書くと本題から外れるため |
| 10 | DNS | 各 VM の NIC の DNS を DC に向ける（自拠点の DC が先）。DC のフォワーダーはメタデータサーバ（169.254.169.254） | Cloud DNS の転送ゾーンを使う方法もあるが、オンプレに近い形にした。メタデータサーバはファイアウォールの対象外なので、閉域でも名前解決と NTP はできる |
| 11 | 接続 | IAP 経由。設定は **SSH**（スクリプト）、画面での確認は **RDP** | gmail アカウントは組織のドメイン制限で OS Login を使えない。Windows Server 2025 の OpenSSH は、起動スクリプト（`terraform/startup.ps1`）で起動し鍵を登録する（win-2025-latest-patch で確認した方法） |
| 12 | OS 内の設定 | `scripts/setup.sh` が IAP の SSH で `scripts/ps/*.ps1` を送って実行する | 依頼は「CLI など」。DC の昇格やドメイン参加で再起動を挟むので、順番を制御できるスクリプトにした。Azure 版（`az vm run-command`）と同じ流れ |
| 13 | 自動更新 | 初回起動時（sysprep の specialize）に `NoAutoUpdate=1` を設定 | WSUS は NAT で Windows Update に届くので、放っておくと検証中に更新が入る。クライアントは GPO で上書きされる |
| 14 | パスワード | ドメインの Administrator と DSRM のパスワードは `setup.sh` が作り、scratchpad（`wsp-secrets.env`）に保存する。リポジトリには入れない | 検証専用。`setup.sh` はコマンドの引数で渡すので、VM 内のプロセス一覧に一時的に見える（検証環境なので許容） |
| 15 | SSH のユーザー | `wspadmin`（ローカル管理者）。最初の DC の昇格でドメインのユーザーに移る。**AD を変更する処理（サイト、OU、GPO）は、ドメインの Administrator の資格情報で WinRM 経由で実行する**（`ps/run-as-admin.ps1`） | SSH の鍵認証は S4U ログオンで、トークンにドメインのグループが入らない（構築時に確認。HISTORY 参照）。Domain Admins に入れても効かない |
| 16 | Squid | 使わない | Linux 側（linux-patch-test）で WSUS の上位プロキシ候補として動作だけ確認したが、この環境は独立させた |

## 3. 検証項目

**【要承認】** の項目は実施前に確認を取る。

| No | 内容 | 確認すること |
|---|---|---|
| T0 | 構築直後の状態 | OS のビルド、ライセンス認証（`slmgr /dli`。閉域の DC・クライアントでも KMS で認証されるか）、閉域（DC・クライアントから Windows Update に直接出られない）、WSUS は NAT で出られる |
| T1 | AD | フォレストの作成、追加の DC、サイト（Tokyo／Osaka）とサブネット、複製（`repadmin /replsummary`、`dcdiag /q`） |
| T2 | ドメイン参加と GPO | 各 VM が参加し、クライアントが OU に入る。`gpresult` で wsp-h-cli に `WSUS-Prod`、wsp-d-cli に `WSUS-DR` が適用され、レジストリの `WUServer` が拠点の WSUS を指す |
| T3 | WSUS の同期 | 2 台とも NAT 経由で Microsoft Update と同期できる（メタデータだけ。ファイルは 0 件）。かかった時間と NAT のデータ量 |
| T4 | クライアント → WSUS | 各クライアントのスキャンが成功し（ResultCode 2）、**自拠点の WSUS だけ**に登録・報告される。「必要」な KB が数えられる |
| T5 | 災対での動作（任意） | 本番の DC と WSUS を止めた状態で、wsp-d-cli がログオン・GPO の適用・wsp-d-wsus へのスキャンを続けられる |
| T6 | **【要承認】** パッチの配信 | 小さい更新 1 件を両方の WSUS で承認し、クライアントでダウンロード・インストールする（[patching.md](patching.md)）。パッチ本体を取るので NAT の通信料がかかる |
| T7 | （任意）災対 WSUS を本番の下流にする | `Set-WsusServerSynchronization -UssServerName wsp-h-wsus -PortNumber 8530 -Replica` で、承認が本番から引き継がれるか |
| T8 | **【要承認】** 後片付け | 結果を RESULTS.md に書いてから `terraform destroy` |

確認テストの詳細（コマンドと期待値）は [patch-settings-checks.md](patch-settings-checks.md)。

## 4. 構築手順

```bash
# 0) 検証専用の鍵（パスフレーズなし。リポジトリの外）
ssh-keygen -t ed25519 -N '' -f /tmp/claude-1000/s/154421275479/scratchpad/wsp_ed25519

# 1) GC のリソース（Terraform）
cd terraform
cp terraform.tfvars.example terraform.tfvars   # project_id と鍵のパスを設定
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform init && terraform plan && terraform apply

# 2) OS 内の設定（IAP の SSH 経由。全部で 1〜1.5 時間の見込み。WSUS の同期の完了は待たない）
cd ../scripts
./setup.sh all          # または wait → forest → post → replica → join → wsus → clients を 1 つずつ
./setup.sh status       # WSUS の同期と登録の状態
```

- SSH: `scripts/ssh.sh <VM 名> [コマンド]`（Windows 側のシェルは cmd.exe）。RDP: `scripts/rdp.sh <VM 名> [--reset-password]`
- ゾーンは VM 名から決める（`-h-` = asia-northeast1-a、`-d-` = asia-northeast2-a。`scripts/lib.sh`）
- 止めるとき: `terraform apply -var vm_running=false`（ディスクと NAT の IP の分だけかかる）

### 想定しているつまずき（構築時に確かめる）

| 内容 | 対処 |
|---|---|
| 最初の DC の昇格後、`wspadmin` で SSH に入れない | ローカルユーザーはドメインのユーザーに移るはず。入れなければ RDP でドメインの Administrator（`wsp-secrets.env` の `WSP_ADMIN_PW`）を使う |
| 追加の DC の昇格後、`wspadmin` で SSH に入れない | `post` で Domain Admins に入れてあるので、ドメインのユーザーとして入れるはず。入れなければ同上 |
| 閉域の VM がライセンス認証されない | 限定公開の Google アクセスと 1688 番の許可を確認する（T0） |
| クライアントが WSUS の FQDN を引けない | WSUS がドメインに参加し、DNS に登録されたかを確認する。だめなら GPO の URL を IP にする |

## 5. 後片付け

検証が終わったら結果を RESULTS.md に書き、**承認を得てから** `terraform destroy` する。WSUS のデータディスクも消える。
