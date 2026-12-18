# 修復手順書：Windows Server 2025 のメモ帳を日本語にする（閉域網）

- 作成日: 2026-12-18（GCE の検証で確認した手順。根拠は [RESULTS.md](RESULTS.md) の T2〜T6）
- 対象：OS の表示は日本語なのに、従来版のメモ帳だけが英語（`Untitled - Notepad`）のサーバ
- 前提：閉域網（インターネットに出られない）。**LCU（累積更新）は当てない**（バージョンの追従は後で行う。§6）
- 所要時間：持ち込みの後、サーバでの作業は 5 分ほど。**再起動は不要**

## 0. 原因と直し方（要約）

| 項目 | 内容 |
|---|---|
| 原因 | メモ帳（FOD）の日本語の部品（**ja-JP サテライト**）が入っていない。**言語パックの cab だけを ISO から取り出して適用すると、サテライトは入らない**（T3）。ISO のフォルダの中にある言語パックをそのまま指定して入れれば、サテライトも一緒に入る（T7。今後の構築は [build-order.md](build-order.md)） |
| 直し方 | Languages and Optional Features（LOF）ISO から、メモ帳の ja-JP サテライトの cab を **2 つ**取り出し、`DISM /Add-Package` で入れる |
| 効かないもの（検証で確認） | 言語機能 FOD（`Language.Basic`、`Language.Fonts.Jpan`）の追加（T5）。LCU の再適用だけでも直らない（本番で確認済み） |

## 1. 用意するもの

| ファイル | 入手元 | サイズ | SHA-256 |
|---|---|---|---|
| `Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | LOF ISO の `LanguagesAndOptionalFeatures\` | 23,767 | `1B9074D81E7B11388460302C43572C80C225AD86FE815DE16F191D997E0E046C` |
| `Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 同上 | 18,616 | `C500D73DF187CDDE62F2965B8B1098B76321269B72B25A057612EE63327DB825` |

- LOF ISO：Windows Server 2025 用の「Languages and Optional Features」ISO（`26100.1.240331-1435.ge_release_amd64fre_SERVER_LOF_PACKAGES_OEM.iso`、6,864,345,088 バイト、SHA-256 `72C33705D0C35610CBA354DE8C3CBF1274B55A096227135B5BD8BABB8B222BE3`）。評価センター（https://www.microsoft.com/evalcenter/evaluate-windows-server-2025 の「Languages and Optional Features ISO」）や、ボリュームライセンスのポータルから入手する。
- ハッシュの値は、検証で使った ISO（上記）から取り出したもの。**同じ ISO なら同じ値になる**。

## 2. ISO から cab を取り出す（インターネット側の端末で行う）

閉域のサーバには **cab 2 つ（合計 約 42KB）だけ**を持ち込む。ISO（6.4GB）を持ち込む必要はない。

> **閉域のサーバの上で、マウントせずに取り出すことはできない。** Windows 標準の `tar.exe` は、ISO の中身（UDF 形式）を読めない（T2-A。`README.TXT` しか見えない）。

### 方法 A：コマンド（Linux の端末。検証で確認済み）

```bash
python3 -m venv venv && venv/bin/pip install pycdlib
venv/bin/python scripts/iso-extract.py <LOF ISO> list 'Notepad.*ja-JP'                  # 一覧
venv/bin/python scripts/iso-extract.py <LOF ISO> extract 'Notepad-FoD-Package.*ja-JP' ./out   # 取り出し
sha256sum ./out/*.cab
```

### 方法 B：コマンド（Windows の端末。ISO をこの端末でマウントする。持ち込み先のサーバではマウントしない）

