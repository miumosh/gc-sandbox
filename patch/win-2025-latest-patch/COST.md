# 料金見積もり

- 取得日: 2026-12-14
- 出典: Cloud Billing Catalog API（Compute Engine `6F81-5844-456A`）、`currencyCode=JPY`、東京（asia-northeast1）のオンデマンド単価。Cloud NAT の単価は 2026-12-13 に同じ API で取った値（`../win-wsus-ad-and-lin-yum-rhel/COST.md`）
- 課金の単位: VM、Windows のライセンス、ディスクは秒単位（VM は最低 1 分）。**使った時間の分だけ課金される**
- 停止中: vCPU、メモリ、Windows のライセンスはかからない。**ディスクとスナップショットは停止中もかかる**

## 1. 単価

| SKU ID | SKU | 単価（円） |
|---|---|---|
| 3C79-46FF-0C0A | N2 Custom Instance Core running in Japan | 6.790 / vCPU・時 |
| F68A-05BC-1EE9 | N2 Custom Instance Ram running in Japan | 0.906 / GiB・時 |
| 7CF3-62F6-084E | Licensing Fee for Windows Server 2025 Datacenter Edition on VM | 7.323 / vCPU・時 |
| 6D8C-DF09-314D | Balanced PD Capacity in Japan | 20.70 / GiB・月 |
| 8C30-3296-3468 | Storage PD Snapshot in Japan（リージョンに保存） | 10.19 / GiB・月 |
| — | Cloud NAT Gateway Uptime | 0.223 / 時 |
| — | Cloud NAT IP Usage | 0.796 / 時 |
| — | Cloud NAT Data Processing | 7.16 / GiB（受信も含む） |

- N2 のカスタムマシンの単価は、既定のマシンタイプ（n2-standard）より約 5% 高い。
- Windows のライセンス料は、**VM の料金（約 70 円/時）の 6 割ほど**になる。

## 2. 稼働中（1 時間あたり）

| リソース | 計算 | 円/時 |
|---|---|---|
| vCPU（6） | 6 × 6.790 | 40.74 |
| メモリ（32GB） | 32 × 0.906 | 28.99 |
| Windows Server 2025 Datacenter のライセンス（6 vCPU） | 6 × 7.323 | 43.94 |
| ブートディスク 100GB（pd-balanced） | 100 × 20.70 ÷ 730 | 2.84 |
| Cloud NAT（ゲートウェイ＋IP） | 0.223 + 0.796 | 1.02 |
| **合計** | | **約 118 円/時（約 2,820 円/日）** |

## 3. 停止中（1 時間あたり）

| リソース | 円/時 | 円/日 |
|---|---|---|
| ブートディスク 100GB | 2.84 | 68 |
| スナップショット（使用中の領域を約 30GB と仮定） | 30 × 10.19 ÷ 730 = 0.42 | 10 |
| Cloud NAT の IP（VM が止まっていても残る可能性がある。最大値） | 0.80 | 19 |
| **合計** | **約 4 円/時** | **約 100 円/日** |

- スナップショットは、ディスクの容量（100GB）ではなく、使っている領域の分だけかかる（圧縮後）。実際のサイズは T2 で確認する。

## 4. データ処理（Cloud NAT）

| 内容 | 量（見込み） | 円 |
|---|---|---|
| OS の LCU（約 2.5GB）＋チェックポイント KB5043080＋.NET（約 0.1GB） | 約 4GB | 約 29 |
| WU のスキャン、googet など | 約 1GB | 約 7 |
| 手作業の GUI 手順でもう一度ダウンロード | 約 4GB | 約 29 |
| **合計** | **約 9GB** | **約 65** |

## 5. 合計（見込み）

| 使い方 | 計算 | 合計 |
|---|---|---|
| CLI 検証 6 時間＋手作業の GUI 3 時間。それ以外は止めて、3 日後に destroy | 118 × 9 + 4 × 63 + 65 | **約 1,400 円** |
| 3 日間つけっぱなし | 2,820 × 3 + 65 | 約 8,500 円 |

→ **作業しない時間は VM を止める**（`terraform apply -var vm_running=false`、または GUI から停止）。止めるだけで 1 時間あたり 118 円が 4 円になる。

## 6. 実績

（途中経過。destroy の後に Billing の実績で確定する）

| 期間 | 内容 | 見込み |
|---|---|---|
| 18:07〜20:10（約 2 時間、稼働） | CLI での検証（T0〜T8） | 118 × 2 ≒ 約 240 円 |
| スナップショット 約 16GB | 保存している間 | 約 5 円/日 |
| Cloud NAT のデータ処理 | MSU のダウンロード 2 回（約 2.6GB ＋ 2.0GB）、WU のスキャンなど | 約 5GB × 7.16 ≒ 約 36 円 |
