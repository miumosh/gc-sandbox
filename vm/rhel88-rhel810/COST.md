# COST（rhel88-rhel810）

## 単価（Cloud Billing Catalog API, 2026-12-17 取得）

| SKU | 単価 |
|---|---|
| Licensing Fee for RHEL 8 on VM with up to 8 VCPU | $0.0144 / vCPU・時 |
| Licensing Fee for RHEL 8 for SAP with HA and Update Services (up to 8 VCPU) | $0.0225 / vCPU・時（通常版の約 1.56 倍） |
| e2-medium（東京） | 約 $0.04 / 時 |
| pd-balanced（東京） | 約 $0.12 / GB・月 |

- 課金は秒単位（最低 1 分）で日割りになる。

## 見積もり

- VM 1 台（e2-medium）と、イメージから作った確認用ディスク（20〜30GB）を数枚、2 時間程度で使う。
- RHEL ライセンス $0.06 程度、VM $0.08 程度、ディスク $0.05 程度 → **合計 $1 未満**。
- 追加ディスクにライセンス料がかかる場合も、1 枚あたり $0.03/時 程度。

## 実績

| 項目 | 値 |
|---|---|
| 稼働 | 2026-12-17 12:30:14 から 14:42:22（JST）、約 2 時間 12 分（Cloud Audit Logs の insert / delete の時刻） |
| 構成 | e2-medium（2 vCPU）1 台、ブートディスク pd-balanced 20GB、確認用ディスク pd-standard 20GB × 7 |
| RHEL ライセンス（ブートディスク） | 2 vCPU × $0.0144 × 2.2 時 ≒ $0.06 |
| VM（e2-medium） | 約 $0.10 |
| ディスク | 約 $0.03 |
| 合計（概算） | **約 $0.2**（追加ディスクにもライセンス料がかかった場合は最大で約 $0.4） |

- 実際の請求額は、Billing のレポートに反映されてから確認する（1〜2 日かかる）。
- 削除の確認: VM と自動削除設定のディスク 8 枚がすべて消えたことを `gcloud compute instances list` と `disks list` で確認した。
