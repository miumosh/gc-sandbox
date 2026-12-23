# 中間パッチ構成（Yum / Squid）検証：Linux

閉域システムで、パッチを中継サーバから配る構成を Google Cloud 上で検証する（Linux／Yum 側）。

> Windows（WSUS／AD）の検証は肥大化したため、別ディレクトリ [../windows-patch-test](../windows-patch-test/) に分けた（2026-12-15）。旧ディレクトリ名は `win-wsus-ad-and-lin-yum-rhel`。

- 作成日: 2026-12-13
- 状態: **第 1 段階の検証完了（3 台とも停止中。destroy 前）**
- 検証依頼の詳細: [docs/RHELパッケージ統一管理_検証依頼.md](docs/RHELパッケージ統一管理_検証依頼.md)
- 料金: [COST.md](COST.md)／経緯: [HISTORY.md](HISTORY.md)／結果: [RESULTS.md](RESULTS.md)
- まとめ: [yum-patch-settings.md](yum-patch-settings.md)（設定値）／[yum-patch-settings-modification.md](yum-patch-settings-modification.md)（デフォルトからの変更点）／[default-repo-settings.md](default-repo-settings.md)（/etc/yum.repos.d/ の既定の内容）／[disk_size.md](disk_size.md)（容量）／[connection.md](connection.md)（接続方法）／[yum-patch-settings-check.md](yum-patch-settings-check.md)（動作確認テスト）／[patch-settings-checks.md](patch-settings-checks.md)（Yum の確認テスト項目、Excel 版あり）／[patching.md](patching.md)（各 VM へのパッチ適用手順、Excel 版あり）／[middle-install-settings.md](middle-install-settings.md)（ミドルウェアを入れるための設定）／[eus-to-rhui.md](eus-to-rhui.md)（RHEL 10 を EUS から標準の RHUI に切り替える検証とライセンス規約）／[20261223/](20261223/README.md)（非 EUS 化とリポジトリのまとめ、HTML あり）

## 1. 全体像と段階

```
                      Internet / Google RHUI
                               │
                         Cloud NAT（svc サブネットのみ）
                               │
 ┌─ ptc-svc-subnet 10.30.0.0/24 ┼───────────────────────────────────┐
 │  ptc-yum（RHEL 8 = 8.10） 10.30.0.10                              │
 │   ・RHUI から必要なパッケージを都度手動でダウンロード             │
 │     （dnf download → createrepo_c）                               │
 │   ・httpd :80  … /repo/RHEL8, /repo/RHEL10（将来 /repo/RHEL9）     │
 │   ・squid :3128 … Microsoft Update 向けの上位プロキシ（動作確認のみ）│
 │   ・システムディスク 1000GB（pd-standard）に /repo を置く          │
 └──────────────────────────────┬───────────────────────────────────┘
                                │ tcp:80 / 3128 のみ
 ┌─ ptc-client-subnet 10.30.1.0/24（閉域：NAT なし、PGA なし、外向き拒否）┐
 │  ptc-cli-rhel8（RHEL 8 = 8.10）   ptc-cli-rhel102（RHEL 10.2 EUS）      │
 └────────────────────────────────────────────────────────────────────────┘
```

| 段階 | 対象 | 状態 |
|---|---|---|
| 第 1 段階 | Yum サーバ（RHEL 8）、クライアント RHEL 8、RHEL 10.2 | 本 README の範囲 |
| 将来 | RHEL 9 クライアント | 第 1 段階の結果を見て追加 |

## 2. 前提と判断

| # | 項目 | 判断 | 理由 |
|---|---|---|---|
| 1 | RHEL 8 のイメージ | `rhel-cloud/rhel-8`（最新マイナー＝8.10 の想定。T0 で確認） | 8.8 の公開イメージは SAP 版しかなく、ライセンスと RHUI の repo（E4S）が通常版と違う。ユーザー判断で通常の RHEL 8 にした（2026-12-13） |
| 2 | RHEL 10.2 のイメージ | `rhel-cloud/rhel-10-2-eus` | 10.2 の公開イメージは EUS 版だけ（ユーザー認知済み）。ライセンスは `rhel-10-server` と `rhel-10-server-eus` |
| 3 | パッケージの取得方法 | **reposync による全体同期はしない**。RHUI から必要なパッケージを都度手動でダウンロードし、`createrepo_c` でリポジトリを作る | ユーザーが想定している運用（2026-12-13） |
| 4 | RHUI への経路 | Yum サーバだけ **Cloud NAT**（svc サブネット限定） | Cloud NAT はサブネット単位でしか絞れないので、サブネットを 2 つに分けた。外部 IP は付けない |
| 5 | クライアントの閉域化 | NAT なし、限定公開の Google アクセスなし、**外向き通信は VPC 内以外を拒否** | 「インターネットにも RHUI にも出られない」を再現するため |
| 6 | Yum サーバのディスク | **システムディスク 1000GB（pd-standard）**。データディスクは分けない | ユーザー判断（2026-12-13）。停止中もかかるディスク代を抑えるため pd-standard（pd-balanced の約 4 割の単価）。GCE の RHEL イメージは起動時に自動でパーティションと FS を拡張する |
| 7 | マシンタイプ | Yum: e2-standard-2（8GB）、クライアント: e2-medium | Yum は dnf の依存解決と createrepo_c 用に少し多めにした |
| 8 | ログイン | OS Login 無効＋インスタンスメタデータの鍵＋IAP | gmail アカウントは組織のドメイン制限で OS Login を使えない。鍵は検証専用のもの（scratchpad） |
| 9 | 内部設定 | IAP SSH 経由のシェルスクリプト（`scripts/`） | ローカルに Ansible がないため。Ansible 化しやすい粒度で書く |
| 10 | Squid | 第 1 段階で Yum サーバに入れて、動作だけ確認する | WSUS の上位プロキシの候補。Windows 側の検証（windows-patch-test）は独立した環境で、Squid は使わない |

