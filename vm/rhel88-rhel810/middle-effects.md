# RHEL 8.8 → 8.10 の差異とミドルウェア・用途への影響

- 作成日: 2026-12-17
- 対象用途: ① 社内向け Yum リポジトリサーバ、② Datadog 中継サーバ、③ Vision One 中継サーバ
- 根拠: GCE 上の検証 VM `r88chk` で、8.8 のリポジトリ（`dist/rhel8/rhui/8.8`、2023-11 で凍結）と、現在の 8.10 のリポジトリのパッケージを比較した。あわせて各ベンダーの公開ドキュメントも確認した。詳細は [RESULTS.md](RESULTS.md) と [README.md](README.md) を参照。

## 1. 前提（質問への回答の要約）

| 問い | 答え |
|---|---|
| 今 `rhel-8` で作ると 8.10 になるか | なる。8.10 は RHEL 8 の最終マイナーリリースなので、今後もずっと 8.10。Google も「通常の RHEL イメージはマイナーバージョンに固定できない」と明記している |
| 8.8 だった時期 | **2023-06-15 から 2023-11-13 までのイメージ**。2023-11-15 から 8.9、2024-06-11 から 8.10（イメージの中身を実機で確認） |
| 8.8 に固定できるか | 古いイメージを名前で指定すれば作れるが、`dnf update` で 8.10 になる。`releasever=8.8` で固定すれば 8.8 のままにできるが、通常版のリポジトリは 2023-11 で止まっているので、**約 3 年分のセキュリティ修正が入らない** |
| 8.8 の延長サポート | EUS は 2025-05-31 に終了済み。E4S は 2027-05-31 まで続くが、**通常版ライセンスでは EUS・E4S のリポジトリとも 403 で使えない** |
| 8.8 で修正を受け続ける唯一の方法 | SAP 版 `rhel-8-8-sap-ha`。次の 3 点が条件になる。① SAP 以外の用途で使ってよいかの規約確認（未確認）、② ライセンス料が約 1.56 倍、③ 2027-05-31 にサポートが終わり、その時点で移行作業が発生する |

## 2. 8.8 と 8.10 の差異（実機比較）

### 2.1 OS の基盤

| 観点 | 8.8 | 8.10 | 影響 |
|---|---|---|---|
| カーネル | 4.18.0-477 | 4.18.0-553 | カーネルモジュールを使う製品（セキュリティエージェント、バックアップ、ドライバ）は**対応カーネル表の確認が必要** |
| glibc | 2.28 | 2.28（修正版のみ） | ABI 互換。アプリの再ビルドは不要 |
| openssl | 1.1.1k | 1.1.1k（-19.el8_10） | 同じ系列 |
| systemd | 239 | 239（-82.el8_10） | 同じ系列 |

- RHEL はマイナーリリース間で互換性を保つ方針で、実測でもそのとおりだった。

### 2.2 既定のランタイム（ストリームを切り替えなければ変わらない）

| パッケージ | 8.8 | 8.10 |
|---|---|---|
| nodejs（既定） | 10.24.0 | 同じ |
| php（既定） | 7.2.24 | 同じ |
| nginx（既定） | 1.14.1 | 同じ |
| ruby（既定） | 2.5.9-110 | 2.5.9-119 |
| postgresql（既定） | 10.23-2 | 10.23-4 |
| mariadb（既定） | 10.3.39-1 | 10.3.39-2 |

### 2.3 修正版だけ上がるもの（同じ系列）

| パッケージ | 8.8 | 8.10 |
|---|---|---|
| mysql | 8.0.32 | 8.0.46 |
| java-17-openjdk | 17.0.9 | 17.0.21 |
| java-11-openjdk | 11.0.21 | 11.0.25 |
| python3.11 | 3.11.2 | 3.11.13 |
| httpd | 2.4.37-56 | 2.4.37-65 |
| squid | 4.15-6 | 4.15-10 |

### 2.4 8.10 で追加されたもの

- パッケージ: python3.12、gcc-toolset-13 / 14、java-21-openjdk、dotnet-sdk-8.0 / 9.0
- モジュールストリーム: nodejs:20/22/24/26、php:8.2、ruby:3.3、postgresql:16、mariadb:10.11、mysql:8.4、nginx:1.24
- **8.8 にあって 8.10 でなくなったモジュールはない**（追加だけ）

## 3. 用途ごとの影響

| 用途 | 主な構成要素 | 8.10 にした場合 | 8.8 に固定した場合の注意 |
|---|---|---|---|
| ① Yum リポジトリサーバ | httpd 2.4.37、createrepo_c、dnf-plugins-core、（squid） | **影響なし**。httpd・squid は同じ系列 | 配る内容は、サーバ自身の OS バージョンではなく取得元の URL で決まる。`releasever=8.8` に固定したサーバで `$releasever` を使って取得すると、**止まった 8.8 の中身をクライアントに配ってしまう**おそれがある |
| ② Datadog 中継サーバ | Squid（Datadog 推奨のプロキシ）または Datadog Agent | **影響なし**。Datadog Agent は RHEL 8 をマイナー指定なしでサポートしている。Squid も同じ 4.15 系 | 外部と通信するサーバなので、openssl・squid の脆弱性が修正されずに残るリスクが大きい |
| ③ Vision One 中継サーバ | Server & Workload Protection エージェント（Relay 機能）または Squid | **影響なし**。Relay 機能は RHEL 8（64-bit）に対応している。エージェント 20.0 の対応カーネル一覧には、8.10 のカーネルが 150 個入っており、最新の `553.200.1` も含まれる（§3.1） | 通常版の凍結カーネル（`477.27.1`）も一覧には入っているが、対応範囲は「OS ベンダーが提供する一般カーネルと RHEL の EUS カーネル」と書かれている。サポートが切れたカーネルには、今後の修正も新しいサポートパッケージも出ない |

