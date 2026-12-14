# 当てるべきパッチ（Windows Server 2025、2026 年 12 月分）

- 作成日: 2026-12-14
- 対象: Windows Server 2025（24H2、OS ビルド 26100.x）。検証環境は `windows-server-2025-dc-v20261026`（26100.33650）
- 結論: **当てるのは次の 2 つ**。どちらも Microsoft Update Catalog から取得し、GCE 上で手動での適用を確認済み（CLI：[RESULTS.md](RESULTS.md) の T4〜T6、GUI：T9）

| # | KB | 内容 | 分類 | 適用後 |
|---|---|---|---|---|
| 1 | **KB5143580** | OS の累積更新（LCU）。2026-12-10 の定例外（OOB）リリース | Security Updates（重要度 Critical） | OS ビルド **26100.34034** |
| 2 | **KB5137282** | .NET Framework 3.5／4.8.1 の累積更新 | Security Updates | .NET 4.8.1（mscorlib **4.8.9366**） |

---

## 1. KB5143580：OS の累積更新

### 概要

| 項目 | 内容 |
|---|---|
| カタログのタイトル | 2026-12 Cumulative Update for Microsoft server operating system version 24H2 for x64-based Systems (KB5143580) (26100.34034) |
| 公開日 | 2026-12-10（定例外。12/8 の月例 KB5134635 の後に出た） |
| OS ビルド | 26100.34034 |
| 中身 | **12/8 の月例 KB5134635（26100.34029）の内容 ＋ IIS の脆弱性 CVE-2026-105519 の修正**（認証なしで、アプリのアクセス制限を回避できる脆弱性）。KB5134635 を飛ばして、これだけ当てればよい |
| 一緒に入るもの | サービススタック更新（SSU）**KB5134634**（26100.34029）。LCU に含まれていて自動で入る。別に取る必要はない |
| 前提 | チェックポイント累積更新 **KB5043080**（2024-09、26100.1742）。**適用先が 26100.1742 以上なら不要**（§3） |
| サイズ | 本体 1,983MB ＋ チェックポイント 509MB（カタログの表示は合計の 2,492MB） |
| 再起動 | 必要 |
| 適用時間（実測。n2-custom-6-32768、pd-balanced） | ダブルクリック（WUSA）：約 22〜25 分 ＋ 再起動 約 3 分／DISM：約 19 分 ＋ 再起動 約 2 分 |

### カタログ

| 用途 | リンク（検索クエリ付き） |
|---|---|
| **KB 番号で検索（1 件だけ出る）** | https://www.catalog.update.microsoft.com/Search.aspx?q=KB5143580 |
| 12 月分をまとめて見る（OS の LCU 2 つ、.NET、Safe OS Dynamic Update） | https://www.catalog.update.microsoft.com/Search.aspx?q=2026-12%20Cumulative%20Update%20for%20Microsoft%20server%20operating%20system%20version%2024H2 |
| 最新を探す（KB 番号が分からないとき。「Last Updated」で新しい順に並べ替える） | https://www.catalog.update.microsoft.com/Search.aspx?q=Cumulative%20Update%20for%20Microsoft%20server%20operating%20system%20version%2024H2%20for%20x64 |

- **「Windows Server 2025」では検索しない**。カタログ上の名前は「Microsoft server operating system version 24H2」で、関係ない結果が 1,000 件以上出る。
- 「Download」を押すと MSU が 2 つ出る。

| ファイル | SHA-1（ファイル名の末尾と同じ） | 署名 |
|---|---|---|
| `windows11.0-kb5143580-x64_bb20f6fca5282bdfa7e60318a930a73da82e53e8.msu`（本体） | bb20f6fca5282bdfa7e60318a930a73da82e53e8 | Microsoft Corporation（有効） |
| `windows11.0-kb5043080-x64_953449672073f8fb99badb4cc6d5d7849b9c83e8.msu`（チェックポイント） | 953449672073f8fb99badb4cc6d5d7849b9c83e8 | Microsoft Corporation（有効） |