```powershell
$iso = 'C:\Temp\26100.1.240331-1435.ge_release_amd64fre_SERVER_LOF_PACKAGES_OEM.iso'
$dst = 'C:\Temp\notepad-ja'
New-Item -ItemType Directory -Force $dst | Out-Null
$img = Mount-DiskImage -ImagePath $iso -Access ReadOnly -PassThru
try {
  $src = (($img | Get-Volume).DriveLetter) + ':\LanguagesAndOptionalFeatures'
  Get-ChildItem $src -Filter 'Microsoft-Windows-Notepad-FoD-Package*ja-JP*.cab' | Copy-Item -Destination $dst
} finally {
  Dismount-DiskImage -ImagePath $iso | Out-Null
}
Get-ChildItem $dst | Get-FileHash
```

（検証の T2-C と同じ方法。12.5 秒で終わった）

### 方法 C：GUI（Windows の端末）

**C-1：7-Zip で取り出す（マウントしない）**　※7-Zip は UDF に対応している。この検証では 7-Zip の操作は試していない

1. ISO を右クリック →「7-Zip」→「開く」
2. `LanguagesAndOptionalFeatures` フォルダを開く
3. 右上の検索ではなく、一覧を名前で並べて、次の 2 つを選ぶ（Ctrl キーを押しながらクリック）
   - `Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab`
   - `Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab`
4. 「展開」を押し、保存先を指定して「OK」

**C-2：エクスプローラーで取り出す（端末でマウントする）**

1. ISO をダブルクリック（DVD ドライブとして開く）
2. `LanguagesAndOptionalFeatures` フォルダを開き、検索ボックスに `Notepad*ja-JP` と入力
3. 上の 2 つの cab を選んでコピーし、端末のフォルダに貼り付ける
4. ドライブを右クリック →「取り出し」

**ハッシュの確認**（どの方法でも）：PowerShell で `Get-FileHash <cab のパス>` を実行し、§1 の値と比べる。

## 3. 閉域のサーバに持ち込む

