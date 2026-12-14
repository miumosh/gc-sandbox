# 経緯

## 2026-12-14

| 時刻（目安） | 内容 |
|---|---|
| 検証依頼 | GCE で `windows-server-2025-dc-v20261026`、`n2-custom-6-32768` の VM を作る。カタログから最新パッチを取って手動で当てられるか、不足 KB がないかを確認する。適用前にスナップショットを取り、GUI 手順をまとめたら適用前に切り戻す。GC のリソースは Terraform、それ以外は CLI で作業し、手順書は GUI で書く |
| 事前調査 | イメージ `windows-server-2025-dc-v20261026` は **DEPRECATED**（後継 v20261117、最新 v20261210）。作成はできる |
| 事前調査 | カタログで最新の LCU を確認：**KB5143580（26100.34034、12/10、OOB）**。12/8 の月例 KB5134635（26100.34029）の後に出た。ダウンロードすると、**チェックポイント累積更新 KB5043080（2024-09）の MSU も一緒に出る**。.NET は KB5137282（12/8） |
| 事前調査 | カタログで「Windows Server 2025」と検索しても目的の LCU は出ない（1,000 件以上、関係ないものばかり）。カタログ上の名前は「Microsoft server operating system version 24H2」。まとめ: [docs/latest-patch-sources.md](docs/latest-patch-sources.md) |
| 事前調査 | 公開情報で最新であることを確認：Windows Server release information（2026-12-12 更新）の先頭が KB5143580。KB5143580 の記事では、中身は KB5134635 ＋ IIS の CVE-2026-105519 の修正で、.NET の更新は別に必要とある |
| 料金 | Billing Catalog API で単価を取得（API のレート制限 429 に当たったため、間隔を空けて取り直した）。稼働中は約 118 円/時（うち Windows のライセンスが約 44 円）、停止中は約 4 円/時 → [COST.md](COST.md) |
| 準備 | Terraform を作成し、`terraform plan`（8 リソースを作成）。apply はまだしていない |
| 18:06〜18:07 | **apply 承認を得て** `terraform apply`（8 リソース）。VM の作成は 18 秒、ディスク（イメージから 100GB）は約 1 分 |
| 18:10 | Windows の初回セットアップが完了（シリアルポートに「Instance setup finished」）。KMS のライセンス認証は 1 回目に失敗（0xC004F074）し、自動の再試行で成功 |
| 18:10〜 | **SSH で入れない問題 その 1**：22 番につながらない。エージェントのログに「Could not determine if openssh version is compatible: service image path sshd ... not enough values in version」。**Windows Server 2025 は OpenSSH Server が OS 標準（`C:\Windows\System32\OpenSSH\sshd.exe`）で、GCE のエージェント（20260921.00）はそのバージョンを判定できず、`enable-windows-ssh=TRUE` の処理（sshd の起動、ユーザーの作成、鍵の登録）を飛ばす**。specialize の googet によるインストールも、sshd サービスが既にあるため実行されなかった → `windows-startup-script-ps1` を追加して sshd を自動起動にした |
| 〃 | **その 2**：起動スクリプトが構文エラー。**Windows PowerShell 5.1 は BOM なしの .ps1 を ANSI（日本語環境では Shift-JIS）として読むため、UTF-8 の日本語の文字列が化けた** → スクリプトを ASCII だけで書き直した（コメントだけの specialize.ps1 はエラーにならなかった） |
| 〃 | **その 3**：sshd は起動しているが、まだつながらない。**標準のファイアウォールルール `OpenSSH-Server-In-TCP` はプロファイルがプライベートだけで、GCE の NIC はパブリック**（`Get-NetConnectionProfile` で確認） → ルールのプロファイルを Any にした |
| 〃 | **その 4**：つながるが、鍵の認証が通らない（パスワードを聞かれる）。その 1 と同じ理由で、エージェントがメタデータの鍵を登録していない → 起動スクリプトで、メタデータサーバから `ssh-keys` を読み、ローカル管理者 `wptadmin` を作って `C:\ProgramData\ssh\administrators_authorized_keys` に書く（ACL は Administrators と SYSTEM だけ）。いずれもスナップショットより前の作業なので、パッチの検証には影響しない |
| 18:25 | SSH でログインできた。T0（初期状態）を記録：ビルド 26100.33650、チェックポイント KB5043080 は DISM で **Staged**。**gcloud はイメージに最初から入っている**（590.0.1、認証情報なし） |
| 18:28 | T1（パッチ前の WU スキャン）：5 件。OS の LCU KB5143580、.NET KB5137282 に加えて、MSRT（KB890830）、Defender のプラットフォーム（KB4052623）、Windows セキュリティのプラットフォーム（KB5007651） |
| 18:29〜18:33 | T2：Terraform で VM を停止（約 40 秒）→ スナップショット `wpt-win-pre-patch` を作成（約 4 分、READY、**storageBytes 約 16.0GB**、asia-northeast1）→ 起動。`create_pre_patch_snapshot = true` を terraform.tfvars に固定 |
| 18:34〜18:35 | T3：VM 上の curl.exe で、カタログから 3 つの MSU をダウンロード（本体 1,983MB を 6 秒）。SHA-1 と署名はすべて OK。MSRT、Defender、Windows セキュリティのプラットフォームもカタログにあることを確認 |
| 18:35 | T4：SYSTEM のスケジュールタスクで `DISM /Online /Add-Package /PackagePath:C:\Patches\LCU\windows11.0-kb5143580-...msu /NoRestart` を開始（同じフォルダにチェックポイント KB5043080） |
| 18:54 | T4：DISM が終了コード 3010（成功、再起動が必要）で完了。**約 19 分**。チェックポイント KB5043080 は「Not applicable」と判定され、本体だけが express で入った。完了待ちのループは、ログが UTF-16 と ASCII の混在で完了の行を見つけられず空回りしていた（PowerShell 5.1 の `*>>` は UTF-16 で追記する） |
| 18:56 | 再起動を指示。シャットダウン中も SSH が応答し、再起動していないように見えた（2 回目の shutdown は「in progress (1115)」） |
| 18:57:51 | 再起動が完了し、**ビルド 26100.34034**。再起動は約 1 分 50 秒。OS の LCU は、適用と再起動で合計約 22 分 |
| 18:59 | .NET の LCU（KB5137282）を同じ方法（SYSTEM のタスクで DISM）で開始 |
| 18:59〜19:09 | **.NET のタスクが起動していなかった**。タスクの結果は `-2147023781`（0x8007045B ＝ 1115「システムのシャットダウンが進行中です」）で、PowerShell 自体が起動していない。**再起動の約 1.5 分後でも、Windows はまだ再起動まわりの処理を続けていた**と思われる（同じ時刻の状態の記録も、DISM の一覧が途中で切れていた）。19:09 に `schtasks /run` でやり直し、DISM が開始した |
| 19:09〜19:10 | .NET の LCU は 39 秒で完了（3010）。再起動は 30 秒。ビルド 26100.34034、.NET 4.8.9366。SSU KB5134634 も自動で入った |
| 19:15〜19:17 | T5：適用後の WU スキャンで残ったのは Defender のプラットフォーム、MSRT、Windows セキュリティのプラットフォームの 3 件。Microsoft Update では PowerShell LTS 7.6.11（KB5021051）も出た（イメージに PowerShell 7.4.22 が入っている）。OS と .NET は不足なし |
| 19:17〜19:20 | T8（1 回目）：`restore_from_snapshot = true` で切り戻し。Terraform 2 分 7 秒、SSH まで約 2 分 50 秒。ビルド 26100.33650 に戻ったことを確認 |
| 19:25〜 | T6：本体の MSU（KB5143580）だけをダウンロードし、WUSA（`/quiet /norestart`）を SYSTEM のタスクで実行（GUI のダブルクリックと同じ仕組み。チェックポイントなし） |
| 19:51 | T6：WUSA で本体だけを適用し、**成功**（25 分 27 秒、3010）。チェックポイントは不要だった |
| 19:51〜19:55 | 再起動（3 分 16 秒）→ ビルド 26100.34034 を確認 |
| 19:55〜20:00 | GUI の手順書 `patching-gui.md` を作成（方法 A：ダブルクリック、方法 B：DISM。画面名は英語を併記） |
| 20:02〜20:05 | T8（2 回目）：`terraform apply -replace=google_compute_disk.boot` で、手作業の前の状態に切り戻し（SSH まで 2 分 50 秒）。ビルド 26100.33650、`C:\Patches` なし、RDP の応答を確認 |
| 20:15頃 | ユーザーの要望で外部 IP を付ける案を検討（3389 は自分のグローバル IP の /32 だけに絞る設計で plan まで）→ **ユーザー判断で取りやめ**（apply 前に設定を戻し、plan は差分なし） |
| 20:25頃 | 代わりに IAP 経由の RDP をスクリプト化：`scripts/rdp.sh`（WSL 用。パスワードの作成とクリップボードへのコピー、トンネル、mstsc の起動）、`scripts/rdp.ps1`（Windows 用）。WSL で張ったトンネルに Windows 側から `localhost:13389` で RDP が応答することを確認。手順は [connection-rdp.md](connection-rdp.md) |
| 20:35頃 | ユーザーから「RDP でコピー＆ペーストが効かない」。VM 側（fDisableClip=0、rdpclip.exe 動作中）とローカルのポリシーに問題なし。スクリプトが作る `.rdp` に `redirectclipboard:i:1` がなかったため、rdp.sh と rdp.ps1 で明示するよう修正。ユーザーの RDP サインインは成功していた（パスワードの作り直しも動作） |
| 20:45頃 | チェックポイントの要否の判断について出典を再確認し、`docs/latest-patch-sources.md` §3 に原文と URL を追記。「間に再起動を挟む」は根拠がなかったので取り消した |
| 20:55頃 | ユーザーが GUI の「更新プログラムのチェック」で KB5007651 が候補に出ることを確認（T5 と同じ）。カタログの詳細から、残る 3 件は分類が Definition Updates／Update Rollups で MSRC の重要度 n/a。KB5007651 の exe 2 つを PE ヘッダーで調べ、x64 用は `securityhealthsetup_c79162c3...exe` と判明 |
| 20:50〜21:55 | **T9：ユーザーが GUI 手順を実施**。ログから再現：チェックポイントのダブルクリックは 0x80240017（適用対象外）で何も変わらない／本体のダブルクリックで約 22 分／**再起動せずに .NET も入った**／再起動を押すと、TrustedInstaller が**自動でもう 1 回再起動**し、合計約 5.5 分で完了。KB5007651 と KB890830 は「設定」の Windows Update から（インターネット経由）。Defender のプラットフォームと定義ファイルは Defender 自身が自動で更新していた |
| 22:05頃 | 当てるべきパッチ（KB5143580、KB5137282）の内容、ドキュメント、カタログのリンク（検索クエリ付き）を [patch-reccomends.md](patch-reccomends.md) に整理 |
| 22:13 | ユーザーの指示で、gcloud（CLI）でバケット `gs://miumosh-sb-test01-wpt-kb`（東京、UBLA、公開アクセス防止、ソフト削除 0 秒）を作成し、`kb/2026-12/sample.txt` を置いた。VM からは、認証する前は取得できないこと（gcloud：アカウントなし、匿名：403）を確認。手順は [gcs-transfer.md](gcs-transfer.md) |
| 22:25頃 | 最新のパッチ（OS、.NET）の調べ方を [knowledge.md](knowledge.md) に整理。カタログの検索で、.NET の長いタイトルを丸ごと入れると 0 件になること、.NET の LCU は 2026 年 11 月には出ていないことが分かった |
| 22:40頃 | KB5134634（SSU）について確認：カタログでは 0 件（単独では配布されていない）、LCU に同梱されて自動で入る。knowledge.md §4 に整理 |
| 2026-12-15 | バックアップとリストアの方式（標準／インスタントスナップショット、マシンイメージ、Backup and DR、OS の中でのアンインストール）の比較と手順を [backup_restore.md](backup_restore.md) に整理。実際に行ったのは「停止して標準スナップショット」と「Terraform でのリストア」だけ |