### ドキュメント

| 文書 | URL |
|---|---|
| KB5143580 の記事（中身、入れ方、既知の問題） | https://support.microsoft.com/help/5143580 |
| KB5134635 の記事（12/8 の月例。KB5143580 に含まれる修正の一覧） | https://support.microsoft.com/help/5134635 |
| Windows Server 2025 update history（先頭が KB5143580） | https://support.microsoft.com/en-us/topic/windows-server-2025-update-history-10f58da7-e57b-4a9d-9c16-9f1dcd72d7d7 |
| **Windows Server release information**（最新のビルドの一覧。最新かどうかの判断はここ） | https://learn.microsoft.com/en-us/windows/release-health/windows-server-release-info |
| Windows Server 2025 の既知の問題 | https://learn.microsoft.com/en-us/windows/release-health/status-windows-server-2025 |
| チェックポイント累積更新の説明 | https://learn.microsoft.com/windows/deployment/update/catalog-checkpoint-cumulative-updates |
| MSRC セキュリティ更新プログラムガイド（2026 年 12 月） | https://msrc.microsoft.com/update-guide/releaseNote/2026-Dec |

### 注意

- update history のページの既知の問題：**Address Windowing Extensions（AWE）を使うアプリ（メモリ内のページのロック（LPIM）を有効にした SQL Server など）で、アクセス違反が起きることがある**（Microsoft が修正中）。SQL Server を載せたサーバーに当てる前に確認する。
- KB の記事の既知の問題：WSUS で同期エラーの詳細が表示されない（CVE-2025-59287 への対策で削除されたもの）。WSUS を使う場合だけ関係する。

---

## 2. KB5137282：.NET Framework の累積更新

### 概要

| 項目 | 内容 |
|---|---|
| カタログのタイトル | 2026-12 Cumulative Update for .NET Framework 3.5 and 4.8.1 for Microsoft server operating system version 24H2 for x64 (KB5137282) |
| 公開日 | 2026-12-08 |
| 中身 | .NET Framework のリモートでコードが実行される脆弱性 **CVE-2026-142748** の修正。カナダのタイムゾーンの夏時間のルールの修正（2027-01-01 の最初の 1 時間の UTC オフセットがずれる問題） |
| なぜ別に必要か | OS の LCU（KB5143580）には含まれない。KB5143580 の記事にも、.NET の更新は別に必要と書かれている |
| 前提 | .NET Framework 3.5 または 4.8.1 が入っていること（Windows Server 2025 には 4.8.1 が標準で入っている） |
| サイズ | 93MB |
| 再起動 | 必要（ファイルが使用中のとき） |
| 適用時間（実測） | 約 1 分 ＋ 再起動 約 30 秒 |

### カタログ

| 用途 | リンク（検索クエリ付き） |
|---|---|
| **KB 番号で検索** | https://www.catalog.update.microsoft.com/Search.aspx?q=KB5137282 |
| 12 月分をまとめて見る | https://www.catalog.update.microsoft.com/Search.aspx?q=2026-12%20Cumulative%20Update%20for%20.NET%20Framework%20Microsoft%20server%20operating%20system%20version%2024H2 |

- KB 番号で検索すると **6 行出る**（同じ KB 番号で、Windows 11 24H2、Windows 11 25H2、Server 24H2 のそれぞれに x64 と arm64 がある）。**「for Microsoft server operating system version 24H2 for x64」の行を選ぶ**（2026-12-14 確認）。
  - Windows 11 24H2 の x64 用もサイズは同じ（92.6MB）なので、取り違えに注意する。

| ファイル | SHA-1 | 署名 |
|---|---|---|
| `windows11.0-kb5137282-x64-ndp481_bbcebf76a7279994641423104869a95bfff81be6.msu` | bbcebf76a7279994641423104869a95bfff81be6 | Microsoft Corporation（有効） |

