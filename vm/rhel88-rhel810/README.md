# GCE の RHEL 8：8.8 と 8.10 の調査

PJ 要件は RHEL 8.8 だが、GCE で RHEL 8 を構築すると 8.10 になった。その理由と回避策を整理する。
VM は gcloud CLI で 1 台だけ構築して確認した（Terraform 管理外）。

- 作成日: 2026-12-17
- 実機確認の詳細: [RESULTS.md](RESULTS.md)、経緯: [HISTORY.md](HISTORY.md)、費用: [COST.md](COST.md)
- 想定用途: ① 社内向け Yum リポジトリサーバ、② Datadog 中継サーバ、③ Vision One 中継サーバ

## 0. 結論（要約）

| 問い | 答え |
|---|---|
| 今 `rhel-8` で作ると 8.10 になるか | **なる**。8.10 は RHEL 8 の最終マイナーリリースなので、今後もずっと 8.10 |
| 8.8 だった時期はあるか | **ある。2023-06-15 から 2023-11-13 のイメージ**（9 個）。その後 2023-11-15 から 8.9、2024-06-11 から 8.10 |
| 8.8 に固定できるか | 旧イメージを名前で指定して作れば 8.8 になる。ただし `dnf update` を 1 回行うと 8.10 になる。`releasever=8.8` で固定すれば 8.8 のままにできるが、**通常版ライセンスでは 2023-11 以降のセキュリティ修正が入らない** |
| 8.8 で修正を受け続ける方法 | **SAP 版イメージ（`rhel-8-8-sap-ha`）だけ**。E4S のリポジトリで 2027-05-31 まで修正が出る。ライセンス料は通常版の約 1.56 倍で、用途の制約もある（§4） |
| 推奨 | **8.10 で構築し、PJ 要件を「RHEL 8（8.10）」に変更する**。3 用途とも 8.8 に依存する理由は見当たらない（§5） |

## 1. GCE の RHEL 8 イメージの仕組み

- 通常版は `rhel-cloud` プロジェクトの `rhel-8` ファミリーで、**常に最新のマイナーリリースで作られる**。イメージ名（`rhel-8-vYYYYMMDD`）にもマイナーバージョンは出ない。
- Google のドキュメントにも「RHEL images are always built with the latest RHEL packages ... Currently, you cannot pin a VM to a point release.」とある。
- RHEL 8 には EUS 版のイメージファミリーがない。EUS 版があるのは 9.4 以降と 10.x だけ。
- マイナーバージョンが決まったイメージは SAP 版（`rhel-sap-cloud`）だけ。`rhel-8-8-sap-ha`（サポート 2027-05 まで）と `rhel-8-10-sap-ha`（2029-05 まで）がある。
- 古いイメージは DEPRECATED になるが削除されていない。`--image=<名前>` で直接指定すれば今も使える（ファミリー指定では選べない）。

### イメージとマイナーバージョンの対応（実機確認）

| イメージ | バージョン | カーネル |
|---|---|---|
| rhel-8-v20230509 以前 | 8.7 以前 | 4.18.0-425 |
| **rhel-8-v20230615 〜 v20231113** | **8.8** | 4.18.0-477 |
| rhel-8-v20231115 〜 v20240515 | 8.9 | 4.18.0-513 |
| **rhel-8-v20240611 以降** | **8.10** | 4.18.0-553 |

## 2. Red Hat のサポート期限（8.8 / 8.10）

| 対象 | 期限 | 状態（2026-12） |
|---|---|---|
| RHEL 8.8 の通常サポート | 8.9 のリリース（2023-11）まで | 終了 |
| RHEL 8.8 EUS | 2025-05-31 | **終了** |
| RHEL 8.8 E4S（Update Services for SAP Solutions） | 2027-05-31 | 継続中（RHEL 8 で最後の E4S） |
| RHEL 8.10（RHEL 8 の Maintenance Support） | 2029-05-31 | 継続中 |

出典: Red Hat「Red Hat Enterprise Linux Life Cycle」「Legacy Extended Support Offerings」、Google Cloud「Operating system details」

## 3. 8.8 にする方法と問題点

