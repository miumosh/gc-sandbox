# 検証結果

- 実施日: 2026-12-14
- 対象: `wpt-win`（`windows-server-2025-dc-v20261026`、`n2-custom-6-32768`、asia-northeast1-a）
- ログ: `scripts/logs/`

## T0 構築直後の状態（パッチを当てる前）

| 項目 | 値 |
|---|---|
| OS | Windows Server 2025 Datacenter、24H2、**ビルド 26100.33650**（10/13 の月例 KB5126646 の状態。10/26 の定例外 KB5134137 は入っていない） |
| Get-HotFix | KB5078739（2026-03）、KB5126645（SSU、2026-10）、KB5127690（.NET、2026-10）、KB5126646（LCU、2026-10） |
| DISM の LCU | `RollupFix 26100.33650` Installed、`26100.32522` Superseded、**`26100.1742`（＝チェックポイント KB5043080）は Staged** |
| DISM の SSU | `ServicingStack 26100.33634` Installed |
| .NET Framework | 4.8.1（Release 533509）、mscorlib 4.8.9363（10 月の .NET の累積更新）。.NET 3.5（NetFx3）は無効で、ペイロードも削除済み |
| 自動更新 | `NoAutoUpdate=1`（specialize で設定したものが効いている）。wuauserv は手動起動 |
| Defender | プラットフォーム 4.18.26090.9、定義ファイル 1.465.88.0（**12/14 02:50 UTC に自動で更新されていた**。定義ファイルは自動更新を止めても Defender 自身が更新する） |
| Edge | 156.0.4314.42 |
| C ドライブ | 99.9GB 中、空き 72.5GB |
| コンポーネントストア | 実サイズ 17.87GB。前回のクリーンアップは 2026-10-26（イメージ作成時） |

### チェックポイント KB5043080 の状態について

- KB5043080（2024-09、26100.1742）は、**DISM では「Staged」で、`Get-HotFix` にも出てこない**。イメージの作成手順でパッケージとして入れていないためと思われる（26100.1742 以降の中身は、後の LCU に含まれている）。
- 一方、T1 の WU スキャンには KB5043080 は出てこない（＝ Windows Update は「足りない」とは判定していない）。
- カタログの記事は「チェックポイントが先に入っていること」が条件。この状態で本体（KB5143580）だけを当てるとどうなるかは T6 で確かめる。

## T1 パッチを当てる前の WU スキャン（インストールはしない）

- 既定の Windows Update を対象にスキャン（24 秒）。**5 件**。

| # | タイトル | KB | 分類 | 最大サイズ | カタログから取る予定のもの |
|---|---|---|---|---|---|
| 1 | 2026-12 Security Update (KB5143580) (26100.34034) | KB5143580 | Security Updates | 22,355MB（※） | ○ |
| 2 | 2026-12 .NET Framework Security Update (KB5137282) | KB5137282 | Security Updates | 185MB | ○ |
| 3 | Windows Malicious Software Removal Tool x64 - v5.148 | KB890830 | Update Rollups | 86MB | **× 予定外** |
| 4 | Update for Microsoft Defender Antivirus antimalware platform (4.18.26100.4) | KB4052623 | Definition Updates | 39MB | **× 予定外** |
| 5 | Update for Windows Security platform (10.0.29700.1004) | KB5007651 | Definition Updates | 22MB | **× 予定外** |

※ WU 経由の最大サイズは全言語・全差分の合計。実際にダウンロードされるのは差分だけ。カタログの MSU は約 2.5GB。

- WU の表記は「2026-12 Security Update (KB5143580)」で、カタログの表記（「2026-12 Cumulative Update for Microsoft server operating system version 24H2 ...」）と違う。
- 月例の OS と .NET 以外に、**MSRT、Defender のプラットフォーム、Windows セキュリティのプラットフォームの 3 つが「不足」の候補**。どれもカタログで取れるかは T3 で確認する。
- Defender の定義ファイルは出てこなかった（自動で最新になっていたため）。閉域ではこれも手動で入れる必要がある。

## T2 スナップショット

