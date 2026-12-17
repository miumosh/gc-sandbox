# 経緯

## 2026-12-15

- Linux（Yum）と Windows（WSUS／AD）を同じディレクトリ（`win-wsus-ad-and-lin-yum-rhel`）で検証する予定だったが、肥大化したため Windows をこのディレクトリに分けた（Linux 側は `../linux-patch-test` に改名）。Linux 側の 2026-12-14 の資料にあった WSUS・Windows クライアントの確認テストと手順を、この環境に合わせて引き継いだ（patch-settings-checks.md、patching.md）。
- 依頼の構成: Windows Server 2025 Datacenter を 6 台（WSUS、AD、AD クライアントを本番・災対で各 1 台）。クライアントは GPO を分けて本番・災対の WSUS にそれぞれ向ける。GC のリソースは Terraform、OS 内は CLI。
- 本番 = 東京、災対 = 大阪にした（ほかの検証と同じ割り当て）。AD は 1 フォレストに DC 2 台（サイト Tokyo／Osaka）、GPO は OU 単位（Prod／DR）にした。WSUS は 2 台とも Microsoft Update と直接同期する。
- OS の設定は `../../azure-sandbox-2/vm/ad-wsus/` の PowerShell（DC 昇格、GPO、ドメイン参加、WSUS）を元にし、`az vm run-command` の代わりに IAP の SSH で流す `scripts/setup.sh` にした。Windows Server 2025 の SSH は、win-2025-latest-patch で確認した起動スクリプトを使う。
- イメージ `windows-cloud/windows-2025` の最新は `windows-server-2025-dc-v20261210`。大阪（asia-northeast2-a）に e2-standard-2 があることを確認した。
- Cloud Billing Catalog API で料金を確認し、COST.md を作成（稼働中 約 183 円/時、停止中 約 12 円/時）。東京と大阪の単価は同じだった。
- `terraform plan` で 23 リソース（VPC、サブネット 4、ルーターと NAT 各 2、ファイアウォール 5、データディスク 2、VM 6 など）の作成を確認した（未 apply）。
- 名前変更後の linux-patch-test でも `terraform plan` を実行し、差分なし（稼働中の ptc-* に影響なし）を確認した。

### 構築（2026-12-15）

- 01:36 `terraform apply` 開始、01:38 完了（23 リソース。約 2 分）。6 台とも RUNNING、内部 IP は設計どおり。
- 閉域サブネットの wsp-d-cli のシリアル出力で、`GCEInstanceSetup: Product activated successfully.` を確認（限定公開の Google アクセス＋35.190.247.13:1688 だけの許可で KMS 認証できた）。起動スクリプトで sshd（Status=Running、StartType=Manual → Automatic に変更）と鍵の登録も動いた。
- 01:38〜約 01:50 で 6 台とも SSH（IAP、wspadmin、鍵）に入れた。OS は 10.0.26100.34029。
- T0: wsp-h-cli から `fe2.update.microsoft.com:443` は False（閉域）、wsp-h-wsus からは True（NAT）。
- 01:44 forest 開始 → 昇格成功（`PROMOTED_REBOOTING`）→ 01:53 再起動から復帰。警告「静的 IP がない」が出たが、GCE は内部 IP を予約（固定）しているので DHCP のままで問題ない。昇格後も `wspadmin` の SSH（鍵）で入れた（`wsp\wspadmin` になった）。
- **post が `Rename-ADObject : Access is denied` で失敗**。wspadmin を Domain Admins、Enterprise Admins に入れても同じだった。`whoami /groups` を見ると、SSH の鍵認証のセッションは **S4U ログオン（`Service asserted identity`）で、トークンにドメインのグループ（Domain Users／Domain Admins／Enterprise Admins）が入らない**。入っているのは BUILTIN\Administrators（昇格時にローカルの所属が移ったもの）だけで、AD のサイトや GPO の変更はできない。
  - 対処: `ps/run-as-admin.ps1` を追加。ドメインの Administrator の資格情報で `Invoke-Command -ComputerName localhost`（WinRM）経由で実行する。01:55 に post 成功（GPO 2 つ、フォワーダー、サイト Tokyo／Osaka とサブネット 4 つ）。
  - 追加の DC の昇格とドメイン参加は、もともと `-Credential` で資格情報を明示しているので影響しない。
