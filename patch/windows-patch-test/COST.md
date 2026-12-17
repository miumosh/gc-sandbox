# 料金見積もり

- 取得日: 2026-12-15
- 出典: Cloud Billing Catalog API（Compute Engine `6F81-5844-456A`）、`currencyCode=JPY`、オンデマンド単価。Windows のライセンスは 2026-12-14 に同じ API で取った値（`../win-2025-latest-patch/COST.md`）、Cloud NAT は 2026-12-13 の値（`../linux-patch-test/COST.md`）
- 課金の単位: VM、Windows のライセンス、ディスクは秒単位（VM は最低 1 分）。**使った時間の分だけ課金される**
- 停止中: vCPU、メモリ、Windows のライセンスはかからない。**ディスクは停止中もかかる**

## 1. 単価

東京（asia-northeast1）と大阪（asia-northeast2）は同じ単価だった。

| SKU ID（東京／大阪） | SKU | 単価（円） |
|---|---|---|
| EAED-8A05-843B／A126-1AD8-408B | E2 Instance Core running in Japan／Osaka | 4.462 / vCPU・時 |
| CB4B-B875-93B4／A5A3-A6E0-AEA8 | E2 Instance Ram running in Japan／Osaka | 0.595 / GiB・時 |
| 7CF3-62F6-084E | Licensing Fee for Windows Server 2025 Datacenter Edition on VM | 7.323 / vCPU・時 |
| 6D8C-DF09-314D／2458-CD97-92B1 | Balanced PD Capacity in Japan／Osaka | 20.70 / GiB・月 |
| 9977-2BC5-386A／5A6A-4A16-F865 | Storage PD Capacity in Japan／Osaka（pd-standard） | 8.28 / GiB・月 |
| — | Cloud NAT Gateway Uptime | 0.223 / 時（NAT を使う VM 1 台あたり） |
| — | Cloud NAT IP Usage | 0.796 / 時 |
| — | Cloud NAT Data Processing | 7.16 / GiB（受信も含む） |

- Windows のライセンス料（2 vCPU で 14.65 円/時）は、e2-standard-2 の VM の料金（13.69 円/時）より高い。

## 2. 稼働中（1 時間あたり）

| リソース | 計算 | 円/時 |
|---|---|---|
| VM 6 台（e2-standard-2） | 6 × (2×4.462 + 8×0.595) = 6 × 13.69 | 82.1 |
| Windows Server 2025 Datacenter のライセンス（6 台 × 2 vCPU） | 12 × 7.323 | 87.9 |
| ブートディスク 50GB × 6（pd-balanced） | 300 × 20.70 ÷ 730 | 8.5 |
| WSUS のデータディスク 100GB × 2（pd-standard） | 200 × 8.28 ÷ 730 | 2.3 |
| Cloud NAT（東京・大阪。ゲートウェイは WSUS 1 台ずつ＋IP 1 つずつ） | 2 × (0.223 + 0.796) | 2.0 |
| **合計** | | **約 183 円/時（約 4,390 円/日）** |

## 3. 停止中（1 時間あたり）

| リソース | 円/時 | 円/日 |
|---|---|---|
| ディスク（ブート 300GB＋データ 200GB） | 10.8 | 259 |
| Cloud NAT の IP（VM が止まっていても残る可能性がある。最大値） | 1.6 | 38 |
| **合計** | **約 12 円/時** | **約 300 円/日** |

## 4. データ処理（Cloud NAT）と拠点間の通信

| 内容 | 量（見込み） | 円 |
|---|---|---|
| WSUS の同期（カテゴリ＋Windows Server 2025 のメタデータ）× 2 台 | 約 2〜4GB | 約 15〜30 |
| （T6 を行う場合）承認した更新のファイル × 2 台 | 1 件あたり数百 MB〜数 GB | 〜数十円 |
| 東京⇔大阪の通信（DC の複製、RDP など） | 1GB 未満 | 数円 |

## 5. 合計（見込み）

| 使い方 | 計算 | 合計 |
|---|---|---|
| 構築と検証で 8 時間動かし、それ以外は止めて 2 日後に destroy | 183 × 8 + 12 × 40 + 30 | **約 2,000 円** |
| 3 日間つけっぱなし | 4,390 × 3 + 30 | 約 13,200 円 |

- 費用の大半は VM とライセンス（6 台で約 170 円/時）。使わない時間は `terraform apply -var vm_running=false` で止める。