| 項目 | 値 |
|---|---|
| 名前 | `wpt-win-pre-patch`（asia-northeast1 に保存） |
| 取り方 | Terraform で VM を停止（`vm_running=false`、約 40 秒）→ `create_pre_patch_snapshot=true`（約 4 分）→ 起動 |
| サイズ | storageBytes 約 16.0GB（ディスクは 100GB、使用中の領域は約 27GB。圧縮されている） |
| 料金 | 約 16GB × 10.19 円 ≒ 163 円/月（見積もりの 30GB より小さい） |

## T3 カタログからのダウンロード（VM 上で curl.exe）

- カタログのサイト（`www.catalog.update.microsoft.com`）にも、ダウンロード元（`catalog.sf.dl.delivery.mp.microsoft.com`）にも、Cloud NAT 経由で届いた。

| ファイル | 置き場所 | サイズ | 時間 | SHA-1 の照合 | 署名 |
|---|---|---|---|---|---|
| `windows11.0-kb5143580-x64_bb20f6...msu`（本体） | `C:\Patches\LCU` | 1,983MB | 6 秒 | 一致 | 有効（Microsoft Corporation） |
| `windows11.0-kb5043080-x64_953449...msu`（チェックポイント） | `C:\Patches\LCU` | 509MB | 1 秒 | 一致 | 有効 |
| `windows11.0-kb5137282-x64-ndp481_bbcebf...msu`（.NET） | `C:\Patches\NET` | 93MB | 1 秒未満 | 一致 | 有効 |

- カタログに出ていたサイズ 2,492MB は、本体とチェックポイントの合計（1,983 ＋ 509）。
- DISM でまとめて入れるために、OS の LCU の 2 つは .NET とは別のフォルダに置く（そのフォルダに他のファイルを置かない）。
- T1 で予定外だった 3 件も、カタログで取れる：

| KB | カタログでのタイトル | 公開日 | サイズ |
|---|---|---|---|
| KB890830 | Windows Malicious Software Removal Tool x64 - v5.148（Windows 10 以降、Windows Server 2016 以降向けの行を選ぶ） | 2026-12-08 | 86MB |
| KB4052623 | Update for Microsoft Defender Antivirus antimalware platform (Version 4.18.26100.4) - Current Channel (Broad) | 2026-10-27 | 92MB |
| KB5007651 | Update for Windows Security platform (Version 10.0.29700.1004) - Current Channel (Broad) | 2026-12-09 | 46MB |

## T4 適用（OS の LCU：KB5143580）

### 所要時間（n2-custom-6-32768、pd-balanced 100GB）

| 段階 | 開始（JST） | 終了（JST） | 所要時間 | 備考 |
|---|---|---|---|---|
| DISM で適用（`/NoRestart`） | 18:35:51 | 18:54:51 | **約 19 分** | 終了コード 3010（成功、再起動が必要） |
| 再起動（シャットダウン時と起動時の「更新プログラムを構成しています」を含む） | 18:56:01 | 18:57:51 | **約 1 分 50 秒** | シャットダウン側の処理が約 70 秒（18:57:10 まで旧ビルドで SSH が応答）、起動が約 40 秒。起動後に UBR が 34034（0x84F2）になった |
| **OS の LCU の合計**（ダウンロードを除く） | 18:35:51 | 18:57:51 | **約 22 分** | |
| （再起動直後の待ち） | 18:57:51 | 19:09:06 | — | 再起動の約 1.5 分後に起動したタスクが 1115（シャットダウンが進行中）で失敗していた。**再起動の後は数分待ってから次の作業に進む** |
| .NET の LCU を DISM で適用 | 19:09:08 | 19:09:47 | **39 秒** | 終了コード 3010 |
| 再起動（.NET の後） | 19:10:12 | 19:10:42 | **30 秒** | |
| **パッチの適用の合計**（待ちを除く） | | | **約 23 分** | ダウンロード（約 10 秒）、OS の LCU（約 22 分）、.NET（約 1 分） |