| # | 方法 | 8.8 を保てるか | セキュリティ修正 | 費用 | 評価 |
|---|---|---|---|---|---|
| A | 通常イメージ（`rhel-8` ファミリー） | ×（8.10 になる） | ○ | 通常 | — |
| B | 旧イメージを名前で指定（`rhel-8-v20231113`）。何もしない | △（`dnf update` すると 8.10 になる） | ○（ただし 8.10 になる） | 通常 | 意味が薄い |
| C | B に `releasever=8.8` を追加して固定 | ○ | **×（2023-11 で凍結）** | 通常 | **非推奨**：3 年分の CVE が未修正のまま |
| D | B にパッケージの versionlock / exclude を追加 | ○ | × | 通常 | C と同じ問題 |
| E | **SAP 版 `rhel-8-8-sap-ha`** | ○（最初から releasever=8.8） | ○（E4S。2027-05-31 まで） | ライセンス料 約 1.56 倍 | 条件付きで可（§4） |
| F | 通常版で EUS/E4S のリポジトリを使う | — | — | — | **不可**（通常版の証明書では 403） |
| G | BYOS（自社の Red Hat サブスクリプション）で 8.8 EUS/E4S を使う | ○ | EUS は終了済み、E4S は SAP 用サブスクリプションが要る | 別途契約 | 現実的でない |

### 固定の手順（参考）

```bash
# C：releasever を固定（通常版。修正は来ないので非推奨）
echo 8.8 | sudo tee /etc/dnf/vars/releasever
sudo dnf clean all

# E：SAP 版で構築（releasever=8.8 は設定済み）
gcloud compute instances create <name> --image-family=rhel-8-8-sap-ha --image-project=rhel-sap-cloud ...
```

## 4. SAP 版（E）を使う場合の注意

- 「RHEL for SAP with High Availability and Update Services」のライセンスで、本来は SAP ワークロード向けの製品。SAP 以外の用途に使ってよいかは、**Red Hat / Google の利用規約を PJ として確認する必要がある**（本調査では未確認）。
- サポートは **2027-05-31 で終わる**。そこから先は 8.10 か RHEL 9 以降へ移行が必要になる。つまり 8.8 を選んでも、1 年半後に今回と同じ移行作業が発生する。
- 単価は RHEL 8 の $0.0144/vCPU 時に対して $0.0225/vCPU 時（2 vCPU 常時稼働なら、ライセンス料が月 約 $21 → 約 $33）。
- リポジトリ名が `*-e4s-rhui-*` になる。中間 Yum サーバでの取得方法・URL が通常版と変わる。

## 5. 8.8 と 8.10 の差異と、3 用途への影響

### 5.1 OS 全体の差異（8.8 の凍結リポジトリと現在の 8.10 を実機で比較）

| 観点 | 8.8 | 8.10 | 影響 |
|---|---|---|---|
| カーネル | 4.18.0-477 | 4.18.0-553 | カーネルモジュールを使う製品（セキュリティエージェント等）は対応カーネル表の確認が必要 |
| glibc / openssl / systemd | 2.28 / 1.1.1k / 239 | 同じ（修正版のみ） | ABI 互換。アプリの再ビルドは不要 |
| 既定のランタイム（python3.6、nodejs 10、php 7.2、postgresql 10、mariadb 10.3、nginx 1.14） | — | **同じ** | ストリームを切り替えなければ変わらない |
| 修正版だけ上がるもの | mysql 8.0.32、java-17 17.0.9、java-11 11.0.21、python3.11 3.11.2、httpd 2.4.37-56、squid 4.15-6 | mysql 8.0.46、java-17 17.0.21、java-11 11.0.25、python3.11 3.11.13、httpd 2.4.37-65、squid 4.15-10 | 同じ系列の中のバグ修正・CVE 修正 |
| 8.10 で追加されたもの | — | python3.12、gcc-toolset-13/14、java-21、dotnet 8/9、モジュール（nodejs:20〜26、php:8.2、ruby:3.3、postgresql:16、mariadb:10.11、mysql:8.4、nginx:1.24） | 追加だけ。8.8 にあって 8.10 で消えたモジュールはない |

- RHEL のマイナーアップデートでは ABI 互換が保たれる（Red Hat のアプリ互換性ポリシー）。上の表の実測もそのとおりで、既定パッケージのメジャーバージョンは変わらない。
- Red Hat のリリースノートは取得できなかった（403）ので、表は実機のパッケージ比較による。