### ドキュメント

| 文書 | URL |
|---|---|
| KB5137282 の記事 | https://support.microsoft.com/help/5137282 |

---

## 3. チェックポイント KB5043080 が必要かどうか

| 適用先の OS ビルド（`winver`） | KB5043080 | 根拠 |
|---|---|---|
| **26100.1742 以上**（GCE の 2026 年のイメージはすべてこちら。検証では 26100.33650） | **不要**。本体だけでよい | Learn のチェックポイントの説明：チェックポイント以降の LCU は「on that checkpoint or on a subsequent latest cumulative update」の端末に当てられる。**検証でも確認**（DISM は「Not applicable」と判定、本体だけの WUSA でも成功、ダブルクリックすると 0x80240017「適用対象外」で終わる） |
| 26100.1742 より小さい | 必要。KB5043080 → KB5143580 の順に当てる | KB5143580 の記事：「Install the checkpoint cumulative updates in order before installing the target cumulative update.」 |

- 迷ったら、先に KB5043080 をダブルクリックしてよい（不要なら「適用対象外」で終わり、何も変わらない）。
- DISM で 2 つを同じフォルダに置いて入れれば、DISM が要否を判断する。
- 出典の詳細は [docs/latest-patch-sources.md](docs/latest-patch-sources.md) §3。

---

## 4. 当て方と順番（要約。詳しくは [patching-gui.md](patching-gui.md)）

1. 2 つの MSU をカタログからダウンロードする（§1、§2 のリンク）。署名（プロパティ →「デジタル署名」）を確認する。
2. KB5143580 の MSU をダブルクリック →「はい」（約 22〜25 分）。
3. 「今すぐ再起動」→ 再起動の後、2〜3 分待つ。
   - または、再起動せずに 4 に進み、最後に 1 回だけ再起動してもよい。**その場合は途中で自動的にもう 1 回再起動が入る**（合計約 5.5 分）。
4. KB5137282 の MSU をダブルクリック →「はい」（約 1 分）→ 再起動。
5. `winver` で **OS ビルド 26100.34034** を確認する。「インストールされた更新プログラム」に KB5143580、KB5134634（SSU）、KB5137282 があることを確認する。

## 5. この 2 つに含めなかったもの

当てた後の Windows Update のスキャンでは、次のものが残る（[RESULTS.md](RESULTS.md) の T5）。**いずれもセキュリティ更新プログラムではない**（MSRC の重要度は n/a）ので、今回の推奨からは外した。

| KB | 内容 | 外した理由 | 要るとき |
|---|---|---|---|
| KB4052623 | Defender のプラットフォーム | ウイルス対策の製品の更新。月例パッチとは別に運用する | Defender をウイルス対策として使う場合 |
| KB5007651 | Windows セキュリティのプラットフォーム（アプリ） | 同上 | 同上、または「Windows Update で不足ゼロ」を求める場合 |
| KB890830 | 悪意のあるソフトウェアの削除ツール（MSRT） | 1 回だけ動く駆除ツール。常駐の保護ではない | 「不足ゼロ」を求める場合 |
| KB5021051 | PowerShell 7 LTS（v7.6.11） | Microsoft Update でだけ出る。GCE のイメージに PowerShell 7.4 が入っているため | PowerShell 7 を使う場合 |
| KB2267602 | Defender の定義ファイル | 毎日更新されるもので、月例パッチとは別の運用が必要 | Defender を使う場合（閉域では WSUS や `mpam-fe.exe` で配る） |

---

- 記事（support.microsoft.com、learn.microsoft.com）の中身の要約と引用は、2026-12-14 にツールで取得した内容に基づく。社外向けの資料などで根拠として使う場合は、URL を開いて原文を確認すること。
- カタログのタイトル、ファイル名、SHA-1、署名、適用時間は、検証で直接確認した値。