- DISM の内訳（`C:\wpt\T4-lcu-dism.log` から）：MSU の確認と展開の準備に約 5 分（09:36〜09:41 UTC）、残りの約 14 分はコンポーネントのステージングとインストール（TiWorker）。
- 6 vCPU あっても、CPU 使用率は 16〜18% ほど（DISM が終わった後の TiWorker で計測）。**LCU の適用は、ほぼ 1 スレッドで動く処理と、ディスクの I/O で時間が決まる**。vCPU やメモリを増やしても、大きくは縮まらない。
- 適用中は、TiWorker が重く、SSH 経由の PowerShell が 2 分以内に応答しないことがあった（cmd のコマンドは応答した）。

### チェックポイント KB5043080 の扱い

- 同じフォルダに置いた KB5043080 を、DISM は読み込んだうえで **「Not applicable」（適用対象外）と判定**し、本体だけを **express パッケージ**（`Package_for_RollupFix~~amd64~~26100.34034.1.1`）として入れた。
- つまり、**このイメージ（26100.33650）には、チェックポイントの中身が既に入っている扱い**。DISM で `Staged` と表示されていても、足りないわけではない。
- DISM の出力は「Processing 1 of 1」（処理したのは 1 パッケージだけ）。

### 再起動について

- `shutdown /r /t 0` を実行した後も、しばらく SSH が応答した（シャットダウン中に更新を処理しているため）。2 回目の `shutdown` は「A system shutdown is in progress (1115)」と返った。**再起動を指示した直後に SSH が応答しても、まだ再起動は終わっていない**。

### 適用後の状態

| 項目 | 前（T0） | 後 |
|---|---|---|
| ビルド | 26100.33650 | **26100.34034** |
| Get-HotFix に増えたもの | — | KB5143580（LCU）、**KB5134634（SSU。LCU と一緒に自動で入った）**、KB5137282（.NET） |
| DISM の LCU | 33650 Installed | **34034 Installed**、33650 Superseded。チェックポイント 1742 は **Staged のまま** |
| DISM の SSU | 33634 | **34029** が追加 |
| .NET（mscorlib） | 4.8.9363 | **4.8.9366** |
| コンポーネントストア | 17.87GB | 21.54GB（回収できるパッケージ 5 つ） |
| C ドライブの空き | 72.5GB | 約 69GB |
| 再起動待ち | なし | なし |

## T5 適用後の WU スキャン（不足 KB の確認）

| KB | 内容 | Windows Update（既定） | Microsoft Update | カタログ |
|---|---|---|---|---|
| KB5143580 | OS の LCU | 出なくなった ✓ | 出ない ✓ | — |
| KB5137282 | .NET の LCU | 出なくなった ✓ | 出ない ✓ | — |
| KB4052623 | Defender のプラットフォーム 4.18.26100.4 | **出る** | **出る** | あり（92MB） |
| KB890830 | MSRT v5.148 | **出る** | **出る** | あり（86MB） |
| KB5007651 | Windows セキュリティのプラットフォーム 10.0.29700.1004 | **出る** | **出る** | あり（46MB） |
| KB5021051 | **PowerShell LTS v7.6.11（x64）** | 出ない | **出る**（Microsoft Update だけ） | あり（112MB） |

### 結論

- **OS（KB5143580）と .NET（KB5137282）の 2 つをカタログから取って当てれば、月例のセキュリティ更新（OS と .NET）はそろう**。SSU は LCU に含まれていて、チェックポイントも不要だった（このイメージの場合）。
- それ以外に、次のものは**別に取らないと「不足」のまま残る**：
  - Defender のプラットフォーム（KB4052623）と Windows セキュリティのプラットフォーム（KB5007651）：月例ではなく、随時出る
  - MSRT（KB890830）：毎月出る。セキュリティの修正ではなく、駆除ツール
  - Defender の定義ファイル：今回は Defender が自動で最新にしていたので、スキャンに出なかった。閉域ではこれも手動で入れる必要がある（カタログではなく、Microsoft のセキュリティインテリジェンスの配布ページから取る）
  - **PowerShell 7**：**GCE の Windows イメージには PowerShell 7.4.22 が最初から入っている**（2026-10-25 のイメージ作成時）。Microsoft Update では 7.6.11 LTS に上げる更新が出る。既定の Windows Update には出ないので、見落としやすい