- 01:55 replica 開始 → wsp-d-dc が追加の DC に昇格、02:07 復帰。DC の DNS を自拠点優先に設定。追加の DC でも `wspadmin` の SSH で入れた。
- 02:08〜02:09 wsp-h-wsus、wsp-h-cli（OU=Prod）、wsp-d-wsus、wsp-d-cli（OU=DR）がドメインに参加 → 02:15 までに全台復帰。
- 02:15 wsp-h-wsus に WSUS（WID、W:\WSUS、上流 Microsoft Update・プロキシなし）を導入（約 11 分）。02:26 から wsp-d-wsus に導入中。
- 02:26〜02:40 wsp-d-wsus に WSUS を導入（約 14 分）。02:40 から wsp-h-wsus でカテゴリの同期 → 製品・分類の設定 → 同期の開始を実行中。
- 02:57 時点で wsp-h-wsus のカテゴリの同期は 17 分経過、`GetSynchronizationProgress()` は `0/4274 Categories` のまま。SoftwareDistribution.log には `invalid update identity ... in XML for update ...`（SqlException 50000、Warning）が毎秒出続けており、処理自体は進んでいる。この警告は、前提の更新がまだ DB にない段階で出るもので、初回同期ではよく出る（エラーではなく Warning）。進捗の件数はフェーズが終わるまで 0 のままのことがある。
- 03:10 wsp-h-wsus の同期開始（カテゴリの同期に約 30 分）。03:34 wsp-d-wsus の同期開始（約 24 分）。本番の同期は 2 台とも 17 秒で Succeeded（メタデータ 57 件）。
- 03:34〜03:36 クライアントの確認：GPO は拠点どおり（wsp-h-cli = WSUS-Prod、wsp-d-cli = WSUS-DR）、スキャン成功（ResultCode 2、0 件）、各 WSUS に自拠点のクライアントだけが登録された。
- `wuident.cab` が 404。Windows Server 2025 の WSUS に selfupdate の仮想ディレクトリがないため（client.asmx は 200）。確認スクリプトとテスト項目を client.asmx に変更した。結果は RESULTS.md にまとめた。
- 2026-12-16 connections.md（各 VM への SSH／RDP の接続方法）を作成。SSH のユーザーを whoami で確認（DC は wsp\wspadmin、メンバーサーバはローカルの wspadmin）。
- 2026-12-16 09:42〜09:48（JST）東京の 3 台（wsp-h-*）が起動できなかった。エラーは `ZONE_RESOURCE_POOL_EXHAUSTED`：asia-northeast1-a で e2-standard-2 の在庫が一時的に足りない（Google 側の事情で、設定や割り当ての問題ではない）。停止中の VM は起動するときに改めてリソースを確保するため、起こりうる。対処：時間をおいて再試行する／停止中にマシンタイプを一時的に変える（ゾーンを変えると Terraform が VM を作り直し、AD が壊れるため避ける）。
- 2026-12-16 wsp-d-cli への RDP（WSP\Administrator）が失敗。wsp-d-cli と wsp-d-dc が同時に起動した（00:50 UTC）ため、DC が準備できる前に Netlogon が DC を探して失敗し、セキュアチャネルが切れたまま（`nltest /sc_query` = 1311 ERROR_NO_LOGON_SERVERS）になっていた。パスワード・RDP 設定・IAP トンネルは正常。`nltest /sc_reset:corp.wsp.test` で回復（Status 0、Test-ComputerSecureChannel True）。DC と同時に起動したメンバーサーバは、ドメインのアカウントでログオンする前に sc_query を確認する。
- 2026-12-16 wsp-d-cli に WSP\Administrator で RDP したところ、画面が暗いまま。OS はデスクトップ エクスペリエンス版（InstallationType = Server。Core なら "Server Core"）。原因は、この VM でのそのユーザーの初回ログオンだったこと：プロファイルを作成中で、Active Setup（ie4uinit）などが動いており、explorer はまだ起動していなかった。CPU 使用率は 2% 前後なので、処理が詰まっているのではなく、終わるのを待っている状態。ドメイン ユーザーが各 VM に初めて入るときは数分待つ。
- 2026-12-16 （上の続き）wsp-d-cli は待っても暗いままだった。原因は、初回ログオンで explorer.exe が毎回落ちていたこと（例外 0xc0000409、オフセット 0xd9004）。WSP\Administrator のアプリ（AppX）の登録が途中で止まっていた：登録されていたのは 5 個だけで、DC は 38 個（WindowsAppRuntime.CBS などがない）。AppXDeploymentServer には CloudExperienceHost の 0x80070490 が出ていた。`scripts/ps/fix-shell.ps1` を schtasks /it でユーザーのセッション内で実行し、全ユーザー向けのパッケージを登録し直したところ（48 個）、explorer が起動して落ちなくなった（01:09:51 UTC）。wsp-h-cli でも同じことが起きる可能性がある。