## 3. 検証項目（第 1 段階）

依頼書の論点番号（4-x-y）との対応も書く。**【要承認】** の項目は実施前に確認を取る。

| No | 内容 | 論点 |
|---|---|---|
| T0 | 各 VM の初期状態を記録（OS 版、RHUI クライアントパッケージ、repo 定義、`/etc/dnf/vars`、証明書のパス、`dnf repolist`） | 4-1-1, 4-1-5 |
| T1 | RHUI の宛先と経路（DNS で引いた IP、NAT 経由で届くか、限定公開の Google アクセスで届くか） | 2-1 経路 |
| T2 | RHUI の認証方式：クライアント証明書あり／なしで `repomd.xml` を curl し、GPG 鍵が関係しないことを確かめる | 4-1-1 |
| T3 | RHEL 8 の証明書で、RHEL 10（と 9）のリポジトリ URL にアクセスできるか（curl で応答コードを見るだけ） | 4-1-2 |
| T4 | **【要承認】** RHEL 10.2 の RHUI 証明書と repo 定義を Yum サーバ（RHEL 8）に置いて、RHEL10 のパッケージをダウンロードできるか（技術的に可能かの確認。規約上の扱いは別途整理） | 4-1-3 |
| T5 | RHEL8 のパッケージを手動でダウンロード（`dnf download --resolve` など）し、`createrepo_c` でリポジトリを作る。AppStream のモジュール情報（modules.yaml）の扱いを確認 | 4-3-1, 4-3-2 |
| T6 | RHEL10 のパッケージ署名を RHEL8 の rpm で検証できるか（`rpm -K`） | 4-1-4 |
| T7 | クライアント RHEL 8：RHUI の repo を無効化してローカル repo を参照。`dnf check-update`／install／モジュール（`dnf module list`）が動くか | 4-2-1〜4, 4-3-1 |
| T8 | クライアント 10.2：同上。RHUI クライアントパッケージの更新で repo が再び有効にならないか | 4-2-1 |
| T9 | Squid：Microsoft Update のドメインだけ許可し、クライアントから curl で許可／拒否を確認（WSUS 用プロキシの候補） | — |
| T10 | システムディスクのオンライン拡張（`gcloud compute disks resize` → 自動拡張または growpart＋xfs_growfs） | 4-3-3 |

T4 は、RHEL10 のライセンスを持たないインスタンスで RHEL10 のコンテンツを取ることになる。技術的に動いても規約上許されない可能性があるので、実施前に確認を取る。代わりの案（バージョンごとに取得用インスタンスを使うなど）も結果に整理する。

## 4. 構築手順

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # project_id と鍵のパスを設定
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform init && terraform plan && terraform apply

# 内部設定（IAP SSH 経由）
../scripts/ssh.sh ptc-yum 'sudo bash -s' < ../scripts/yum-server-setup.sh
```

SSH は `scripts/ssh.sh <VM 名> [コマンド]`（IAP トンネル＋検証専用鍵）。

## 5. ディスク容量の考え方（推測。検証で実測して更新する）

都度手動でダウンロードする運用なので、容量は「ダウンロードしたパッケージ × 残す世代数」で決まる。全体同期した場合の目安は次のとおり（参考）。

| 対象 | 範囲 | 概算 |
|---|---|---|
| RHEL8 baseos＋appstream（rpms、全版） | 8.0〜8.10 の全パッケージ | 150〜250GB |
| RHEL9 baseos＋appstream | | 100〜200GB |
| RHEL10 baseos＋appstream | 10.0〜 | 現時点で 20〜50GB、毎年増える |
| `--newest-only` にした場合 | 最新版だけ | 各版 15〜30GB 程度 |

→ 1000GB あれば、3 バージョンを全体同期しても収まる見込み。

## 6. 後片付け

検証が終わったら結果を RESULTS.md / knowledge.md に書き、`terraform destroy` する。