- WU のスキャンだけでは、Edge の更新は出ない（Edge は自分の更新サービスで更新する）。閉域なら別に考える必要がある。

### 残った 3 件の詳細（カタログの詳細画面から。2026-12-14）

| KB | 分類 | MSRC の重要度 | 再起動 | カタログのファイル（x64 用） |
|---|---|---|---|---|
| KB5007651（Windows セキュリティのプラットフォーム） | Definition Updates | n/a | 不要（Never restarts） | `securityhealthsetup_c79162c3cca8a3e4db2584fe08c9dfb6cab99845.exe`（約 22MB）。**2 つ出る exe のもう一方 `..._b70c4345...exe` は ARM64 用**（ファイル名では区別できず、PE ヘッダーで確認） |
| KB4052623（Defender のプラットフォーム） | Definition Updates | n/a | 不要（Never restarts） | `updateplatform.amd64fre_52a51a30b2dacabcc93c72774d83fefe22b35a87.exe`（arm64、x86 用も並んで出る） |
| KB890830（MSRT） | Update Rollups | n/a | 求めることがある（Can request restart） | `windows-kb890830-x64-v5.148_d411a8e056f3c04832344cb0c91c6588e1b04053.exe` |

- 3 つとも脆弱性の修正（セキュリティ更新プログラム）ではない。**「月例のセキュリティ更新を当てる」目的なら OS と .NET で足りる**。「Windows Update で不足ゼロ」を目的にするなら、この 3 つも当てる。
- ユーザーが GUI の「更新プログラムのチェック」で確認しても、KB5007651 が候補に出た（T5 と同じ結果）。

## T6 チェックポイントなしで、本体の MSU だけを WUSA で当てる

T8 で切り戻した状態（26100.33650）から、`C:\Patches\LCU-only` に本体（KB5143580）の MSU だけを置き、`wusa.exe <msu> /quiet /norestart` を SYSTEM のタスクで実行した。**WUSA は、GUI で MSU をダブルクリックしたときに動くものと同じ**。

| 項目 | 結果 |
|---|---|
| 結果 | **成功**（終了コード 3010 → 再起動後、ビルド 26100.34034）。チェックポイント KB5043080 を先に当てる必要はなかった |
| SSU | KB5134634（26100.34029）も自動で入った（T4 と同じ） |
| DISM の状態 | 34034 Installed、チェックポイント 1742 は Staged のまま（T4 と同じ） |
| 適用時間 | 10:26:01 → 10:51:28 UTC で **25 分 27 秒**（DISM は 19 分） |
| 再起動 | 19:51:51 → 19:55:07 JST で **3 分 16 秒**（DISM の後は 1 分 50 秒）。起動中に「Installed」状態へ切り替える処理があった（Setup のイベントログ 10:57:29） |

Setup のイベントログ（`Get-WinEvent -LogName Setup`）による WUSA の流れ：

| 時刻（UTC） | イベント |
|---|---|
| 10:26:01 | WUSA を開始 |
| 10:40:44 | KB5143580：Absent → Staged を開始（**ここまでの約 15 分は、WUSA が適用できるかの確認と展開をしている**。画面では「更新プログラムを検索しています」と出ている段階） |
| 10:44:49 | Staged になった |
| 10:44:58 | Staged → Installed を開始 |
| 10:51:24 | 「Installed にするには再起動が必要」 |
| 10:51:28 | WUSA が終了（3010） |
| 10:57:29 | 再起動の後、Installed になった |

### 結論（チェックポイント）

- **このイメージ（26100.33650）なら、チェックポイント KB5043080 は不要**。DISM でまとめて入れても、本体だけを WUSA で入れても、同じ結果になった。
- 本体だけで入るのは、適用先がチェックポイント（26100.1742）より新しいビルドだから。Microsoft の説明では、チェックポイントより古いビルドに当てるときは、先にチェックポイントが必要になる。**26100.1742 より前のビルド（2024-09 より前に作られたメディアなど）に当てる場合は、チェックポイントも必要**。
- DISM の方が約 6 分速い。WUSA は GUI で操作できるが、最初の 15 分ほどは進捗が出ず、止まって見える。

