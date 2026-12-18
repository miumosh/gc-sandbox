# ナレッジ：Windows Server 2025 の日本語化（閉域網、GCE）

- 作成日: 2026-12-18
- 検証の詳細: [RESULTS.md](RESULTS.md)、手順書: [procedure.md](procedure.md)、構築順: [build-order.md](build-order.md)

## 1. 言語の部品の種類

| 部品 | ファイル（LOF ISO の `LanguagesAndOptionalFeatures\`） | 何が日本語になるか | 入れ方 |
|---|---|---|---|
| 言語パック（LP） | `Microsoft-Windows-Server-Language-Pack_x64_ja-jp.cab`（57MB） | OS の大部分（エクスプローラー、スタート、設定など） | `DISM /Add-Package` |
| **FOD のサテライト** | `<FOD のパッケージ名>~31bf3856ad364e35~{amd64,wow64}~ja-JP~.cab`（各 20〜300KB） | **その FOD のアプリ（メモ帳、ペイント、PowerShell ISE など）** | `DISM /Add-Package`。または LP と一緒に自動で（§2） |
| 言語機能 FOD | `Microsoft-Windows-LanguageFeatures-{Basic-ja-jp,Fonts-Jpan,...}-Package~...~amd64~~.cab` | 入力（IME、スペルチェック）、フォント、OCR、音声。**表示の言語とは関係ない** | `DISM /Add-Capability /Source /LimitAccess` |
| LXP | （Server 2025 の LOF ISO には含まれていない） | ストアアプリ、設定アプリの一部 | — |

## 2. DISM の動き（検証で分かったこと）

| 操作 | サテライトはどうなるか |
|---|---|
| LP を **ISO のフォルダの中から**指定して `/Add-Package` | **導入済みの FOD のサテライトが、LP と一緒に自動で入る**（T7。親の FOD が入っている 29 個のほぼすべて。T8 で確認） |
| LP の cab を**別のフォルダにコピーして** `/Add-Package` | 入らない（T3。今回の事象の原因） |
| `/Add-Capability Language.Basic`／`Fonts.Jpan`（`/Source:<ISO>`） | 入らない（T5） |
| FOD を `/Add-Capability`（`/Source:<ISO>`）で入れ直す | その FOD のサテライトが一緒に入る（T6）。本体も ISO の版になる |
| サテライトを `/Add-Package` | 入る。再起動は不要（T4） |

- DISM がどこからサテライトを探しているか（LP と同じフォルダか、ISO の `metadata` か）は確認していない。Microsoft のドキュメントには「ISO をリポジトリとして言語を追加すると、導入済みの FOD に合うサテライトも入る」（Windows 11）とある。
- **サテライトは単独で削除できない**。`/Remove-Package`（名前指定、パス指定）も `Remove-WindowsPackage` も `0x800f0805`。LP と一緒に入ったものも、単独で入れたものも同じ（T8）。消えるのは、親の FOD を `/Remove-Capability` で消したときだけ。
- **親の FOD が入っていなくても、サテライトの `/Add-Package` は exit 0 で成功する**（T8。WMIC）。DISM は止めてくれない。
- **`Get-WindowsPackage` と `dism /get-packages` は、一部の FOD（Telnet、TFTP、SimpleTCP、WinOcr、ServerCoreFonts、ProjFS、SmbDirect、EnterpriseClientSync）を一覧に出さない**。入っているかは CBS のレジストリ（`HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\Packages\<名前>` の `CurrentState`。112 = Installed、5 = 削除待ち）で見る（T8）。
- 削除（`/Remove-Capability`）の後は再起動が必要（3010）。再起動せずに追加すると **1168** で失敗する（T6）。

## 3. 版（バージョン）について

- LOF ISO の部品は **26100.1**。OS が 26100.34034 でも、LP とサテライトを 26100.1 のまま入れて、**表示は正しく日本語になった**（MUI の版が違っても読み込まれる）。
- Microsoft は、言語の部品を足した後に LCU を当て直すことを求めている（版をそろえる、修正を入れる）。LCU がすでに入っていると WSUS／Windows Update では同じものを配らないので、.msu を手動で当てる。**同じ LCU の .msu を当て直すと、DISM は止まらずに処理し（3010、約 15 分）、再起動の後に ja-JP サテライトと LP が LCU の版にそろった**（T9。29 個中 28 個が en-US と同じ版。IE の ja-JP だけ 11.0.26100.1 のまま）。
- GCE の公開イメージは、もともと `Notepad-FoD-Package~wow64~en-US` だけが 26100.1（本番の環境でもそうなっていた。本番の作業によるものではない）。

## 4. 表示言語の設定

- `Set-WinUILanguageOverride` などは、**そのユーザーの対話型のセッション**で実行する。SSH（ネットワーク ログオン）から実行すると、`HKCU\Control Panel\International\User Profile` の `WindowsOverride=ja` は書かれるが、`HKCU\Control Panel\Desktop\MuiCached\PreferredUILanguagesPending` が書かれず、次のサインインでも英語のままだった（T3a）。
- 対話型セッションで実行すると、`PreferredUILanguagesPending = ja-JP` が書かれ、次のサインインで日本語になる。
- `Copy-UserInternationalSettingsToSystem -WelcomeScreen $true -NewUser $true` で、新しいユーザーも最初から日本語になる（T7）。
- `dism /get-intl` の ja-JP の「Partially localized language」は、部品がすべて入っても変わらない。目安にしない。

## 5. ISO からファイルを取り出す

- Microsoft の ISO は **UDF**。ISO9660 の部分には `README.TXT`（「This disc contains a "UDF" file system...」）しかない。
- **Windows 標準の `tar.exe`（bsdtar 3.8.9／libarchive）は UDF を読めない**ので、`tar -xf` では取り出せない（T2-A）。
- Linux の端末なら Python の pycdlib で、マウントせずに取り出せる（`scripts/iso-extract.py`）。ファイル名は 16 ビット（UTF-16BE）で入っているので、そのまま UTF-8 で読むと文字化けする（スクリプトで対応済み）。
- Windows の端末なら 7-Zip（UDF に対応）か、`Mount-DiskImage` → コピー → `Dismount-DiskImage`（12.5 秒。T2-C）。

## 6. GCE での検証のやり方

- **画面の確認**：VM に `enable_display = true` を付け、Compute API の `instances.getScreenshot`（`GET .../instances/<VM>/screenshot`）で、コンソールの画面を PNG で取れる。検証用のユーザーを自動ログオン（Winlogon の `AutoAdminLogon`）にし、ログオン時にメモ帳を起動するタスクを置けば、RDP なしで表示を確認できる。
- **対話型セッションでのコマンドの実行**：`New-ScheduledTaskPrincipal -UserId <ユーザー> -LogonType Interactive` のタスクを作って `Start-ScheduledTask` する（ユーザーがサインインしている必要がある）。
- **長い処理（DISM）は SSH で直接実行しない**：IAP トンネルの SSH が途中で切れ、結果が返らないまま待ち続けたことがあった（T5。約 5 時間 30 分、VM が動いたままになった）。SYSTEM のタスクで実行し、ログファイル（`Start-Transcript`）で確認する（`scripts/runtask.ps1`）。
- **閉域で GCS を使う**：Cloud DNS の限定公開ゾーンで `*.googleapis.com` を `private.googleapis.com`（199.36.153.8/30）に向け、外向きのファイアウォールはこの範囲の 443 と KMS（35.190.247.13:1688）だけを許可する。VM にサービスアカウント（バケットの読み取りだけ、スコープ `devstorage.read_only`）を付ければ、VM の中の gcloud はログインなしで使える。6.4GB の取得に 104 秒。
- Windows の Explorer やコンソールの文字コード：システムロケールを ja-JP にすると、SSH で受け取る `dism` や `schtasks` の出力が Shift_JIS になり、文字化けする（`/English` を付けるか、PowerShell の出力をファイルに書いて取得する）。