運用のルールに沿って、2 つの cab をサーバの `C:\work\cabs\` などに置く（検証では GCS のバケットに置き、VM に付けたサービスアカウントで `gcloud storage cp` した）。持ち込んだ後にも `Get-FileHash` で §1 の値と比べる。

## 4. 適用する（サーバ。管理者の PowerShell）

**作業前に、ディスクのスナップショット（またはマシンイメージ）を取る。**

### 4-1. 事前の確認

```powershell
Get-WindowsPackage -Online | Where-Object PackageName -match 'Notepad.*ja-JP'      # 何も出ない（＝入っていない）
Test-Path C:\Windows\System32\ja-JP\notepad.exe.mui                                  # False
dism /online /get-intl | Select-String 'ja-JP'                                       # ja-JP が入っていること（言語パックの適用済み）
```

### 4-2. 適用

```powershell
dism /online /add-package /packagepath:"C:\work\cabs\Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab" /norestart
dism /online /add-package /packagepath:"C:\work\cabs\Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab" /norestart
```

| 期待する結果 | 検証の値 |
|---|---|
| どちらも「The operation completed successfully.」（「操作は正常に完了しました。」）。`$LASTEXITCODE` が 0 | 0（13 秒、7 秒） |
| 再起動は不要 | `RestartNeeded=False` |

### 4-3. 確認

```powershell
Get-WindowsPackage -Online | Where-Object PackageName -match 'Notepad.*ja-JP' | Format-Table PackageName, PackageState
#   Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~10.0.26100.1   Installed
#   Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~10.0.26100.1   Installed
Test-Path C:\Windows\System32\ja-JP\notepad.exe.mui                                  # True
```

**メモ帳を開き直す**（開いているメモ帳は閉じる）。サインインのし直しや再起動は不要だった。

| 合格の基準 | 検証の結果 |
|---|---|
| タイトルが `無題 - メモ帳` | 〇 |
| メニューが `ファイル(F) 編集(E) 書式(O) 表示(V) ヘルプ(H)` | 〇 |
| ステータスバーが `1 行、1 列` | 〇 |

### 4-4. 切り戻し（元に戻す）（T8 で確認）

**サテライトは、入れた後に単独で削除することができない。** 事前に戻し方を決めてから適用すること。

| 方法 | 結果（T8） | 使いどころ |
|---|---|---|
| `dism /online /remove-package /packagename:<サテライトの名前>` | **失敗：`0x800f0805`（指定したパッケージは無効な Windows パッケージです）**。何も変わらない | 使えない |
| `dism /online /remove-package /packagepath:<cab>` | 同じく `0x800f0805` | 使えない |
| `Remove-WindowsPackage` | 同じく `0x800f0805` | 使えない |
| ↑ は入れ方によらない | LP と一緒に自動で入ったもの（T7）も、`/Add-Package` で単独で入れたもの（T8）も同じ | |
| **適用前のバックアップ（GCE ならディスクのスナップショット）から戻す** | 確実 | **推奨**。適用前に取っておく |
| **表示言語を英語に戻す**（`Set-WinUILanguageOverride en-US` などを、そのユーザーの対話型セッションで） | アプリは英語で表示される。サテライトは残るが害はない | 見た目だけ戻したい場合 |
| 親の機能ごと削除：`dism /online /remove-capability /capabilityname:Microsoft.Windows.Notepad~~~~0.0.1.0` → 再起動 | exit 3010。再起動後、メモ帳の本体も ja-JP サテライトも消えた（メモ帳がなくなる） | その機能自体が不要な場合 |
| ↑ の後に入れ直す：`dism /online /add-capability ... /source:<ISO>\LanguagesAndOptionalFeatures /limitaccess` | exit 0（73 秒）。ja-JP サテライトも一緒に入り日本語になる。ただし**メモ帳の本体が ISO の版（26100.1）に戻る**（T6 と同じ） | 機能を戻したい場合。LCU で版をそろえる |

```powershell
# 適用前のバックアップの代わりに、少なくとも状態を記録しておく
Get-WindowsPackage -Online | Out-File C:\work\before-packages.txt
```

## 5. 失敗したときの切り分け

| 症状 | 確認すること |
|---|---|
| DISM が `0x800f081e`（パッケージが適用対象でない） | cab が Server 2025（26100）用か。ISO が Windows 11 用など、別の製品のものでないか |
| DISM が `0x800f0922` などで失敗 | `C:\Windows\Logs\CBS\CBS.log` と `C:\Windows\Logs\DISM\dism.log`。保留中の再起動がないか（`Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'`） |
| 入ったのにメモ帳が英語 | そのユーザーの表示言語が日本語か（`Get-WinUILanguageOverride` が `ja`）。**表示言語の設定は、そのユーザーがサインインした画面（RDP など）の中で行う**こと（SSH や WinRM からの設定は、次のサインインに反映されなかった。T3a）。ほかのアプリ（エクスプローラーなど）も英語なら、メモ帳ではなく表示言語の問題 |
| ほかのユーザーで英語 | ユーザーごとの表示言語の設定。新しいユーザーの既定は、設定のコピー（`Copy-UserInternationalSettingsToSystem -WelcomeScreen $true -NewUser $true`）で決まる |

## 6. あとで LCU を当てるとき（バージョンの追従）（T9 で確認）

- 今回入れたサテライトは ISO の版（**26100.1**）。OS（26100.34034）と版が違っても、表示には問題がなかった（T4）。
- **すでに入っている同じ LCU（KB5143580、26100.34034）を .msu で当て直すと、サテライトも新しい版にそろう**（T9）。WSUS／Windows Update は同じ LCU を配らないので、手動で当てる。

```powershell
# チェックポイント更新（KB5043080）の .msu も同じフォルダに置いておく（Catalog で一緒に出てくる）
dism /online /add-package /packagepath:"C:\work\lcu\windows11.0-kb5143580-x64_bb20f6fca5282bdfa7e60318a930a73da82e53e8.msu" /norestart
# → exit 3010（再起動が必要）。n2d-standard-2 で 907 秒
shutdown /r /t 0
```