## T8 スナップショットからの切り戻し（1 回目）

| 項目 | 結果 |
|---|---|
| 方法 | `terraform apply`（`restore_from_snapshot = true`）。ブートディスクと VM を置き換える（2 つ削除、2 つ作成）。スナップショットはそのまま |
| 所要時間 | Terraform が **2 分 7 秒**（VM の削除 32 秒、スナップショットからディスクの作成 1 分 12 秒、VM の作成 17 秒）。SSH でつながるまで **約 2 分 50 秒** |
| ビルド | **26100.33650 に戻った**（T0 と同じ）。Get-HotFix、DISM、.NET（4.8.9363）も T0 と同じ |
| ファイル | `C:\Patches` はない（スナップショットの後に作ったため） |
| ログイン | SSH は同じ鍵で入れた（`administrators_authorized_keys` はディスクの中にある）。`NoAutoUpdate=1` も残っている |
| 内部 IP | 10.40.0.2 のまま（VM を作り直しても同じ IP が割り当てられた） |
| 注意 | **パッチを当てたディスクは削除される**（元に戻せない）。残したいときは、先に別のスナップショットを取る |

## T8 切り戻し（2 回目：手作業の前）

- `terraform apply -replace=google_compute_disk.boot`（`restore_from_snapshot = true` のまま）。
- Terraform は約 1 分 45 秒（VM の削除 32 秒、ディスクの作成 53 秒、VM の作成 16 秒）。SSH でつながるまで **2 分 50 秒**。
- ビルド 26100.33650、.NET 4.8.9363、`C:\Patches` なし → **パッチを当てる前の状態**。RDP（3389）も IAP 経由で応答することを確認した。
- 2 回とも、切り戻しは 3 分ほどで終わる。

## T9 ユーザーによる GUI 手順の実施（2026-12-14 20:50〜21:55 JST）

Setup／System のイベントログと Windows Update の履歴から、作業の流れを再現した（`scripts/logs/T9-user-gui-*.log`）。

| 時刻（UTC） | 出来事 | 分かったこと |
|---|---|---|
| 11:14 | Defender のプラットフォーム KB4052623（4.18.26100.4）が入った（client=Windows Defender） | **Defender が自分で更新した**（`NoAutoUpdate=1` でも止まらない）。ユーザーの操作ではない |
| 11:25 | Defender の定義ファイル 1.465.89.0（client=Windows Defender） | 同上 |
| 11:49〜11:52 | ブラウザでカタログから 3 つの MSU をダウンロード（`C:\Patches\LCU`、`C:\Patches\NET`） | GUI 手順どおり |
| 〜11:54:59 | **チェックポイント KB5043080 をダブルクリック → エラー 2149842967（0x80240017 ＝ WU_E_NOT_APPLICABLE）** | **「この更新プログラムはお使いのコンピューターには適用できません」で終わり、何も変わらない**。分からなければ先にダブルクリックしても問題ない（前回の質問の裏付け） |
| 11:59〜12:05 | SSU KB5134634 をステージングしてインストール | 本体のダブルクリックで、SSU が先に入る |
| 12:06〜12:17:13 | KB5143580：ステージング（約 4 分）→ インストール（約 7 分）→「再起動が必要」 | 本体のダブルクリックから約 22 分（T6 の約 25 分と同程度） |
| 12:27:33 | WUSA が「インストール完了」を記録 | 12:17 との間の 10 分は、完了の画面を開いていた時間と思われる |
| 12:31:24〜12:32:09 | **再起動せずに .NET の KB5137282 をダブルクリック** → 「再起動が必要」 | **OS の LCU の再起動待ちの間でも、.NET は入った**（約 1 分） |
| 12:39:07 | WUSA の「今すぐ再起動」で再起動 | |
| 12:39〜12:42:04 | 1 回目の再起動（シャットダウン側の処理が約 3 分） | |
| **12:44:10** | **TrustedInstaller が自動でもう 1 回再起動した** | LCU、.NET、FoD のメタデータ（`Microsoft-Windows-FodMetadataServicing-Server-Metadata`）をまとめて仕上げるため、**2 回目の再起動が自動で入った** |
| 12:44:41〜42 | KB5143580、FoD のメタデータ、KB5137282 が Installed | 再起動を押してから **約 5 分 35 秒**で完了 |
| 12:52 | **KB5007651** が入った（client=**MoUpdateOrchestrator**） | **「設定」の Windows Update から（インターネット経由で）入れたもの**。カタログからではない |
| 12:54 | **KB890830（MSRT）** が入った（client=MoUpdateOrchestrator） | 同上 |

