# Windows Server 2025 の最新パッチ：カタログの検索方法と公開情報

- 確認日: 2026-12-14
- 対象: Windows Server 2025 Datacenter（OS ビルド 26100.x）
- 結論: **2026-12-14 時点の最新の累積更新（LCU）は KB5143580（OS ビルド 26100.34034、2026-12-10 公開、定例外＝OOB）**。.NET Framework の最新は KB5137282（2026-12-08）

## 1. カタログ（catalog.update.microsoft.com）での検索

### 1.1 押さえておくこと

- **カタログでは、Windows Server 2025 は「Microsoft server operating system version 24H2」という名前で載っている**。製品欄は「Microsoft Server Operating System-24H2」。
- 「Windows Server 2025」で検索すると、2008〜2012 R2 の更新プログラムやドライバー、Azure File Sync などが 1,000 件以上出て、目的の LCU は探せない（2026-12-14 に確認）。

### 1.2 検索語（おすすめ順）

| # | 検索語 | 結果（2026-12-14） | 使いどころ |
|---|---|---|---|
| 1 | `KB5143580` | 1 件（目的の LCU だけ） | KB 番号が分かっているとき。**最も確実** |
| 2 | `2026-12 Cumulative Update for Microsoft server operating system version 24H2` | 5 件：OS の LCU 2 件（KB5143580、KB5134635）、.NET の LCU（x64、arm64）、Safe OS Dynamic Update | 月を指定して、その月の更新をまとめて見たいとき |
| 3 | `Cumulative Update for Microsoft server operating system version 24H2 for x64` | 過去分を含めて一覧で出る。「Last Updated」の列で新しい順に並べ替える | KB 番号が分からず、最新を探すとき |
| × | `Windows Server 2025` | 1,000 件以上。関係ないものばかり | 使わない |

### 1.3 検索結果から選ぶもの、選ばないもの

| 区分 | タイトルの例 | 今回 |
|---|---|---|
| OS の LCU（月例、B リリース） | `2026-12 Cumulative Update for Microsoft server operating system version 24H2 for x64-based Systems (KB5134635) (26100.34029)` | 下の OOB に含まれる |
| **OS の LCU（定例外、OOB）** | `2026-12 Cumulative Update ... (KB5143580) (26100.34034)` | **適用する（最新）** |
| .NET Framework の LCU | `2026-12 Cumulative Update for .NET Framework 3.5 and 4.8.1 for Microsoft server operating system version 24H2 for x64 (KB5137282)` | **適用する**（OS の LCU には含まれない。別の CVE が直っている） |
| arm64 用 | `... for arm64 ...` | 選ばない（GCE の VM は x64） |
| Safe OS / Setup Dynamic Update | `2026-12 Safe OS Dynamic Update ...` | 選ばない（インストールメディアや回復環境の更新用。稼働中の OS に当てるものではない） |
| Windows 11 version 24H2 用 | `... for Windows 11, version 24H2 ...` | 選ばない（クライアント OS 用。ビルド番号は同じ 26100 だが別物） |

- 「Last Updated」の列で新しい順に並べ替えると最新が分かる。ただし、同じ月に **B リリース（第 2 火曜）と OOB の 2 つがある**ことがある。今月がそれ。**ビルド番号（26100.xxxxx）が大きい方が新しい**。
- カタログで OOB の LCU の「Download」を押すと、**MSU が 2 つ出る**。
  - `windows11.0-kb5143580-x64_bb20f6fca5282bdfa7e60318a930a73da82e53e8.msu`（本体）
  - `windows11.0-kb5043080-x64_953449672073f8fb99badb4cc6d5d7849b9c83e8.msu`（**チェックポイント累積更新 KB5043080**。2024-09 版）
  - チェックポイント累積更新は、本体より先に入っていないといけない。2 つとも 1 つのフォルダに入れて DISM で入れると、DISM が順番を自動で解決する（§2 の 6）。
  - ファイル名の末尾（`_` の後ろの 40 桁）は、ファイルの SHA-1 ハッシュ。ダウンロード後に `Get-FileHash -Algorithm SHA1` で照合できる。
- SSU（サービススタック更新）は LCU に含まれている（KB5134634、26100.34029）。別にダウンロードする必要はない。

## 2. 最新であることの公開情報

