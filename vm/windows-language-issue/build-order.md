# 構築手順への反映案：Windows Server 2025 を日本語化する順番（閉域網、GCE）

- 作成日: 2026-12-18（根拠は [RESULTS.md](RESULTS.md) の T3、T7）
- 目的：新しく構築するサーバで、メモ帳などが英語のまま残る事象を起こさない

## 0. 一番大事なこと

**言語パック（LP）の cab は、ISO の `LanguagesAndOptionalFeatures` フォルダの中にあるものを、そのまま指定して入れる。LP の cab だけを別のフォルダにコピーして入れてはいけない。**

| 入れ方 | メモ帳などのサテライト | 検証 |
|---|---|---|
| ISO（マウント、またはフォルダごとコピーしたもの）の `LanguagesAndOptionalFeatures\Microsoft-Windows-Server-Language-Pack_x64_ja-jp.cab` を指定 | **LP と一緒に自動で入る**（導入済みの FOD のもの 15 個） | T7 |
| LP の cab だけを `C:\work\cabs\` などにコピーして指定 | **入らない → メモ帳などが英語のまま**（今回の事象） | T3 |

ISO 全体（6.4GB）を持ち込めない場合は、LP と一緒に、§2 の表のサテライトの cab も持ち込み（必要なのは 29 個。一覧は procedure.md §7）、**同じフォルダに置いてから** LP を入れる（または LP の後に `scripts/add-lang-satellites.ps1` で入れる）。※「同じフォルダに置けば自動で入る」ことは、ISO のフォルダでは確認したが、cab を選んで置いたフォルダでは**未確認**。

## 1. 推奨の順番

| # | 作業 | 実行する場所 | コマンド（例。ISO は D: にマウント） | 検証での時間 |
|---|---|---|---|---|
| 1 | スナップショットを取る | GCP | `gcloud compute snapshots create ...` | 約 4 分 |
| 2 | **言語パック（＋サテライトが自動で入る）** | 管理者の PowerShell（SSH などのリモートでも可） | `dism /online /add-package /packagepath:D:\LanguagesAndOptionalFeatures\Microsoft-Windows-Server-Language-Pack_x64_ja-jp.cab /norestart` | 約 7 分 |
| 3 | 言語機能（日本語の入力・フォント） | 同上 | `dism /online /add-capability /capabilityname:Language.Basic~~~ja-JP~0.0.1.0 /source:D:\LanguagesAndOptionalFeatures /limitaccess /norestart`<br>`dism /online /add-capability /capabilityname:Language.Fonts.Jpan~~~und-JPAN~0.0.1.0 /source:D:\LanguagesAndOptionalFeatures /limitaccess /norestart` | 各 1〜2 分 |
| 4 | サテライトの確認（足りなければ入れる） | 同上 | `.\add-lang-satellites.ps1 -Source D:\LanguagesAndOptionalFeatures`（「0 cab(s)」なら OK。足りなければ `-Apply`） | 数秒 |
| 5 | システムロケール、タイムゾーン | 同上 | `Set-WinSystemLocale ja-JP`、`Set-TimeZone 'Tokyo Standard Time'` | |
| 6 | 再起動 | | `Restart-Computer` | |
| 7 | **表示言語（ユーザー）と設定のコピー** | **対話型のセッション**（RDP でサインインした画面の、管理者の PowerShell） | `Set-WinUserLanguageList (New-WinUserLanguageList ja-JP) -Force`<br>`Set-WinUILanguageOverride -Language ja-JP`<br>`Set-Culture ja-JP`<br>`Set-WinHomeLocation -GeoId 122`<br>`Copy-UserInternationalSettingsToSystem -WelcomeScreen $true -NewUser $true` | |
| 8 | 再起動（またはサインアウト → サインイン） | | | |
| 9 | **LCU を手動で当て直す**（.msu） | 管理者の PowerShell | `dism /online /add-package /packagepath:<LCU>.msu` | （この検証では未実施） |
| 10 | 確認 | | §3 | |

- 手順 7 は **SSH や WinRM からでは反映されない**（T3a。`PreferredUILanguagesPending` が書かれず、次のサインインでも英語のままだった）。GUI でやるなら「設定」→「時刻と言語」→「言語と地域」で Windows の表示言語を日本語にし、「管理用の言語の設定」→「設定のコピー」で「ようこそ画面とシステム アカウント」「新しいユーザー アカウント」にチェックする。
- 手順 9：LP、FOD、サテライトは ISO の版（26100.1）で入る。Microsoft のドキュメントは、言語の部品を足した後に LCU を当て直すことを求めている（版をそろえる、修正を入れるため）。**表示は当て直さなくても日本語になった**（T4、T7）。LCU がすでに入っていると WSUS／Windows Update では再配布されないので、.msu を手動で当てる。
- FOD（メモ帳など）を後から ISO で追加する場合は、`/add-capability ... /source:<ISO> /limitaccess` にすれば、その時点で OS に入っている言語のサテライトも一緒に入る（T6）。ただし FOD の本体も ISO の版になる。

## 2. 持ち込む cab（ISO 全体を持ち込めない場合）

GCE の公開イメージ（windows-server-2025-dc-v20261216）で、導入済みの FOD に対応する ja-JP サテライト 29 個と、LP、言語機能（ISO の `LanguagesAndOptionalFeatures\` の中のファイル名）。後半の 14 個は `Get-WindowsPackage` に出ない FOD のもの（T8）：

```
Microsoft-Windows-Server-Language-Pack_x64_ja-jp.cab
Microsoft-Windows-LanguageFeatures-Basic-ja-jp-Package~31bf3856ad364e35~amd64~~.cab
Microsoft-Windows-LanguageFeatures-Fonts-Jpan-Package~31bf3856ad364e35~amd64~~.cab
Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab
Microsoft-Windows-MSPaint-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-MSPaint-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab
Microsoft-Windows-PowerShell-ISE-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-PowerShell-ISE-FOD-Package~31bf3856ad364e35~wow64~ja-JP~.cab
Microsoft-Windows-MediaPlayer-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-MediaPlayer-Package~31bf3856ad364e35~wow64~ja-JP~.cab
Microsoft-Windows-StepsRecorder-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-StepsRecorder-Package~31bf3856ad364e35~wow64~ja-JP~.cab
Microsoft-Windows-SnippingTool-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-VBSCRIPT-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-VBSCRIPT-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab
Microsoft-Windows-InternetExplorer-Optional-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-SenseClient-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-Telnet-Client-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-TFTP-Client-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-SimpleTCP-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-SmbDirect-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-ProjFS-OptionalFeature-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-WinOcr-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-WinOcr-FOD-Package~31bf3856ad364e35~wow64~ja-JP~.cab
Microsoft-Windows-EnterpriseClientSync-Host-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-EnterpriseClientSync-Host-FOD-Package~31bf3856ad364e35~wow64~ja-JP~.cab
Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-BitmapFonts-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-MinConsoleFonts-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-Support-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-TrueType-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-UAPFonts-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab
```

イメージが変われば、導入済みの FOD も変わることがある。`add-lang-satellites.ps1`（`-Apply` なし）で、そのサーバに必要なものを確認する。`Language.Basic` などを `/add-capability` で入れる場合は、`/source` に `metadata\` フォルダ（`FoDMetadata_Client.cab` など）も必要になるので、その場合は `LanguagesAndOptionalFeatures` フォルダ全体を持ち込む方が確実。

## 3. 確認項目（構築の試験）

| # | 確認 | コマンド・方法 | 期待する結果 |
|---|---|---|---|
| 1 | 足りないサテライトがない | `.\add-lang-satellites.ps1 -Source <ISO のフォルダ>` | 「0 cab(s)」 |
| 2 | メモ帳のサテライト | `Get-WindowsPackage -Online \| Where-Object PackageName -match 'Notepad.*ja-JP'` | amd64 と wow64 が Installed |
| 3 | メモ帳の MUI | `Test-Path C:\Windows\System32\ja-JP\notepad.exe.mui` | True |
| 4 | 画面 | メモ帳、ペイントを開く | 「無題 - メモ帳」「無題 - ペイント」 |
| 5 | 新しいユーザー | テスト用のユーザーでサインイン | 最初から日本語 |
| 6 | 版（LCU の当て直しの後） | `Get-WindowsPackage -Online \| Where-Object PackageName -match 'ja-JP'` | LCU と同じ版になっている（T9 で確認。IE の ja-JP だけ 11.0.26100.1 のまま） |

**参考にならない項目**：`dism /online /get-intl` の ja-JP の「Partially localized language」は、すべての部品が入っていても変わらない（T7）。言語の部品が足りないかどうかの目安にはならない。

## 4. ほかのサーバについて

同じ手順（LP の cab だけを取り出して適用）で構築したサーバは、同じ事象が出ている可能性が高い（インプット §8 No.9）。修復は [procedure.md](procedure.md) の手順（サテライトを `/Add-Package`。再起動不要）でできる。