### 結論

- **GUI 手順（ダブルクリック）で、OS の LCU と .NET をカタログから当てられた**。ビルド 26100.34034、`Get-HotFix` に KB5143580、KB5134634、KB5137282。
- **再起動を 1 回にまとめてもよい**（LCU → 再起動せずに .NET → 再起動）。ただし、**再起動の途中で自動的にもう 1 回再起動が入り、合計約 5.5 分**かかった（別々に再起動した T6 と T4 では、約 3 分と 30 秒）。**自動の 2 回目の再起動を、失敗と勘違いして電源を切らないこと**。
- チェックポイントのダブルクリックは「適用対象外」（0x80240017）で終わる。害はない。
- KB5007651 と KB890830 は、今回は「設定」→「Windows Update」からインターネット経由で入れた。**閉域ではこの方法は使えない**ので、カタログの exe（T5 の表）を使う。
- Defender のプラットフォームと定義ファイルは、**自動更新を止めていても Defender が自分で更新する**（インターネットに出られる場合）。閉域では自動では更新されない前提で、別に運用を決める。

## 補足：GCE の Windows VM と gcloud

- **公開イメージには Google Cloud SDK（gcloud、gsutil、bq）が最初から入っている**。場所は `C:\Program Files (x86)\Google\Cloud SDK\google-cloud-sdk\bin`。PATH も通っている。このイメージでは 590.0.1（core 2026.10.22）。
- `gcloud config` の project は、メタデータから自動で設定されている。ただし、**この VM にはサービスアカウントを付けていないので、認証情報がない**（`gcloud auth list` → No credentialed accounts）。
- そのため、gcloud で Cloud Storage から KB を持ち込むなら、次のどれかが必要：
  - VM にサービスアカウントを付ける（バケットの読み取り権限だけ）
  - `gcloud auth login` で人のアカウントでログインする（ブラウザが必要。`--no-launch-browser` も可）
- gcloud なしで済ませる方法もある。署名付き URL を作って `curl.exe`（Windows に標準で入っている）でダウンロードするなど。
- gcloud を入れていない Windows サーバー向けには、Python 同梱の ZIP 版（`google-cloud-cli-windows-x86_64-bundled-python.zip`、約 107MB）がある。展開するだけで使え、インストーラーは必須ではない。

## 補足：GCE の Windows Server 2025 に SSH で入るときにつまずいたこと

| # | 症状 | 原因 | 対処（`terraform/startup.ps1`） |
|---|---|---|---|
| 1 | 22 番につながらない | OS 標準の OpenSSH（`C:\Windows\System32\OpenSSH\sshd.exe`）のバージョンを、GCE のエージェント（20260921.00）が判定できず、`enable-windows-ssh=TRUE` の処理をすべて飛ばす | sshd を自動起動にして起動する |
| 2 | 起動スクリプトが構文エラー | Windows PowerShell 5.1 は BOM なしの .ps1 を ANSI（日本語環境では Shift-JIS）として読む。UTF-8 の日本語が化ける | .ps1 は ASCII だけで書く（または BOM 付きで保存する） |
| 3 | sshd は動いているがつながらない | 標準のファイアウォールルール `OpenSSH-Server-In-TCP` はプライベートのプロファイルだけ。GCE の NIC はパブリック | ルールのプロファイルを Any にする |
| 4 | 鍵の認証が通らない | 1 と同じで、メタデータの `ssh-keys` が登録されない | メタデータサーバから鍵を読み、`C:\ProgramData\ssh\administrators_authorized_keys` に書く（ACL は Administrators と SYSTEM だけ） |