| # | 情報源 | URL | 分かること |
|---|---|---|---|
| 1 | **Windows Server release information**（Microsoft Learn。2026-12-12 更新） | https://learn.microsoft.com/en-us/windows/release-health/windows-server-release-info | Windows Server 2025（26100）の表の先頭が「2026-12 OOB、2026-12-10、26100.34034、KB5143580」。その次が「2026-12 B、2026-12-08、26100.34029、KB5134635」。**最新の判断にはここを使うのがよい** |
| 2 | **Windows Server 2025 update history**（サポート技術情報） | https://support.microsoft.com/en-us/topic/windows-server-2025-update-history-10f58da7-e57b-4a9d-9c16-9f1dcd72d7d7 | 左のメニューの先頭が「December 10, 2026—KB5143580 (OS Build 26100.34034) Out-of-band」。その次が 12/8 の KB5134635、11/13 の KB5136489（OOB）、11/10 の KB5131080 |
| 3 | **KB5143580**（サポート技術情報） | https://support.microsoft.com/help/5143580 | 2026-12-10 公開の定例外のセキュリティ更新。中身は **KB5134635 ＋ IIS の脆弱性（CVE-2026-105519。認証なしでアプリのアクセス制限を回避できる）の修正**。SSU は自動で入る。カタログでは KB5043080 が前提として一緒に出る |
| 4 | KB5134635（サポート技術情報） | https://support.microsoft.com/help/5134635 | 2026-12-08 の月例 LCU。SQL Server のリンクサーバー接続が開いたままになる問題の修正などを含む |
| 5 | **KB5137282**（.NET Framework） | https://support.microsoft.com/help/5137282 | 2026-12-08 公開。.NET Framework 3.5／4.8.1 のリモートでコードが実行される脆弱性（CVE-2026-142748）を修正。**KB5143580 のページにも「.NET の更新も別に必要」と書かれている** |
| 6 | Windows Server 2025 known issues（Windows release health） | https://learn.microsoft.com/en-us/windows/release-health/status-windows-server-2025 | 2026-12-12 更新。12 月分の既知の問題は「SQL Server のリンクサーバー接続」だけで、KB5134635 以降で解決済み。OOB についての記載はない |
| 7 | チェックポイント累積更新の説明 | https://learn.microsoft.com/windows/deployment/update/catalog-checkpoint-cumulative-updates | カタログからダウンロードすると、チェックポイント累積更新も一緒に出る理由と入れ方。(a) 全 MSU を 1 つのフォルダに置き、DISM `/PackagePath` で本体を指定してまとめて入れる（**この方法では WUSA を使わない**）、(b) チェックポイントから順に 1 つずつ入れる（DISM でも WUSA＝ダブルクリックでもよい） |
| 8 | MSRC セキュリティ更新プログラムガイド（2026 年 12 月） | https://msrc.microsoft.com/update-guide/releaseNote/2026-Dec | CVE の一覧。JavaScript で描画されるページのため、ツールでは中身を取れなかった（ブラウザで見る） |

### 補足

- KB の記事と Learn のドキュメントで、方法の番号が逆になっている。KB の記事では方法 1 が「1 つずつ順番に」、方法 2 が「DISM でまとめて」。Learn のチェックポイントの説明では方法 1 が「まとめて」、方法 2 が「1 つずつ」。引用するときは番号ではなく中身で書く。
- update history のページには既知の問題として「Address Windowing Extensions（AWE）を使うアプリ（メモリ内のページのロック（LPIM）を有効にした SQL Server など）でアクセス違反が起きることがある」が載っている（Microsoft が修正中）。12 月の KB のページには書かれていない。SQL Server を載せるサーバーに当てる前に確認すること。
- 不足している KB は、パッチを当てた後に Windows Update のスキャン（インストールはしない）で確認する（README の T5）。カタログからは OS の LCU と .NET の LCU の 2 つを取ってくれば、月例の範囲はそろう見込み。Defender の定義ファイルと悪意のあるソフトウェアの削除ツール（MSRT）はスキャンで出てくる見込み（検証で確認する）。

## 3. チェックポイント KB5043080 が必要かどうかの判断（出典つき）

| 判断 | 出典と原文 |
|---|---|
| KB5043080 は OS ビルド 26100.1742 | https://support.microsoft.com/help/5043080 ：「September 10, 2024—KB5043080 (OS Build 26100.1742)」 |
| **26100.1742 以上なら、本体（KB5143580）だけで入る** | https://learn.microsoft.com/windows/deployment/update/catalog-checkpoint-cumulative-updates ：「a post-checkpoint latest cumulative update can be applied to images/devices that are on that checkpoint or on a subsequent latest cumulative update.」。**検証でも確認**（RESULTS の T4：DISM が「Not applicable」と判定、T6：WUSA で本体だけを当てて成功） |
| 26100.1742 より古ければ、KB5043080 を先に当てる | https://support.microsoft.com/help/5143580 ：「Install the checkpoint cumulative updates in order before installing the target cumulative update.」、ダブルクリックの方法：「Double-click each file in the following order to install that update」。Learn の同じページ：「This method requires you to install all the .msu files sequentially, with the checkpoint update file first.」 |
| 既に入っているチェックポイントをダブルクリックした場合 | https://support.microsoft.com/help/5143580 ：「If a required checkpoint cumulative update is already present, a message will indicate that the update is already installed.」（このイメージで WUSA を使った場合に、実際にどの文言が出るかは未確認） |
| 間に再起動が必要か | **どのページにも書かれていない**（2026-12-14 確認） |
| WUSA の扱い | Learn のページの、まとめて入れる方法の直後に「Don't use Windows Update Standalone Installer. It's not fully supported for this method.」とある。一方、1 つずつ入れる方法では「by using either DISM or the Windows Update Standalone Installer」とあり、WUSA を使ってよいと読める。**WUSA を使うのは、1 つずつ入れる場合だけにする** |

- 上の表は、公開情報と検証結果を組み合わせたもの。「26100.1742 以上ならチェックポイントは不要」と、この言い方で明記したページは見つからなかった。
