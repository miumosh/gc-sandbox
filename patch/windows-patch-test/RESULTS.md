# 検証結果

- 実施日: 2026-12-15（構築 01:36〜、OS 設定の完了 03:36）
- 環境: README の構成どおり（Windows Server 2025 Datacenter × 6、本番＝東京、災対＝大阪）
- ログ: `scripts/logs/`（Git 管理外）

## まとめ

| No | 内容 | 結果 |
|---|---|---|
| T0 | 構築直後の状態 | OK。OS は 10.0.26100.34029。閉域の VM も KMS で認証された。クライアントは Windows Update に直接出られず、WSUS は NAT で出られる |
| T1 | AD | OK。フォレスト `corp.wsp.test`（wsp-h-dc）、追加の DC（wsp-d-dc、サイト Osaka）、サイト Tokyo／Osaka とサブネット 4 つ |
| T2 | ドメイン参加と GPO | OK。wsp-h-cli は OU=Prod で `WSUS-Prod`、wsp-d-cli は OU=DR で `WSUS-DR` だけが適用され、`WUServer` が自拠点の WSUS を指す |
| T3 | WSUS の同期 | OK。2 台とも Microsoft Update と同期して Succeeded（メタデータ 57 件、承認 0、ファイル取得 0 バイト） |
| T4 | クライアント → WSUS | OK。スキャンは ResultCode=2（成功）、0 件（未承認のため正常）。各 WSUS には自拠点のクライアントだけが登録された |
| T5〜T8 | 災対での動作、パッチ配信（要承認）、レプリカ、後片付け（要承認） | 未実施 |

## T0. 構築直後の状態

- `terraform apply` は約 2 分（23 リソース）。初回起動から SSH に入れるまで 6 台で約 10 分。
- 閉域の wsp-d-cli のシリアル出力に `GCEInstanceSetup: Product activated successfully.`。**限定公開の Google アクセスを有効にし、外向きは 35.190.247.13:1688 だけを許可**すれば、閉域のままライセンス認証できる。
- `Test-NetConnection fe2.update.microsoft.com -Port 443`：wsp-h-cli は False、wsp-h-wsus は True。

## T1. AD

- 最初の DC の昇格は約 9 分（再起動を含む）、追加の DC は約 12 分。どちらも「静的 IP がない」という警告が出るが、GCE の内部 IP は予約（固定）しているので DHCP のままで問題ない。
- **SSH の鍵認証のセッションでは、AD の変更（サイト、OU、GPO）ができない**。鍵認証は S4U ログオン（`whoami /groups` に `Service asserted identity`）で、トークンにドメインのグループ（Domain Users／Domain Admins／Enterprise Admins）が入らない。グループに追加しても変わらない。
  - 対処：ドメインの Administrator の資格情報で、`Invoke-Command -ComputerName localhost -Credential`（WinRM）経由で実行する（`scripts/ps/run-as-admin.ps1`）。
  - BUILTIN\Administrators はトークンに入るので、DC 上のローカルな操作や SSH でのログインはできる。追加の DC の昇格とドメイン参加は `-Credential` を明示しているので影響しない。
- 最初の DC の昇格で、ローカルユーザーの `wspadmin` はドメインのユーザー `WSP\wspadmin` に移り、追加の DC にも同じ鍵で SSH できた。

## T2. ドメイン参加と GPO

`setup.sh clients`（`ps/win-wu-check.ps1`）の結果。`gpupdate /force` は実行していない（参加後の再起動で適用された）。

| 項目 | wsp-h-cli | wsp-d-cli |
|---|---|---|
| 適用された GPO（gpresult） | `WSUS-Prod`、Default Domain Policy | `WSUS-DR`、Default Domain Policy |
| WUServer／WUStatusServer | `http://wsp-h-wsus.corp.wsp.test:8530` | `http://wsp-d-wsus.corp.wsp.test:8530` |
| UseWUServer／AUOptions／NoAutoUpdate | 1／2／0 | 1／2／0 |
| 既定の更新サービス | Windows Server Update Service | Windows Server Update Service |

## T3. WSUS の同期

| 項目 | wsp-h-wsus | wsp-d-wsus |
|---|---|---|
| WSUS の導入（役割＋postinstall＋初期設定） | 約 11 分 | 約 14 分 |
| カテゴリだけの同期＋製品・分類の設定 | 約 30 分（02:40〜03:10） | 約 24 分（03:10〜03:34） |
| 本番の同期（製品・分類を絞った後） | 17 秒、Succeeded | 17 秒、Succeeded |
| メタデータの件数 | 57 | 57 |
| 承認／ファイルの取得 | 0／0 バイト | 0／0 バイト |

- 時間の大半は**最初のカテゴリの同期**。進捗（`GetSynchronizationProgress()`）は `0/4274 Categories` のまま 17 分以上動かなかったが、SoftwareDistribution.log は毎秒書き込まれていた。ログに大量に出る `invalid update identity ... in XML for update ...`（SqlException 50000、Warning）は、前提の更新がまだ DB にない段階で出るもので、同期は成功した。
- 製品を Windows Server 2025（`Microsoft Server Operating System-24H2`）だけに絞ると、本番の同期は数十秒で終わり、メタデータも小さい。

## T4. クライアント → WSUS

- 2 台ともスキャンは `ResultCode=2`（成功）、`Count=0`。承認した更新がないので 0 件で正常。
- `Get-WsusComputer -All`：wsp-h-wsus には `wsp-h-cli` だけ、wsp-d-wsus には `wsp-d-cli` だけが登録された。**GPO の分け方どおり、拠点ごとに別の WSUS を使っている**。
- 03:37 時点では `LastReportedStatusTime` が未設定（状態の報告がまだ）で、「必要」な更新の数（Needed）は 0。状態の報告は少し遅れて届くので、後で確認する。
- **`/selfupdate/wuident.cab` は 404**。Windows Server 2025 の WSUS には `selfupdate` の仮想ディレクトリも `SelfUpdate` フォルダもなかった（IIS の WSUS Administration サイトにある仮想ディレクトリは `/Content` だけ）。`/ClientWebService/client.asmx` と `/SimpleAuthWebService/SimpleAuth.asmx` は 200 で、スキャンも成功するので、クライアントの動作には影響しない。確認テスト（WS08、WC04）は client.asmx で確かめるように直した。
