# ナレッジ：Windows Server 2025 のパッチ（カタログからの手動適用）

- 作成日: 2026-12-14
- 検証の詳細: [RESULTS.md](RESULTS.md)、経緯: [HISTORY.md](HISTORY.md)

## 0. 用語集（略語）

### Windows のパッチの基本

| 用語 | 正式名 | ひとことで |
|---|---|---|
| KB | Knowledge Base | 更新プログラムの番号（例：KB5143580）。同じ番号の解説記事がある |
| LCU | Latest Cumulative Update（最新の累積更新） | 毎月の OS のパッチ。過去の修正をすべて含むので、最新の 1 つを当てればよい |
| CU | Cumulative Update（累積更新） | LCU と同じ意味で使われることが多い |
| SSU | Servicing Stack Update（サービス スタック更新） | 「更新をインストールする仕組み」自体の更新。2025 では LCU に同梱（§4） |
| チェックポイント累積更新 | Checkpoint Cumulative Update | 累積の起点になる LCU（2025 では KB5043080）。それより古いサーバーだけ、先に当てる必要がある |
| MSU | Microsoft Update Standalone Package | カタログからダウンロードする更新のファイル（`.msu`） |
| .NET | .NET Framework | アプリが使う実行基盤。OS とは別の累積更新（例：KB5137282）がある |

### 配布のタイミング

| 用語 | 意味 |
|---|---|
| Patch Tuesday | 毎月第 2 火曜（米国時間）の月例パッチの公開日。日本では水曜の朝 |
| B（B リリース） | 月例のセキュリティ更新（第 2 週） |
| D（D リリース） | 任意のプレビュー更新（第 4 週）。2025 の表には出てこない |
| OOB | Out-of-band（定例外）。緊急で月例とは別に出る更新。これも累積 |
| ビルド番号／UBR | 「26100.34034」の後ろの数字が UBR（Update Build Revision）。大きいほど新しいパッチ |

### サポートの種類

| 用語 | 正式名 | ひとことで |
|---|---|---|
| LTSC | Long-Term Servicing Channel | 普通の Windows Server。10 年サポート（5 年＋延長 5 年）。2025 Datacenter はこれ |
| AC | Annual Channel | 毎年出る、コンテナーホスト向けの版。24 か月サポート |

### パッチを当てる道具

| 用語 | 正式名 | ひとことで |
|---|---|---|
| WUSA | Windows Update Standalone Installer | MSU をダブルクリックしたときに動くもの |
| DISM | Deployment Image Servicing and Management | コマンドで更新を入れる道具。チェックポイントの要否も自分で判断する |
| CBS | Component Based Servicing | Windows の部品の管理と更新の仕組み（SSU が更新する本体） |
| TrustedInstaller / TiWorker | — | CBS の実際の処理を行うプロセス。適用中に重くなる |

### 配布の仕組み

| 用語 | 正式名 | ひとことで |
|---|---|---|
| WU | Windows Update | Windows 本体の更新を配る仕組み |
| MU | Microsoft Update | WU に加えて、Office や PowerShell 7 などの Microsoft 製品も配る |
| WSUS | Windows Server Update Services | 社内で更新を中継して配るサーバー |
| カタログ | Microsoft Update Catalog | 更新を手動でダウンロードできるサイト |
| Dynamic Update | — | インストールメディア用の更新。稼働中のサーバーには当てない |

### セキュリティ

| 用語 | 正式名 | ひとことで |
|---|---|---|
| CVE | Common Vulnerabilities and Exposures | 脆弱性の番号（例：CVE-2026-105519） |
| MSRC | Microsoft Security Response Center | Microsoft のセキュリティ対応の窓口。脆弱性と重要度を公開している |
| MSRT | Malicious Software Removal Tool | 悪意のあるソフトウェアの削除ツール（KB890830）。月 1 回出る駆除ツール |
| Defender のプラットフォーム／定義ファイル | — | ウイルス対策の本体（KB4052623）と、ウイルスのパターン（KB2267602） |
| ホットパッチ | Hotpatch | 再起動なしでパッチを当てる仕組み（有償。Azure Arc が必要） |

### Google Cloud 側（今回の検証環境）

| 用語 | 正式名 | ひとことで |
|---|---|---|
| GCE | Google Compute Engine | 仮想マシン（VM） |
| GCS | Google Cloud Storage | ファイルを置くストレージ（バケット） |
| IAP | Identity-Aware Proxy | 外部 IP なしで VM に SSH や RDP で入るための入口 |
| Cloud NAT | — | 外部 IP のない VM がインターネットに出るための出口 |
| SA | Service Account | VM などに付ける、人ではないアカウント |
| UBLA | Uniform Bucket-Level Access | バケットの権限を IAM だけで管理する設定 |
| PGA | Private Google Access（限定公開の Google アクセス） | インターネットに出ずに Google の API（GCS など）に届く設定 |

