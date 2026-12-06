# log-sources / scc-project 費用（概算）

Billing のエクスポートが無いので、SKU 単価（Cloud Billing Catalog API）と稼働時間からの概算。

| 対象 | 単価 | 稼働 | 概算 |
|---|---|---|---|
| VM e2-micro × 3（＋ MIG 1 台は 12/03 23:31〜） | 約 $0.01/時/台 | 約 24.4 時間 | 約 $0.8 |
| ディスク pd-standard（10 GB × 5〜6） | 約 $0.05/GB 月 | 約 1 日 | 約 $0.1 |
| 内部 ALB（転送ルール・プロキシ） | 約 $0.03/時 | 約 24.4 時間 | 約 $0.7 |
| CAS（DevOps プール、CA 1） | 約 $0.66/日（CA） | 約 1 日 | 約 $0.7 |
| Cloud Logging（取り込み） | $0.50/GiB（50 GiB/月まで無料） | 数百 MB 程度 | 約 $0（無料枠内の想定） |
| KMS 鍵バージョン 1 | $0.06/月 | 破棄予定まで約 2 日 | 約 $0.01 |
| Backup and DR（管理 $0.02/GiB 月、保存 $0.052/GiB 月） | | 約 0.7 GiB × 1 日 | 約 $0.01 |
| Certificate Manager（証明書 100 枚まで無料） | $0 | | $0 |
| SCC（Standard、組織から継承） | $0 | | $0 |
| **合計** | | | **約 $2.5** |

- 単価は過去の検証で確認した値とこの検証での SKU 取得の値（KMS・Backup and DR・Certificate Manager）。VM・LB は概算。
- 実績は請求画面（Billing レポート、ラベル `purpose = logsink-verify`）で確認する。