| 項目 | 当て直す前 | 当て直して再起動した後 |
|---|---|---|
| 「同じ LCU が入っている」ことで止まるか | — | **止まらない**。処理して 3010 を返す |
| メモ帳の ja-JP サテライト（amd64） | 26100.1 | **26100.34029**（en-US と同じ） |
| `System32\ja-JP\notepad.exe.mui` | 10.0.26100.1 | **10.0.26100.32860**（en-US と同じ） |
| 言語パック（ja-JP） | 26100.1 | **26100.34034** |
| 29 個のサテライト | すべて 26100.1 | **28 個が en-US と同じ版**（16 個が 26100.34029 に。残りは en-US も 26100.1 のもの） |
| 例外 | | **IE（`InternetExplorer-Optional-Package~amd64`）だけ、ja-JP が 11.0.26100.1 のまま**（en-US は 11.0.26100.34029） |
| メモ帳・ペイントの表示 | 日本語 | 日本語（`evidence/T9-after-lcu-*.png`） |

- 確認方法：`.\lang-check.ps1` のほか、CBS のレジストリで ja-JP と en-US の版を比べる（`evidence/logs/T9-cmp.txt` の作り方は RESULTS.md の T9）。
- 次の月の LCU を WSUS で当てた場合も同じようにそろう想定（未確認）。

## 7. ほかのアプリについて（当てるべきサテライトの一覧）

メモ帳以外にも、同じ理由で日本語になっていない FOD がある。ISO にある ja-JP サテライト 41 個について、本番と同じ状態（repro）で、**親の FOD が入っているのに ja-JP サテライトがないもの**を CBS のレジストリで調べた結果、**29 個**だった（T8。`evidence/logs/T8-satellite-state-repro.txt`）。

> **注意（T8 で判明）**：`Get-WindowsPackage` と `dism /get-packages` は、Telnet、TFTP、SimpleTCP、WinOcr、ServerCoreFonts などの FOD を一覧に出さない。そのため、最初にまとめた一覧（15 個）では 14 個を見落としていた。`scripts/add-lang-satellites.ps1` は、レジストリを見るように直した。