## 1. 最新のパッチ（OS、.NET）を調べる簡単な方法

### 方法 1：Microsoft Learn の「Windows Server release information」（OS。一番簡単）

- URL: https://learn.microsoft.com/en-us/windows/release-health/windows-server-release-info
- 「Windows Server 2025 (OS build 26100)」の表の**先頭の行が、最新の OS の累積更新**。KB 番号、ビルド番号、公開日、種類（B＝月例、OOB＝定例外）が 1 行で分かる。
- 2026-12-14 時点の先頭：`2026-12 OOB | 2026-12-10 | 26100.34034 | KB5143580`
- **.NET はこの表に載らない**（方法 2 か 3 で調べる）。

### 「Windows Server release information」の表の見方

表の列は「Servicing option | Update type | Availability date | Build | KB article」。

| 列 | 意味 | 値 |
|---|---|---|
| **Servicing option** | サポートの種類（チャネル） | **LTSC**（Long-Term Servicing Channel。メインストリーム 5 年＋延長 5 年。Windows Server 2025 Datacenter はこれ）／AC（Annual Channel。コンテナーホスト向けの Server Core 専用版。24 か月） |
| **Update type** | 何月の、どの枠で出た累積更新か（例：`2026-12 B`） | **B**＝月例のセキュリティ更新（第 2 火曜。Patch Tuesday）／**D**＝任意のプレビュー（第 4 週。セキュリティ以外の修正の先行版）／**OOB**＝定例外（随時。これも累積更新） |
| Availability date | 公開日 | |
| Build | OS ビルド（26100.xxxxx） | 大きいほど新しい |
| KB article | KB 番号 | |

- 出典：同じページの説明（「B is the second week of the month; D is the fourth week of the month」「Out-of-band updates are referenced as OOB.」）、月例の更新の周期の説明 https://learn.microsoft.com/en-us/windows/deployment/update/release-cycle 、チャネルの比較 https://learn.microsoft.com/en-us/windows-server/get-started/servicing-channels-comparison （2026-12-14 確認）
- **Windows Server 2025 の表には D がなく、2026 年 9 月〜12 月は毎月、B の数日〜2 週間後に OOB が出ている**（9/14、10/26、11/13、12/10）。**「B が出たから最新」とは限らない**ので、当てる直前に表の先頭の行を確認する。
- OOB も累積更新なので、B を飛ばして OOB だけ当てればよい（今回は KB5134635 を当てず、KB5143580 だけを当てた）。
- OOB が必ずセキュリティの修正とは限らない。カタログの分類では、2026-11（KB5136489）と 2026-09（KB5129235）の OOB は「Updates」（不具合の修正）、2026-12（KB5143580）は「Security Updates」だった。

### 方法 2：Microsoft Update Catalog で検索する（OS と .NET の両方）

