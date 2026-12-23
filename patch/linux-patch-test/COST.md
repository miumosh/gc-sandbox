# 料金見積もり（第 1 段階）

- 取得日: 2026-12-13
- 出典: Cloud Billing Catalog API（Compute Engine `6F81-5844-456A`、Networking `E505-1604-58F8`）、`currencyCode=JPY`、東京（asia-northeast1）のオンデマンド単価
- 課金の単位: VM とディスクは秒単位（VM は最低 1 分）。**使った時間の分だけ課金される**
- 停止中: vCPU・メモリ・RHEL ライセンスはかからない。**ディスクは停止中もかかる**

## 1. 単価

| SKU | 単価（円） |
|---|---|
| E2 Instance Core running in Japan | 4.462 / vCPU・時 |
| E2 Instance Ram running in Japan | 0.595 / GiB・時 |
| RHEL 8 / RHEL 10（8 vCPU 以下） | 2.293 / vCPU・時 |
| RHEL 10 EUS の追加料金 | カタログに該当 SKU が見つからず不明（実績で確認） |
| Storage PD Capacity in Japan（pd-standard） | 8.28 / GiB・月 |
| Balanced PD Capacity in Japan（pd-balanced） | 20.70 / GiB・月 |
| Cloud NAT Gateway Uptime | 0.223 / 時（NAT を使う VM 1 台あたり） |
| Cloud NAT IP Usage | 0.796 / 時 |
| Cloud NAT Data Processing | 7.16 / GiB（受信も含む） |

## 2. 稼働中（1 時間あたり）

> 2026-12-18：asia-northeast1-a で e2 の在庫切れにより起動できず、3 台とも **n2d-standard-2** に変更した。下の表は e2 のときの計算。n2d は vCPU・メモリ単価が e2 より高く、クライアントは 1→2 vCPU・4→8GB になるため、合計は上がる（n2d の単価は未確認。請求の実績で確認する）。ライセンス（2 vCPU 分）は変わらない。

| リソース | 計算 | 円/時 |
|---|---|---|
| ptc-yum（e2-standard-2） | 2×4.462 + 8×0.595 | 13.69 |
| ptc-yum ライセンス（RHEL 8、2 vCPU） | 2×2.293 | 4.59 |
| ptc-cli-rhel8（e2-medium＝1 vCPU 分の課金＋4GB） | 4.462 + 4×0.595 | 6.84 |
| ptc-cli-rhel8 ライセンス | 2×2.293 | 4.59 |
| ptc-cli-rhel102（e2-medium） | 同上 | 6.84 |
| ptc-cli-rhel102 ライセンス（EUS 分は除く） | 2×2.293 | 4.59 |
| ディスク：ptc-yum 1000GB（pd-standard） | 1000×8.28÷730 | 11.34 |
| ディスク：クライアント 20GB×2（pd-balanced） | 40×20.70÷730 | 1.13 |
| Cloud NAT（ゲートウェイ＋IP） | 0.223 + 0.796 | 1.02 |
| **合計** | | **約 55 円/時（約 1,310 円/日）** |

## 3. 3 台とも停止中（1 時間あたり）

| リソース | 円/時 | 円/日 | 円/月 |
|---|---|---|---|
| ディスク：ptc-yum 1000GB（pd-standard） | 11.34 | 272 | 8,280 |
| ディスク：クライアント 20GB×2 | 1.13 | 27 | 830 |
| Cloud NAT の IP（VM が止まっていても残る可能性がある。最大値） | 0.80 | 19 | 580 |
| **合計** | **約 13 円/時** | **約 320 円/日** | **約 9,700 円/月** |

- ディスク代のうち 9 割が Yum サーバの 1000GB。**pd-balanced にした場合は停止中でも約 30 円/時（約 710 円/日）** になる。
- 手動ダウンロードの運用なので、Cloud NAT の転送料金は小さい（1GB あたり 7.16 円）。

## 4. 第 1 段階の合計（例）

| 使い方 | 計算 | 合計 |
|---|---|---|
| 作業 8 時間×3 日、それ以外は停止、5 日後に destroy | 55×24 + 13×(120−24) | 約 2,600 円 |
| 2 日間つけっぱなし | 1,310×2 | 約 2,600 円 |

## 5. 実績

（検証後に記入）

- 2026-12-19 T11：`ptc-rhel10-chk`（n2d-standard-2、RHEL 10 のライセンス、20GB）を約 5 分だけ動かした。n2d-standard-2 は約 14 円/時（推定）、ライセンスは 4.59 円/時、合計で約 2 円の見込み。

## 追加：EUS → 標準 RHUI の切り替え検証（2026-12-23、eus-to-rhui.md）

標準版 RHEL 10 の VM（`ptc-rhel10-std`）を一時的に作る。単価は Cloud Billing Catalog API（2026-12-23 取得、JPY、東京）。

| リソース | 計算 | 円/時 |
|---|---|---|
| ptc-rhel10-std（n2d-standard-2） | 2×5.626（N2D Core）+ 8×0.751（N2D RAM） | 17.26 |
| RHEL 10 ライセンス（2 vCPU） | 2×2.293 | 4.59 |
| ディスク 20GB（pd-balanced） | 20×20.70÷730 | 0.57 |
| **合計** | | **約 22 円/時** |

- 数時間で削除する予定なので、VM の分は 100 円以下の見込み。
- ほかに、標準 RHUI からのダウンロード（クライアント 10.2 の一覧分で 1GB 弱の見込み）の Cloud NAT データ処理料が 7.16 円/GiB かかる。
- **実績**：ptc-rhel10-std は作成から削除まで約 20 分（約 8 円）。標準 RHUI からのダウンロードは 2 回で約 1.4GB（Cloud NAT のデータ処理料で約 10 円）。ほかに、検証のために ptc-yum と ptc-cli-rhel102 を起動した。
- 参考：既存の 3 台も n2d-standard-2 なので、1 台あたり上と同じ 17.26 円/時＋ライセンス（e2 のときの表より高い）。
