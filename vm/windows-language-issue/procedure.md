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

## 5. 失敗したときの切り分け

| 症状 | 確認すること |
|---|---|
| DISM が `0x800f081e`（パッケージが適用対象でない） | cab が Server 2025（26100）用か。ISO が Windows 11 用など、別の製品のものでないか |
| DISM が `0x800f0922` などで失敗 | `C:\Windows\Logs\CBS\CBS.log` と `C:\Windows\Logs\DISM\dism.log`。保留中の再起動がないか（`Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'`） |
| 入ったのにメモ帳が英語 | そのユーザーの表示言語が日本語か（`Get-WinUILanguageOverride` が `ja`）。**表示言語の設定は、そのユーザーがサインインした画面（RDP など）の中で行う**こと（SSH や WinRM からの設定は、次のサインインに反映されなかった。T3a）。ほかのアプリ（エクスプローラーなど）も英語なら、メモ帳ではなく表示言語の問題 |
| ほかのユーザーで英語 | ユーザーごとの表示言語の設定。新しいユーザーの既定は、設定のコピー（`Copy-UserInternationalSettingsToSystem -WelcomeScreen $true -NewUser $true`）で決まる |

## 6. あとで LCU を当てるとき（バージョンの追従）

- 今回入れたサテライトは ISO の版（**26100.1**）。OS（26100.34034）と版が違っても、表示には問題がなかった（T4）。
- LCU を当てると、入っている言語の部品も最新の版に更新される、と Microsoft のドキュメントにある（「言語パックや FOD を追加した後は、LCU を再インストールする」）。**この検証では LCU を当てていないので、更新されることは未確認**。
- 確認方法：LCU を当てた後に `Get-WindowsPackage -Online | Where-Object PackageName -match 'Notepad.*ja-JP'` で、版が LCU と同じ（例：26100.34029 以降）になっていること。
- **同じ LCU がすでに入っている場合、WSUS／Windows Update は同じ LCU を配らない**ので、版をそろえるには .msu を手動で当てる（`dism /online /add-package /packagepath:<LCU>.msu`）。次の月の LCU を WSUS で当てれば、そのときにそろう想定。

## 7. ほかのアプリについて

メモ帳以外にも、同じ理由で日本語になっていない FOD がある。検証の VM（GCE の公開イメージ v20261216）で、「en-US のサテライトは入っているのに ja-JP のサテライトがない」FOD を調べた結果（T3 の `lang-check.ps1` の 6c）が次の表。ISO のフォルダの中にある言語パックから入れた T7 では、表の 15 個がすべて自動で入った。

ISO の中のパスはどれも `\LanguagesAndOptionalFeatures\` の直下（ISO を D: にマウントすれば `D:\LanguagesAndOptionalFeatures\…`）。名前の共通部分 `~31bf3856ad364e35~` は省略していない。

| # | ISO の中のパス | サイズ（バイト） | 主なアプリ |
|---|---|---:|---|
| 1 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 23,767 | メモ帳 |
| 2 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 18,616 | メモ帳（32 ビット版、SysWOW64） |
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
| 14 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-InternetExplorer-Optional-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 31,307 | IE のモード |
| 15 | `\LanguagesAndOptionalFeatures\Microsoft-Windows-SenseClient-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 32,128 | Microsoft Defender for Endpoint |

合計 約 0.8 MB。

- **当てなくてよいもの**：`Microsoft-Windows-Licenses-ServerTurbine-Package`（amd64）も 6c に出るが、ISO に ja-JP の cab がなく、T7（正しい手順）でも入らなかった。ライセンスの部品で表示に関係しないので対象外。
- **表示には不要だが、build-order.md では入れているもの**（言語機能。T5 で、これだけでは直らないことを確認済み）：
  - `\LanguagesAndOptionalFeatures\Microsoft-Windows-LanguageFeatures-Basic-ja-jp-Package~31bf3856ad364e35~amd64~~.cab`（60,590,466 バイト）
  - `\LanguagesAndOptionalFeatures\Microsoft-Windows-LanguageFeatures-Fonts-Jpan-Package~31bf3856ad364e35~amd64~~.cab`（53,180,839 バイト）
- **まとめて取り出す（インターネット側の Linux 端末）**：表の 15 個だけを取り出すには次のようにする。ISO には ja-JP のサテライトが全部で 41 個（約 8.7 MB）あるので、迷うときは `'~(amd64|wow64)~ja-JP~\.cab$'` で全部を持ち込み、`add-lang-satellites.ps1` に必要なものだけを選ばせてもよい。

  ```bash
  venv/bin/python iso-extract.py lof.iso extract '(Notepad-FoD|MSPaint-FoD|PowerShell-ISE-FOD|MediaPlayer|StepsRecorder|VBSCRIPT-FoD|SnippingTool-FoD|InternetExplorer-Optional|SenseClient-FoD)-Package~31bf3856ad364e35~(amd64|wow64)~ja-JP~\.cab$' ./cabs
  ```
- **本番で対象がこの表と同じとは限らない**：入っている FOD が検証の VM と違えば、必要な cab も変わる。本番で `lang-check.ps1` の 6c、または `add-lang-satellites.ps1`（`-Apply` なし）を実行して、足りないものの一覧を確かめてから持ち込むこと。

試験の対象（インプット §8 No.8）に含まれるなら、同じ方法で入れる。まとめて入れるには `scripts/add-lang-satellites.ps1`（入っている FOD に合う ja-JP の cab を探して入れる。`-Apply` を付けなければ一覧を出すだけ）を使う。

```powershell
.\add-lang-satellites.ps1 -Source C:\work\cabs           # 足りないものの一覧（持ち込んだ cab があるかも表示）
.\add-lang-satellites.ps1 -Source C:\work\cabs -Apply    # 入れる
```