ISO の中のパスはどれも `\LanguagesAndOptionalFeatures\` の直下（ISO を D: にマウントすれば `D:\LanguagesAndOptionalFeatures\…`）。

| # | ISO の中のパス | サイズ（バイト） | 主なアプリ・機能 |
|---|---|---:|---|
| 1 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 23,767 | メモ帳 |
| 2 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 18,616 | メモ帳（32 ビット版） |
| 3 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-MSPaint-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 30,165 | ペイント |
| 4 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-MSPaint-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 30,245 | ペイント（32 ビット版） |
| 5 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-PowerShell-ISE-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 307,865 | PowerShell ISE |
| 6 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-PowerShell-ISE-FOD-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 38,332 | PowerShell ISE（x86） |
| 7 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-MediaPlayer-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 160,406 | Windows Media Player |
| 8 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-MediaPlayer-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 54,894 | Windows Media Player（32 ビット版） |
| 9 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-StepsRecorder-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 22,745 | ステップ記録ツール |
| 10 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-StepsRecorder-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 18,538 | ステップ記録ツール（32 ビット版） |
| 11 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-VBSCRIPT-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 25,930 | VBScript のメッセージ |
| 12 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-VBSCRIPT-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 21,608 | VBScript のメッセージ（32 ビット版） |
| 13 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-SnippingTool-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 26,738 | Snipping Tool |
| 14 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-InternetExplorer-Optional-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 31,307 | IE モード |
| 15 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-SenseClient-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 32,128 | Microsoft Defender for Endpoint |
| 16 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-Telnet-Client-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 32,090 | Telnet クライアント（**`Get-WindowsPackage` に出ない**） |
| 17 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-TFTP-Client-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 28,400 | TFTP クライアント（**`Get-WindowsPackage` に出ない**） |
| 18 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-SimpleTCP-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 24,967 | Simple TCP/IP サービス（**`Get-WindowsPackage` に出ない**） |
| 19 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-SmbDirect-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 28,729 | SMB Direct（**`Get-WindowsPackage` に出ない**） |
| 20 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-ProjFS-OptionalFeature-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 21,808 | Projected File System（**`Get-WindowsPackage` に出ない**） |
| 21 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-WinOcr-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 26,404 | Windows の OCR（**`Get-WindowsPackage` に出ない**） |
| 22 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-WinOcr-FOD-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 22,666 | Windows の OCR（32 ビット版）（**`Get-WindowsPackage` に出ない**） |
| 23 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-EnterpriseClientSync-Host-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 43,737 | ワークフォルダー（Work Folders）（**`Get-WindowsPackage` に出ない**） |
| 24 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-EnterpriseClientSync-Host-FOD-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 22,674 | ワークフォルダー（32 ビット版）（**`Get-WindowsPackage` に出ない**） |
| 25 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-BitmapFonts-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 21,986 | フォント（ビットマップ）（**`Get-WindowsPackage` に出ない**） |
| 26 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-MinConsoleFonts-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 22,652 | フォント（コンソール）（**`Get-WindowsPackage` に出ない**） |
| 27 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-Support-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 27,359 | フォント（サポート）（**`Get-WindowsPackage` に出ない**） |
| 28 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-TrueType-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 22,736 | フォント（TrueType）（**`Get-WindowsPackage` に出ない**） |
| 29 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-ServerCoreFonts-NonCritical-Fonts-UAPFonts-FOD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 22,074 | フォント（UAP）（**`Get-WindowsPackage` に出ない**） |

合計 1,211,566 バイト（約 1.2 MB）。repro の状態に 29 個を `add-lang-satellites.ps1 -Apply` で入れたところ、すべて exit 0、再起動不要、303 秒（n2d-standard-2）。メモ帳もペイントも日本語になった（`evidence/T8-29cabs-*.png`、`evidence/logs/T8-add-29.txt`）。

**当てなくてよいもの**

- ISO にあるが、親の FOD が入っていない 12 個（WMIC、StorageManagement、OneCore-StorageManagement、TPM-Diagnostics（各 amd64・wow64）、Console-Host-Legacy、Printing-PMCPPC、RasRip、Server-AppCompat）。**入れてはいけない**：親がなくても DISM は exit 0 で入れてしまい（T8。WMIC で確認）、後から削除もできない（§4-4）。
- `Microsoft-Windows-Licenses-ServerTurbine-Package`：ISO に ja-JP の cab がない。ライセンスの部品で表示に関係しない。
- 言語機能（`Microsoft-Windows-LanguageFeatures-Basic-ja-jp-Package~31bf3856ad364e35~amd64~~.cab`、`…-Fonts-Jpan-Package~31bf3856ad364e35~amd64~~.cab`）：表示には不要（T5）。build-order.md では入れている。

**DISM が止めてくれないもの（自分で防ぐ）**

| 場合 | 結果 |
|---|---|
| 版が違う（サテライト 26100.1、本体 26100.34029） | 入り、正常に表示される（T4）。LCU でそろえる想定 |
| **親の FOD が入っていない** | **exit 0 で入ってしまう**（T8、WMIC）。`add-lang-satellites.ps1` は親を確かめてから入れる |
| 別の製品の同じビルドの cab（Windows 11 24H2 の LOF ISO など） | 未確認。入ってしまうおそれがあるので、必ず Server 2025 の LOF ISO から取り出す |

**取り出しと適用**

```bash
# インターネット側の Linux 端末：ja-JP のサテライトを全部（41 個、約 8.7 MB）取り出す
venv/bin/python iso-extract.py lof.iso extract '~(amd64|wow64)~ja-JP~\.cab$' ./cabs
```

```powershell
# サーバ：41 個を置いたフォルダを指定すると、親が入っていて ja-JP がないものだけを選ぶ
.\add-lang-satellites.ps1 -Source C:\work\cabs           # 一覧（ADD／skip: FoD not installed／skip: already installed）
.\add-lang-satellites.ps1 -Source C:\work\cabs -Apply    # 入れる
```

本番で入っている FOD が検証の VM と違えば、対象も変わる。必ず `-Apply` なしで一覧を確かめてから入れること。