### 5.2 用途ごとの影響

| 用途 | 主な構成要素 | 8.10 にした場合の影響 | 8.8 に固定した場合のリスク |
|---|---|---|---|
| ① Yum リポジトリサーバ | httpd 2.4.37、createrepo_c、dnf-plugins-core、（squid） | **なし**。httpd・squid は同じ系列 | 配る内容は、サーバ自身の OS バージョンではなく取得元の URL で決まる。releasever=8.8 で固定すると `$releasever` も 8.8 に展開される。その状態でクライアント向けに RHUI から取得すると、**凍結された 8.8 の内容を配ってしまう**おそれがある |
| ② Datadog 中継サーバ | Squid（Datadog 推奨のプロキシ）または Datadog Agent | **なし**。Datadog Agent 7 は RHEL 8 を OS バージョン単位でサポートしている（マイナー指定なし） | 外部に出るサーバなので、openssl・squid の CVE が未修正のまま残るリスクが大きい |
| ③ Vision One 中継サーバ | Server & Workload Protection エージェント（Relay 機能）または Squid | **影響なし**。エージェント 20.0 の対応カーネル一覧に 8.10 の最新カーネル `553.200.1` まで入っている（x86_64）。Relay 機能も RHEL 8（64-bit）に対応している（[middle-effects.md](middle-effects.md) §3.1） | エージェントは「ベンダーがサポートしている OS」が前提なので、サポートが切れた 8.8 カーネル（477.27）は対応外になるリスクがある |

- ③の Trend Micro のカーネル対応表は、ユーザーが印刷した PDF と公開 JSON で確認した（[middle-effects.md](middle-effects.md) §3.1）。

## 6. 推奨とお客様への説明案

1. **8.10 で構築する（推奨）**。
   - 8.8 は通常サポートが 2023-11、EUS が 2025-05 に終わっている。GCE の通常版で 8.8 に固定すると、セキュリティ修正が届かない状態になる。
   - 8.10 は RHEL 8 の最終版で、2029-05 まで修正が出る。8.8 とは ABI 互換で、3 用途の構成要素（httpd・squid・エージェント）も同じ系列のまま。
   - PJ 要件の「8.8」は、作成時点の最新版という意味で書かれた可能性がある。「RHEL 8（最新マイナー＝8.10）」への変更を相談する。
2. **どうしても 8.8 が必要な場合**は、SAP 版 `rhel-8-8-sap-ha` を使う。ただし次の 3 点を合意しておく。
   - 規約（SAP 以外の用途で使ってよいか）
   - 費用（ライセンス料 約 1.56 倍）
   - 2027-05-31 のサポート終了後の移行計画
3. 通常版の 8.8 に releasever で固定する方法（C/D）は、**セキュリティ上採用しない**。

## 7. 構築コマンド（今回の確認用）

```bash
# 8.8 時代の旧イメージ（DEPRECATED）を名前で指定して作成。境界のイメージはディスクとして追加でアタッチした
gcloud compute instances create r88chk --zone=asia-northeast1-b --machine-type=e2-medium \
  --subnet=wpt-subnet --no-address \
  --image=rhel-8-v20231113 --image-project=rhel-cloud --boot-disk-size=20GB --boot-disk-type=pd-balanced \
  --metadata=enable-oslogin=FALSE,block-project-ssh-keys=TRUE --metadata-from-file=ssh-keys=<鍵ファイル> \
  --create-disk=image=projects/rhel-cloud/global/images/rhel-8-v20230615,device-name=v20230615,auto-delete=yes,type=pd-standard \
  ...（他のイメージも同様。SAP 版は projects/rhel-sap-cloud/global/images/rhel-8-8-sap-v20261215）

# OS 内で各ディスクを読み取り専用で mount（XFS の UUID が重複するので nouuid）
sudo mount -o ro,nouuid /dev/sdc2 /mnt/v20230615 && cat /mnt/v20230615/etc/redhat-release
```

- asia-northeast1-a は e2-medium の在庫切れ（ZONE_RESOURCE_POOL_EXHAUSTED）だったので、-b で作成した。
- wpt-vpc（Cloud NAT あり、IAP SSH を許可）を借りて使った。
