# HISTORY（rhel88-rhel810）

| 日時 (JST) | 内容 |
|---|---|
| 2026-12-17 | 調査開始。`gcloud compute images list --show-deprecated` で rhel-8 / rhel-8-8-sap-ha の全イメージを取得 |
| 2026-12-17 | Google / Red Hat 公式ドキュメント確認（os-details, os-image-lifecycle, errata, errata_legacy）。Red Hat リリースノートは 403 で取得不可 → 実機比較で補う方針 |
| 2026-12-17 | Billing Catalog API で単価確認（COST.md） |
| 2026-12-17 | VM `r88chk` を `rhel-8-v20231113`（DEPRECATED）から CLI で作成。asia-northeast1-a は e2-medium の在庫切れ（ZONE_RESOURCE_POOL_EXHAUSTED）で失敗したため、-b で作成。サブネットは wpt-subnet（Cloud NAT あり）。DEPRECATED イメージは警告が出るだけで作成できた |
| 2026-12-17 | 境界の 6 イメージと SAP 8.8 イメージをディスクとして追加でアタッチし、読み取り専用で mount して `/etc/redhat-release` を確認（RESULTS.md §1） |
| 2026-12-17 | RHUI のパス別のアクセス確認（dist 8 / 8.8 / 8.10 は 200、eus・e4s の 8.8 は 403）と、`releasever=8.8` で凍結されていることを確認 |
| 2026-12-17 | 8.8（凍結）と 8.10 のパッケージ・モジュールを比較。用途（Yum サーバ / Datadog 中継 / Vision One 中継）を踏まえて README に結論を記載 |
| 2026-12-17 | ユーザーが Trend のカーネル互換性ページを PDF で提供（`.terraform/` に配置。.gitignore の対象なのでコミットされない）。公開 JSON の一覧で 553.200.1 と 477.186.1 の対応を確認 |
| 2026-12-17 14:42 | ユーザーの指示で VM `r88chk` を削除（ディスク 8 枚も自動削除）。残っているリソースがないことを確認。一時的な SSH 鍵もローカルから削除 |