| 調べるもの | 検索クエリ（そのまま開ける URL） | 見方 |
|---|---|---|
| **OS と .NET をまとめて** | [Cumulative Update for Microsoft server operating system version 24H2 for x64](https://www.catalog.update.microsoft.com/Search.aspx?q=Cumulative%20Update%20for%20Microsoft%20server%20operating%20system%20version%2024H2%20for%20x64) | 「Last Updated」で新しい順に並べ替える。OS の LCU と .NET の LCU が両方出る |
| .NET だけ | [.NET Framework server operating system version 24H2 x64](https://www.catalog.update.microsoft.com/Search.aspx?q=.NET%20Framework%20server%20operating%20system%20version%2024H2%20x64) | x64 の .NET の LCU だけが出る（2026-12-14 時点で 14 件） |
| ある月の分 | [2026-12 Cumulative Update for Microsoft server operating system version 24H2](https://www.catalog.update.microsoft.com/Search.aspx?q=2026-12%20Cumulative%20Update%20for%20Microsoft%20server%20operating%20system%20version%2024H2) | 先頭の `2026-12` を変えれば、ほかの月も見られる |

### 方法 3：インターネットに出られる検証用サーバーで、Windows Update にスキャンさせる

同じ OS、同じ構成の検証用サーバー（今回の GCE の VM など）で、PowerShell（管理者）から次を実行する。**インストールはしない**。

```powershell
$s = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
$s.Search("IsInstalled=0 and IsHidden=0").Updates | ForEach-Object { $_.Title }
```

- そのサーバーに足りないもの（＝当てるべき最新の OS と .NET の更新）が一覧で出る。T1 では「2026-12 Security Update (KB5143580)」と「2026-12 .NET Framework Security Update (KB5137282)」が出た。
- Defender、MSRT などの、月例以外のものも出る（[patch-reccomends.md](patch-reccomends.md) §5）。
- 「設定」→「Windows Update」→「更新プログラムのチェック」でも同じ一覧が見られる。ただし「ダウンロードしてインストール」は押さない。

### おすすめの組み合わせ

1. **方法 1** で、OS の最新の KB 番号とビルド番号を確認する（定例外が出ていないかもここで分かる）。
2. **方法 2** の「OS と .NET をまとめて」のクエリで、.NET の最新を確認する。そのままダウンロードする。
3. 余裕があれば **方法 3** で、漏れがないことを確かめる。

## 2. 調べるときの落とし穴

| # | 落とし穴 | 対処 |
|---|---|---|
| 1 | **カタログで「Windows Server 2025」と検索しても見つからない**（関係ない結果が 1,000 件以上出る） | カタログ上の名前は「**Microsoft server operating system version 24H2**」 |
| 2 | **同じ月に OS の LCU が 2 つある**ことがある（月例の B と定例外の OOB。2026-12 は KB5134635 と KB5143580） | **ビルド番号（26100.xxxxx）が大きい方が新しい**。OOB は B の内容も含んでいる |
| 3 | **.NET の LCU は毎月は出ない**（2026 年は 9 月、10 月、12 月に出て、11 月はなし） | 「今月の .NET がない」＝見落としではない。最新の月のものを当てる |
| 4 | .NET の KB は、**同じ KB 番号で Windows 11 用と Server 用、x64 用と arm64 用がある**（KB5137282 は 6 行） | 「**for Microsoft server operating system version 24H2 for x64**」の行を選ぶ。Windows 11 24H2 の x64 用はサイズまで同じ |
| 5 | **検索語が長すぎると 0 件になる**（.NET のタイトルを丸ごと入れたら 0 件） | 短めの語にする（§1 の表のクエリ） |
| 6 | OS の LCU をダウンロードすると、**チェックポイント累積更新（KB5043080）も一緒に出る** | 適用先が 26100.1742 以上なら不要（[patch-reccomends.md](patch-reccomends.md) §3） |
| 7 | 「Dynamic Update」（Safe OS／Setup）も検索結果に出る | インストールメディア用。稼働中のサーバーには当てない |
| 8 | Windows Update での表記とカタログでの表記が違う（WU：「2026-12 Security Update (KB5143580)」、カタログ：「2026-12 Cumulative Update for Microsoft server operating system ...」） | KB 番号で照合する |

## 3. サーバーに今何が入っているかを確かめる

| 確認 | GUI | コマンド |
|---|---|---|
| OS のビルド | `winver` →「OS ビルド 26100.xxxxx」 | `(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR` |
| 入っている KB | 「コントロール パネル」→「プログラム」→「インストールされた更新プログラムを表示」 | `Get-HotFix` |
| .NET の累積更新の版 | — | `(Get-Item "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\mscorlib.dll").VersionInfo.FileVersion`（2026-10：4.8.9363、2026-12：4.8.9366） |

- ビルド番号の末尾（UBR）と KB の対応は、方法 1 の表で調べられる（例：33650 → 2026-10 の KB5126646、34034 → 2026-12 の KB5143580）。

## 4. サービススタック更新（SSU）

- **SSU（Servicing Stack Update）＝更新プログラムをインストールする仕組みそのもの**（CBS、TrustedInstaller、TiWorker など）の更新。新しい累積更新は新しい SSU を前提にすることがあるので、SSU が先に入る必要がある。
- Windows Server 2016、2019 の頃は、SSU が別の KB で配られ、**手動で先に入れる**必要があった。**Windows Server 2022 以降（2025 も）は、SSU が LCU の MSU に同梱**されていて、LCU を入れると自動で SSU → LCU の順に入る。
- KB5143580 の記事にある **KB5134634（26100.34029）は、同梱されている SSU のこと**。別に用意する必要はない。**カタログで「KB5134634」と検索しても 0 件**（単独では配布されていない。2026-12-14 確認）。
- 検証での動き（T9 の Setup のイベントログ、UTC）：11:59 に KB5134634 のステージングを開始 → 12:05 に Installed → 12:06 から KB5143580 の処理を開始。当てた後は `Get-HotFix` に KB5134634 も出る。DISM では `ServicingStack` が 26100.33634 → 26100.34029 になった。
- **SSU はアンインストールできない**。LCU を削除しても SSU は新しいまま残る。完全に元に戻すには、スナップショットやバックアップから戻す。