### 3.1 Vision One（Deep Security Agent）の対応カーネル確認（2026-12-17）

ユーザーが印刷した PDF（`.terraform/Linuxカーネルの互換性 _ TrendAI™.pdf`、日本語版のページ）と、そこにリンクされている公開 JSON（`http://files.trendmicro.com/products/deepsecurity/en/kernel_support_list.json`）で確認した。

- PDF に書かれている対応範囲:
  - 一般カーネル: 対応 OS のベンダーが提供する汎用カーネル
  - 特定の拡張サポートカーネル: RHEL の **EUS** と SLES の LTSS
  - 上記以外のカーネルには、カーネルサポートパッケージを提供できない
  - 新しいカーネルが出ると、通常 2 週間以内にサポートパッケージを出す
- **E4S については明記されていない**。ただし JSON の一覧では、SAP 版のカーネル（`477.186.1`）も x86_64 で対応済みになっている（実態としては対応）。
- JSON の一覧で確認した結果（エージェント 20.0、`rhel8`、x86_64）:

| カーネル | 用途 | 対応 |
|---|---|---|
| 4.18.0-477.27.1.el8_8 | 通常版 8.8 の最後（releasever=8.8 で固定した場合） | ○ |
| 4.18.0-477.186.1.el8_8 | SAP 版 8.8（E4S）の最新 | ○ |
| 4.18.0-553.5.1.el8_10 | 最初の 8.10 | ○ |
| 4.18.0-553.200.1.el8_10 | 8.10 の最新（2026-12-16 のビルド） | ○ |

- 477 系は 83 個、553 系は 150 個のカーネルが一覧に入っている。
- **結論: x86_64 であれば、8.10 でも SAP 版 8.8 でも Vision One のエージェントは動く。** カーネルを更新する前に、一覧に入っているかを確認する運用にする。
- なお、aarch64 では SAP 版 8.8 の `477.186.1` が対応外（477 系は `477.97.1` まで）。

## 4. 推奨

1. **8.10 で構築し、PJ 要件を「RHEL 8（最新マイナー＝8.10）」に変えるよう相談する。**
   - 8.10 は 2029-05-31 まで修正が出る。8.8 とは互換性があり、3 用途の構成要素も同じ系列のまま。
2. どうしても 8.8 が必要な場合は SAP 版 `rhel-8-8-sap-ha` を使う。規約・費用・2027-05 以降の移行計画の 3 点を合意しておく。
3. 通常版の 8.8 に `releasever` や versionlock で固定する方法は、セキュリティ上採用しない。

## 5. 取得できなかったページ（手作業での確認が必要）

| ページ | URL | エラー | 補足 |
|---|---|---|---|
| Red Hat RHEL 8.9 リリースノート（新機能） | https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/8/html/8.9_release_notes/new-features | HTTP 403 | 自動取得が拒否された。ブラウザなら開ける見込み |
| Red Hat RHEL 8.9 リリースノート（概要） | https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/8/html/8.9_release_notes/overview | HTTP 403 | 同上 |
| Red Hat RHEL 8.10 リリースノート（新機能） | https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/8/html/8.10_release_notes/new-features | HTTP 403 | 同上 |
| Red Hat RHEL 8.10 リリースノート（概要） | https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/8/html/8.10_release_notes/overview | HTTP 403 | 同上 |
| Red Hat RHEL 8.10 リリースノート（非推奨機能） | https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/8/html/8.10_release_notes/deprecated-functionality | HTTP 403 | 同上（ページが存在するかも未確認） |
| Trend Vision One Linux カーネル互換性（英語） | https://docs.trendmicro.com/en-us/documentation/article/trend-vision-one-linux-kernel-compatibility | リダイレクトの繰り返し（10 回超） | **解決済み**: ユーザーが日本語版を PDF に印刷し、§3.1 で確認した |
| 同上（日本語版） | https://docs.trendmicro.com/ja-jp/documentation/article/trend-vision-one-linux-kernel-compatibility | （PDF で確認） | 同上 |

- 補足: Google の SAP 関連ページ https://docs.cloud.google.com/compute/docs/instances/sap は 404（URL が変わったとみられる）。SAP 版の規約と内容は別の方法で確認が必要。

## 6. 出典

- [Google Cloud: Operating system details](https://docs.cloud.google.com/compute/docs/images/os-details)
- [Google Cloud: Operating systems lifecycle](https://docs.cloud.google.com/compute/docs/images/os-image-lifecycle)
- [Red Hat Enterprise Linux Life Cycle](https://access.redhat.com/support/policy/updates/errata)
- [Red Hat Legacy Extended Support Offerings](https://access.redhat.com/support/policy/updates/errata_legacy)
- [Datadog: Agent Proxy Configuration](https://docs.datadoghq.com/agent/configuration/proxy/)
- [Datadog: Supported Platforms](https://docs.datadoghq.com/agent/supported_platforms/?tab=linux)
- [Trend Vision One: Supported features by platform (Linux)](https://docs.trendmicro.com/en-us/documentation/article/trend-vision-one-supported-features-linux-platform)
- [Trend Vision One: Linux カーネルの互換性（日本語）](https://docs.trendmicro.com/ja-jp/documentation/article/trend-vision-one-linux-kernel-compatibility)（PDF で確認）
- [Deep Security 対応カーネル一覧 JSON](http://files.trendmicro.com/products/deepsecurity/en/kernel_support_list.json)
- [Trend Vision One: SWP agent system requirements](https://docs.trendmicro.com/en-us/documentation/article/trend-vision-one-swp-agent-sys-requirements)
