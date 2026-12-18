# 結果（記録シート）

- 計画: [README.md](README.md) §3
- 判定の基準（インプット §6-2）：メモ帳のタイトルが `無題 - メモ帳`、メニューが `ファイル 編集 書式 表示 ヘルプ`。`Microsoft-Windows-Notepad-FoD-Package ~amd64~ja-JP~` と `~wow64~ja-JP~` が Installed

## 0. まとめ

| No | 内容 | 判定 |
|---|---|---|
| T0 | 公開イメージ v20261216 は本番とほぼ同じ状態（26100.34034、メモ帳のパッケージ、KB） | — |
| T2 | 閉域のサーバ上で、マウントせずに取り出す方法はない（tar.exe は UDF を読めない）。インターネット側で cab を取り出して持ち込むのは可 | — |
| T3 | LP の cab だけをコピーして適用 → OS は日本語、メモ帳は英語（**再現**） | 再現 OK |
| **T4** | **メモ帳の ja-JP サテライト 2 つを Add-Package → 日本語。LCU なし、再起動なし** | **合格** |
| T5 | Language.Basic／Fonts.Jpan を追加 → 英語のまま | 効かない |
| T6 | メモ帳を削除（再起動）→ ISO から追加 → 日本語（サテライトが自動で入る）。本体が 26100.1 に戻る | 合格（推奨しない） |
| T7 | ISO のフォルダの中の LP をそのまま指定 → サテライトも自動で入る。新しいユーザーでも日本語 | 合格 |
| **T8** | **サテライトは削除できない**（`0x800f0805`。入れ方によらない）。親の FOD がなくても exit 0 で入ってしまう。当てる対象は 15 個ではなく **29 個**（`Get-WindowsPackage` に出ない FOD がある）。29 個を入れて日本語、再起動不要 | 重要な注意点 |
| **T9** | 29 個を入れた後、すでに入っている最新の LCU（KB5143580）を .msu で当て直す → 3010、再起動。**サテライトと LP が LCU の版にそろう**（28/29 が en-US と同じ版。IE だけ 26100.1 のまま）。表示は日本語のまま | 合格 |


## 1. 記録シート

| No | 実施日時 | 実施したこと（コマンド） | 結果（成功／エラーコード） | メモ帳の表示 | ja-JP の Notepad パッケージ（amd64／wow64） | get-intl の ja-JP | 判定 | 証跡（ログ、画像） |
|---|---|---|---|---|---|---|---|---|
| T0 | 2026-12-18 01:16 | 構築直後に `lang-check.ps1`、`t0-net.ps1` | 成功 | 英語（表示言語も英語） | なし／なし | ja-JP なし（en-US のみ） | 閉域・認証 OK | §3-T0 |
| T1 | | | | | | | | |
| T2-A | 2026-12-18 02:17 | 閉域の VM で `tar.exe -tf`／`-xf`（bsdtar 3.8.9） | tar -t は exit 0 だが `README.TXT` しか見えない。-x は「Not found in archive」 | — | — | — | **不可** | §3-T2-A |
| T2-B | 2026-12-18 01:35 | ローカル（WSL）で `scripts/iso-extract.py`（pycdlib）で一覧・取り出し | 成功（1 秒未満） | — | — | — | **可** | §3-T2-B |
| T2-C | 2026-12-18 02:19 | `Mount-DiskImage -Access ReadOnly` → 必要な cab をコピー → `Dismount-DiskImage`（1 本のスクリプト） | 成功（12.5 秒。終了後はマウントなし） | — | — | — | 可（マウントを伴う） | §3-T2-A |
| T3a | 2026-12-18 01:38 | LP cab を Add-Package、言語の設定は SSH から → 再起動 | 成功（305 秒） | 英語（OS も英語） | なし／なし | ja-JP：Partially localized | 設定の方法が誤り | §3-T3a |
| T3 | 2026-12-18 01:56〜02:07 | base から：LP cab を Add-Package（334 秒）＋システムロケール・タイムゾーン（SSH）→ 再起動 → **ユーザーの言語設定は対話型セッションで** → 再起動 → スナップショット wli-win-repro | 成功 | **英語**（OS は日本語）＝**再現** | なし／なし | ja-JP：Partially localized、Fallback en-US | 再現 OK | §3-T3、`evidence/T3-repro.png`、`evidence/logs/T3-lang-check.txt` |
| T4a | 2026-12-18 01:49〜01:52 | T3a に Notepad の ja-JP サテライト 2 つを Add-Package（LCU なし）→ 対話型セッションで言語を設定し直し → 再起動 | 成功（10 秒、7 秒。再起動不要） | **日本語**（無題 - メモ帳） | 26100.1 Installed／26100.1 Installed | 同上 | 合格（参考） | §3-T3a |
| T4 | 2026-12-18 02:13 | repro に Notepad の ja-JP サテライト（amd64・wow64）を Add-Package。**LCU なし、再起動なし** → メモ帳を起動し直す | 成功（13 秒、7 秒、exit 0、RestartNeeded=False） | **日本語**（無題 - メモ帳） | 26100.1 Installed／26100.1 Installed | 変わらず | **合格** | §3-T4、`evidence/T4-fixed-no-lcu-no-reboot.png`、`evidence/T4-wow64-notepad.png` |
| T5 | 2026-12-18 02:24〜 | repro から：ISO をマウントし `DISM /Add-Capability Language.Basic`、`Language.Fonts.Jpan` `/Source:<ISO>\\LanguagesAndOptionalFeatures /LimitAccess` | 成功（Basic 109 秒、exit 0。Fonts.Jpan も Installed） | **英語のまま** | なし／なし | **Partially localized のまま** | サテライトは自動では入らない | §3-T5、`evidence/T5-language-fod-still-english.png` |
| T6 | 2026-12-18 07:58〜08:16 | repro から：`DISM /Remove-Capability Microsoft.Windows.Notepad` → **再起動** → `/Add-Capability /Source:<ISO> /LimitAccess` | remove：3010（再起動が必要）。再起動せずに add すると **1168 で失敗**。再起動後の add：exit 0（133 秒） | **日本語** | 26100.1 Installed／26100.1 Installed（自動で入った） | 変わらず | 合格。ただし**メモ帳本体が 26100.1 に戻る** | §3-T6、`evidence/T6-readd-notepad-japanese.png` |
| T7 | 2026-12-18 08:20〜08:40 | base から：ISO をマウントし、**`LanguagesAndOptionalFeatures` の中の LP の cab を直接指定して Add-Package**（407 秒）→ Language.Basic（88 秒）→ Fonts.Jpan（78 秒）→ ロケール・TZ → 再起動 → 対話型セッションで言語を設定し `Copy-UserInternationalSettingsToSystem` → 再起動 | すべて exit 0 | **日本語**（管理者、新しいユーザーとも。ペイントも日本語） | 26100.1 Installed／26100.1 Installed（**LP と同時に自動で入った**） | Partially localized（変わらない） | **合格** | §3-T7、`evidence/T7-*.png`、`evidence/logs/T7-lang-check.txt` |

## 2. 使ったファイル（ハッシュ）

| ファイル | 入手元 | サイズ | SHA-256 |
|---|---|---|---|
| LOF ISO（`26100.1.240331-1435.ge_release_amd64fre_SERVER_LOF_PACKAGES_OEM.iso`） | 評価センター（`go.microsoft.com/fwlink/?linkid=2273506`） | 6,864,345,088 | `72c33705d0c35610cba354de8c3cbf1274b55a096227135b5bd8babb8b222be3` |
| `Microsoft-Windows-Server-Language-Pack_x64_ja-jp.cab` | ISO の `LanguagesAndOptionalFeatures\` | 57,264,757 | `93b75570b55f7bcbe818972794a0dbc626f69fd9960a36e492d6aa5b957a66e8` |
| `Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab` | 同上 | 23,767 | `1b9074d81e7b11388460302c43572c80c225ad86fe815de16f191d997e0e046c` |
| `Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab` | 同上 | 18,616 | `c500d73df187cdde62f2965b8b1098b76321269b72b25a057612ee63327db825` |

## 3. 詳細

### T0：構築直後（2026-12-18 01:16）

**イメージ v20261216 は、本番の状態とほぼ同じだった**（KB を当てずに、本番と同じ条件になった）。

| 項目 | 検証 VM（v20261216） | 本番（インプット §4） |
|---|---|---|
| ビルド | 26100.34034 | 26100.34034 |
| LCU の履歴 | RollupFix 1742（Staged）→ 32522（2026/03/06、Superseded）→ **34034（Installed）** | 同じ（本番は 34034 の InstallTime が 2026/12/17） |
| HotFix | KB5134634、KB5143580、KB5137282（2026/12/16）、KB5078739（2026/03/06） | KB5134634、KB5143580、KB5137282（2026/12/17）、KB5126645（2026/10/26） |
| メモ帳のパッケージ | amd64 の本体・en-US は 34029、**wow64 の en-US だけ 26100.1** | 同じ |
| `Language.*~ja-JP` | すべて NotPresent | 同じ |

- 本番の「wow64 の en-US だけ 26100.1」は、**GCE の公開イメージがもともとそうなっている**（本番の作業で生じたものではない）。
- メモ帳の MUI ファイル：`System32\en-US\notepad.exe.mui` だけがある（版は 10.0.26100.32860）。**`SysWOW64\en-US\notepad.exe.mui` もない**（`SysWOW64\notepad.exe` はある）。
- 閉域の確認：`www.catalog.update.microsoft.com:443`、`download.windowsupdate.com:443`、`www.google.com:443` には届かない。`storage.googleapis.com` は 199.36.153.8〜11 に解決されて 443 に届く。`kms.windows.googlecloud.com:1688` にも届く。
- ライセンス：`VOLUME_KMSCLIENT`、Licensed（KMS は kms.windows.googlecloud.com:1688）。
- VM の中の gcloud は、何もしなくてもサービスアカウント（`wli-vm@...`）を使う。ただし、gcloud の 1 回の実行に数十秒かかる。
- `tar.exe --version`：`bsdtar 3.8.9 - libarchive 3.8.9`。
- ディスク：C: の使用量 29.1GB、空き 99.6GB。


### T2-B：インターネット側の端末で cab だけを取り出す（2026-12-18 01:35）

- ローカル端末（WSL の Linux）で、Python の pycdlib（`pip install pycdlib`）を使う `scripts/iso-extract.py` で、**ISO をマウントせずに**一覧と取り出しができた。3 つの cab の取り出しは 1 秒未満。
- 注意：Microsoft の ISO の中身は UDF の部分にあり、ファイル名は 16 ビット（UTF-16BE）で入っている。そのまま UTF-8 で読むと文字化けする（スクリプトで対応済み）。
- **ISO の構成**：最上位は `LanguagesAndOptionalFeatures\`（2,077 ファイル。うち `metadata\` が 80）と `Windows Preinstallation Environment\`（1,580 ファイル。WinPE 用）の 2 つ。
- **ja-JP の部品（`LanguagesAndOptionalFeatures\` の中、実物のファイル名）**：
  - 言語パック：`Microsoft-Windows-Server-Language-Pack_x64_ja-jp.cab`
  - メモ帳のサテライト：`Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab`、`~wow64~ja-JP~.cab`
  - 言語機能：`Microsoft-Windows-LanguageFeatures-{Basic-ja-jp,Fonts-Jpan,Handwriting-ja-jp,OCR-ja-jp,Speech-ja-jp,TextToSpeech-ja-jp}-Package~31bf3856ad364e35~amd64~~.cab`
  - そのほかの FOD の ja-JP サテライト：ペイント、PowerShell ISE、メディアプレーヤー、VBScript、WMIC、Snipping Tool、ステップ記録ツール、IE、Defender（SenseClient）、AppCompat など 40 個以上
  - メタデータ：`metadata\ServerTargetCompDBForISO_FOD_ja-JP.xml.cab`、`ServerTargetCompDBForISO_ja-JP.xml.cab`
- **LXP（`.appx`）は ISO に含まれていない**（`.appx` は 0 件）。→ インプットのケース 5（LXP の追加）は、この ISO ではできない。
- 取り出した 3 つの cab は `gs://miumosh-sb-test01-wli-lof/cabs/` に置いた（持ち込みの最小構成。合計 約 57MB）。

### T3a／T4a：1 回目（言語の設定を SSH から行った）（2026-12-18 01:38〜01:52）

base から、言語パックの cab を `DISM /Add-Package`（305 秒、exit 0）→ **SSH のセッションから** `Set-WinUILanguageOverride ja-JP`、`Set-WinUserLanguageList ja-JP`、`Set-Culture`、`Set-WinHomeLocation 122`、`Set-WinSystemLocale ja-JP`、`Set-TimeZone` → 再起動、の順に行った。

| 時点 | 画面 | 証跡 |
|---|---|---|
| 再起動の後 | **OS もメモ帳も英語**（ごみ箱が「Recycle Bin」、検索が「Search」）。日付の表示だけが日本式 | `evidence/T3a-ssh-settings-english.png` |
| メモ帳のサテライト（amd64・wow64）を `DISM /Add-Package`（10 秒と 7 秒、exit 0、**再起動は不要**）→ メモ帳を起動し直す | 英語のまま | `evidence/T4a-ssh-settings-english.png` |
| 英語側と日本語側の MUI が同じ版（26100.1）の winver、文字コード表 | これも英語 → **MUI の版の違いは原因ではない** | `evidence/T3a-winver-english.png` |
| **ユーザーの対話型セッションの中で**（タスク スケジューラの `/IT`）同じ設定をやり直す → 再起動（自動ログオン） | **OS もメモ帳も日本語**。「無題 - メモ帳」「ファイル(F) 編集(E) 書式(O) 表示(V) ヘルプ(H)」「1 行、1 列」 | `evidence/T4a-after-interactive-settings-japanese.png` |

分かったこと：

1. **言語パック（26100.1）とメモ帳のサテライト（26100.1）を、26100.34034 の OS に入れて、LCU を当て直さなくても、メモ帳は日本語で表示された。** MUI の版が OS と違っていても、表示はされる（LCU の当て直しは、版をそろえて脆弱性の修正を入れるために必要なのであって、表示のためには必須ではなかった）。
2. **表示言語の設定は、そのユーザーの対話型のセッション（RDP や画面のサインイン）の中で行う必要がある。** SSH（ネットワーク ログオン）から `Set-WinUILanguageOverride` などを実行すると、`WindowsOverride=ja` は書かれるが、`HKCU\Control Panel\Desktop\MuiCached\PreferredUILanguagesPending` が書かれず、次のサインインでも表示言語が切り替わらなかった。対話型のセッションで実行すると `PreferredUILanguagesPending = ja-JP` が書かれ、次のサインインで日本語になった。
3. 言語パックの適用後の状態（`dism /get-intl`）：既定のシステム UI 言語は en-US、ja-JP は「Partially localized language, MUI type、Fallback en-US」。本番と同じ。
4. 言語パックの適用で、`Microsoft-Windows-Licenses-ServerDatacenter-Package~ja-JP~10.0.26100.1` が Installed、`Licenses-ServerTurbine` と `Networking-RemoteAccess-PowerShell-Base` の ja-JP が Staged になった（本番は LCU の当て直しで 32370 などになっている）。
5. マシン全体の設定 `HKLM\SYSTEM\CurrentControlSet\Control\MUI\Settings\PreferredUILanguages` は `en-us` のままだが、ユーザーの設定が優先されて日本語になった。

→ この VM は T3 と T4 を続けて行った状態になっている。**再現の状態（OS は日本語、メモ帳は英語）を画面で確かめるために、base に戻してやり直す（T3b、T4b）。**

### T3：事象の再現（2026-12-18 01:56〜02:07）

base（構築直後）から、次の順で行った。

1. （SSH）`gcloud storage cp` で LP の cab を取得 → `DISM /Online /Add-Package /PackagePath:...\Microsoft-Windows-Server-Language-Pack_x64_ja-jp.cab /NoRestart`（334 秒、exit 0）
2. （SSH）`Set-WinSystemLocale ja-JP`、`Set-TimeZone 'Tokyo Standard Time'` → 再起動
3. （**ユーザーの対話型セッション**）`Set-WinUserLanguageList ja-JP -Force`、`Set-WinUILanguageOverride ja-JP`、`Set-Culture ja-JP`、`Set-WinHomeLocation 122` → 再起動

結果：**OS は日本語（ごみ箱、検索）、メモ帳は `Untitled - Notepad`。インプット §3 の事象を再現できた。**

| 確認 | 結果（本番との比較） |
|---|---|
| ja-JP のパッケージ | LanguagePack 26100.1 Installed、Licenses-ServerDatacenter 26100.1 Installed、Licenses-ServerTurbine と RemoteAccess-PowerShell-Base は Staged。**Notepad の ja-JP はない**（本番と同じ。本番は LCU の当て直しで LP などが 34034 になっている点だけが違う） |
| `get-intl` | 既定のシステム UI 言語 en-US、システムロケール ja-JP、タイムゾーン Tokyo、ja-JP は「Partially localized language, MUI type、Fallback en-US」（本番と同じ） |
| `Language.*` | すべて NotPresent（本番と同じ） |
| メモ帳の MUI | `System32\en-US\notepad.exe.mui` だけ。`System32\ja-JP\notepad.exe.mui` がない |
| ユーザー | UI Override ja、SystemLocale ja-JP、Culture ja-JP、HomeLocation 122（本番と同じ） |

### T4：本命の修復（LCU なし）（2026-12-18 02:13）

wli-win-repro の状態から：

```powershell
dism /online /add-package /packagepath:"C:\work\cabs\Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~.cab" /norestart
dism /online /add-package /packagepath:"C:\work\cabs\Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~.cab" /norestart
```

| 確認 | 結果 |
|---|---|
| DISM | どちらも exit 0（13 秒、7 秒）。`RestartNeeded=False`、`RebootPending=False` |
| パッケージ | `Notepad-FoD-Package~amd64~ja-JP~10.0.26100.1`、`~wow64~ja-JP~10.0.26100.1` が Installed |
| MUI | `System32\ja-JP\notepad.exe.mui`（10.0.26100.1）ができた。`SysWOW64\ja-JP\notepad.exe.mui` はできない（もともと `SysWOW64\en-US` にもない） |
| **画面** | **メモ帳を起動し直すだけで「無題 - メモ帳」「ファイル(F) 編集(E) 書式(O) 表示(V) ヘルプ(H)」「1 行、1 列」**。再起動もサインインのし直しも不要だった。`SysWOW64\notepad.exe` を起動しても日本語 |

→ **原因の仮説（メモ帳の ja-JP サテライトが入っていない）は正しかった。サテライトの cab 2 つ（合計 約 42KB）を入れれば直る。LCU の当て直しは表示のためには不要**（版をそろえるために、後で当てる累積更新で 26100.1 → 最新に更新される想定。**これは未検証**）。

### T2-A／T2-C：閉域のサーバの上で ISO から取り出す（2026-12-18 02:17〜02:19）

- GCS → VM の ISO の取得：104 秒（6.4GB）。SHA-256 はローカルで取ったものと一致（`Get-FileHash` 33 秒）。
- **T2-A（Windows 標準の `tar.exe`）：取り出せない。** `tar -tf` は exit 0 だが、出てくるのは `.` と `README.TXT` の 2 行だけ。`README.TXT` の中身は「This disc contains a "UDF" file system and requires an operating system that supports the ISO-13346 "UDF" file system specification.」。Microsoft の ISO の本体は UDF の部分にあり、Windows の tar（libarchive）は UDF を読めない（ISO9660 の部分にはダミーのファイルしかない）。
- **T2-C（マウントを含むスクリプト）：取り出せる。** `Mount-DiskImage -Access ReadOnly -PassThru` → `Get-Volume` でドライブ文字を取得 → cab をコピー → `finally` で `Dismount-DiskImage`。12.5 秒。ハッシュは T2-B と一致。
- **結論：閉域のサーバの上で、Windows の標準機能だけを使い、マウントせずに取り出す方法はない。** マウントを避けるなら、**インターネット側の端末で cab だけを取り出して持ち込む（T2-B）**。持ち込むのは LP（57MB）とサテライト（約 42KB）だけになる。
  - Linux の端末：`scripts/iso-extract.py`（pycdlib）。T2-B で確認済み。
  - Windows の端末：7-Zip（UDF に対応している）。**この検証では未確認**（閉域の VM には 7-Zip を持ち込んでいない）。
  - インターネット側の Windows 端末でマウントしてコピーするのも一つの方法（持ち込み先のサーバではマウントしない）。

### T5：言語機能 FOD の追加（2026-12-18 02:24〜）

repro から、ISO をマウントして（`D:\\LanguagesAndOptionalFeatures`）、次を実行した。

```powershell
dism /online /add-capability /capabilityname:Language.Basic~~~ja-JP~0.0.1.0 /source:D:\LanguagesAndOptionalFeatures /limitaccess /norestart
dism /online /add-capability /capabilityname:Language.Fonts.Jpan~~~und-JPAN~0.0.1.0 /source:D:\LanguagesAndOptionalFeatures /limitaccess /norestart
```

| 確認 | 結果 |
|---|---|
| DISM | Language.Basic：exit 0（109 秒）。Language.Fonts.Jpan：Installed になった（途中で SSH の接続が切れたため、所要時間と終了コードは取れなかった。DISM のログでは 07:54 に処理が終わっている） |
| 追加されたパッケージ | `LanguageFeatures-Basic-ja-jp-Package~10.0.26100.1`、`LanguageFeatures-Fonts-Jpan-Package~10.0.26100.1` の 2 つだけ |
| **メモ帳のサテライト** | **入らない**（`Notepad-FoD-Package~ja-JP` なし、`System32\\ja-JP\\notepad.exe.mui` なし） |
| 画面 | **`Untitled - Notepad` のまま** |
| `get-intl` | ja-JP は「Partially localized language, MUI type」のまま（言語機能を足しても「完全にローカライズ」にはならない） |

→ **言語機能 FOD（Basic、Fonts）は、日本語の入力やフォントのためのもので、メモ帳の表示は直らない。** `/Source` に ISO を指定しても、導入済みの FOD のサテライトは一緒には入らない。

**運用上の注意**：SSH（IAP トンネル）で長い DISM を実行すると、接続が切れて結果が返らないことがあった（処理は VM の中で最後まで動いていた）。長い処理は、ログをファイルに出して後から確認する方がよい。

### T6：メモ帳の入れ直し（2026-12-18 07:58〜08:16）

repro から：

| 手順 | 結果 |
|---|---|
| `dism /online /remove-capability /capabilityname:Microsoft.Windows.Notepad~~~~0.0.1.0 /norestart` | exit **3010**（再起動が必要）、40 秒。状態は `UninstallPending` |
| 再起動せずに `/add-capability ... /source:D:\\LanguagesAndOptionalFeatures /limitaccess` | **exit 1168（要素が見つかりません）で失敗**（94 秒）。状態は `Staged` |
| 再起動 → 状態は `NotPresent`、`notepad.exe` もなくなる → 同じ `/add-capability` | **exit 0**（133 秒）。再起動は不要 |

追加の後のパッケージ（すべて Installed）：

```
Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~~10.0.26100.1
Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~en-US~10.0.26100.1
Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~10.0.26100.1   ← 自動で入った
Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~~10.0.26100.1
Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~en-US~10.0.26100.1
Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~wow64~ja-JP~10.0.26100.1   ← 自動で入った
```

- **`/Add-Capability` で ISO をソースにすると、OS に入っている言語（ja-JP）のサテライトも一緒に入る**（インプット §8 No.10 の答え。Server 2025 でも Windows 11 と同じ動き）。画面は「無題 - メモ帳」。
- **欠点：メモ帳の本体も ISO の版（26100.1）に戻る**（`notepad.exe` が 10.0.26100.32860 → 10.0.26100.1）。LCU を当て直すまで、メモ帳だけ古い版のままになる。さらに、削除のために再起動が 1 回必要になる。
- → **修復には T4（サテライトだけを追加）の方がよい**（本体は最新のまま、再起動もいらない）。T6 の方法は、新しく構築するときに FOD を ISO から入れる場合に意味がある（言語のサテライトが自動で付いてくる）。

### T7：推奨の構築順（2026-12-18 08:20〜08:40）

base から、次の順で行った（システム側の作業は SYSTEM のタスクで実行）。

| # | 作業 | 結果 |
|---|---|---|
| 1 | ISO をマウントし、`dism /online /add-package /packagepath:D:\\LanguagesAndOptionalFeatures\\Microsoft-Windows-Server-Language-Pack_x64_ja-jp.cab` | exit 0、407 秒 |
| 2 | `dism /online /add-capability` で `Language.Basic~~~ja-JP`、`Language.Fonts.Jpan~~~und-JPAN`（`/source:D:\\LanguagesAndOptionalFeatures /limitaccess`） | exit 0、88 秒と 78 秒 |
| 3 | `scripts/add-lang-satellites.ps1 -Source D:\\LanguagesAndOptionalFeatures -Apply` | **入れるものがなかった**（5 秒。下記） |
| 4 | `Set-WinSystemLocale ja-JP`、`Set-TimeZone 'Tokyo Standard Time'` → 再起動 | |
| 5 | 対話型セッションで `Set-WinUserLanguageList ja-JP`、`Set-WinUILanguageOverride ja-JP`、`Set-Culture ja-JP`、`Set-WinHomeLocation 122`、**`Copy-UserInternationalSettingsToSystem -WelcomeScreen $true -NewUser $true`** → 再起動 | |

**最も大事な発見：ISO のフォルダの中にある LP の cab を指定して入れると、導入済みの FOD の ja-JP サテライトが LP と一緒に自動で入る。**

- インストール時刻が、LP と 15 個のサテライト（メモ帳、ペイント、PowerShell ISE、メディアプレーヤー、ステップ記録ツール、Snipping Tool、VBScript、IE、SenseClient。amd64・wow64）で**同じ時刻**（08:29:03）だった。手順 3 のスクリプトは「足りないものは 0 個」と判定した。
- T3（再現）では、**LP の cab を 1 つだけ別のフォルダ（`C:\\work\\cabs`）にコピーしてから**入れたので、サテライトは入らなかった。
- **→ 本番の事象の原因は「LP の cab だけを取り出して適用した」ことで説明できる**（インプット §4-3 の仮説と一致）。DISM は、LP の cab と同じフォルダにあるサテライトを探して入れていると考えられる（DISM のこの動きについて、Microsoft のドキュメントの記載は見つけていない。**検証での事実**）。

| 確認 | 結果 |
|---|---|
| 管理者（wliadmin）のメモ帳 | 「無題 - メモ帳」（`evidence/T7-admin-notepad.png`） |
| ペイント | 「無題 - ペイント」、リボンも日本語（`evidence/T7-admin-paint.png`） |
| **新しく作ったユーザー（wlinew）の最初のサインイン** | **何も設定しなくても、OS もメモ帳も日本語**（`evidence/T7-newuser-notepad.png`）。設定のコピーが効いている |
| `get-intl` | 既定のシステム UI 言語は en-US のまま。ja-JP は「Partially localized language, MUI type」のまま。**すべての部品が入っていても「Partially」と表示される**ので、この表示は問題の目安にならない |
| キーボード | 0411（日本語）だけ（T3 では 0409 と 0411） |
| `Get-InstalledLanguage` | ja-JP：LpCab、BasicTyping。und-Jpan：Fonts |

### T8：サテライトの削除と切り戻し、当てる対象の洗い出し（2026-12-18 14:03〜14:52）

e2 の在庫切れで起動できなかったため、マシンタイプを **n2d-standard-2** に変えて実施した。ログは `evidence/logs/T8-*.txt`。

**1. サテライトの削除（T7 の状態。サテライトは LP と一緒に自動で入ったもの）**

| 操作 | 結果 |
|---|---|
| `dism /online /remove-package /packagename:Microsoft-Windows-Notepad-FoD-Package~31bf3856ad364e35~amd64~ja-JP~10.0.26100.1`（wow64 も） | **`0x800f0805`**（DISM failed. No operation was performed.）。状態は Installed のまま |
| `Remove-WindowsPackage -Online -PackageName ...` | `0x800f0805`「指定したパッケージは無効な Windows パッケージです。」 |
| `dism /online /remove-package /packagepath:<cab>` | `0x800f0805` |

**2. 親の FOD がないサテライトを入れる（WMIC。WMIC の FOD は NotPresent）**

| 操作 | 結果 |
|---|---|
| `dism /online /add-package /packagepath:...WMIC-FoD-Package~...~amd64~ja-JP~.cab` | **exit 0 で入った**。`Microsoft-Windows-WMIC-FoD-Package~...~ja-JP~10.0.26100.1` が Installed（112）。WMIC の機能は NotPresent のまま |
| その削除（名前指定、パス指定） | どちらも `0x800f0805`。**単独で `/Add-Package` したものも削除できない** |

→ DISM は親の有無を確かめずに入れる。そして入れたものは消せない。`add-lang-satellites.ps1` に親の確認を入れた。

**3. 親の機能ごと削除と、その切り戻し（メモ帳）**

| 操作 | 結果 |
|---|---|
| `dism /online /remove-capability /capabilityname:Microsoft.Windows.Notepad~~~~0.0.1.0` | exit 3010。本体、en-US、ja-JP のサテライトがすべて削除待ち（CurrentState 5） |
| 再起動 | 機能は NotPresent。`notepad.exe`、`ja-JP\notepad.exe.mui` とも消えた |
| ISO をマウントし `/add-capability ... /source:D:\LanguagesAndOptionalFeatures /limitaccess` | exit 0（73 秒）。ja-JP サテライトも一緒に入り日本語（`evidence/T8-rollback-readd-capability.png`）。`notepad.exe` は 10.0.26100.1 に戻った（T6 と同じ） |

**4. 当てる対象の洗い出し**

- `Get-WindowsPackage` と `dism /get-packages` は、どちらも 181 個しか出さない。Telnet、TFTP、SimpleTCP などの FOD は、CBS のレジストリ（`HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\Packages`、CurrentState 112 = Installed）にはあるが、一覧に出ない。
- ISO にある ja-JP サテライト 41 個について、レジストリで親の FOD と ja-JP の有無を調べた（`evidence/logs/T8-satellite-state-*.txt`）。
  - repro（本番と同じ状態）：**親が入っている 29 個のすべてで ja-JP がない**。残りの 12 個は親が入っていない。
  - T7 の状態：29 個のすべてに ja-JP が入っていた（Telnet は T8 で単独で入れたので、T7 で入ったかは不明）。→ T7 の方法（ISO のフォルダの中の LP）なら、ほぼすべてが自動で入る。
- 以前の一覧（15 個）と `lang-check.ps1` の 6c は `Get-WindowsPackage` を使っていたため、14 個を見落としていた。

**5. 29 個の適用（repro の状態）**

- 直した `add-lang-satellites.ps1 -Source C:\work\cabs41`（41 個を置いたフォルダ）の一覧：ADD 29、`skip: FoD not installed` 12。
- `-Apply`：29 個すべて exit 0、RebootPending False、303 秒。もう一度一覧を出すと ADD 0。
- メモ帳、ペイントとも日本語（`evidence/T8-29cabs-notepad.png`、`evidence/T8-29cabs-paint.png`）。
- 直した `lang-check.ps1` の 6c（レジストリを見る）は、VM を止めた後に直したので**まだ実行していない**。

### T9：最新の LCU の当て直し（2026-12-18 15:42〜16:10）

- 最新の LCU は KB5143580（2026-12-10、26100.34034、定例外）。VM（と本番）にすでに入っている。Microsoft Update Catalog から .msu を取得（`windows11.0-kb5143580-x64_bb20f6fca5282bdfa7e60318a930a73da82e53e8.msu` 2,079,552,296 バイト、チェックポイントの `windows11.0-kb5043080-x64_953449672073f8fb99badb4cc6d5d7849b9c83e8.msu` 533,761,740 バイト。SHA-1 はファイル名と一致）。GCS 経由で VM へ（74 秒）。
- 開始の状態：T8 の最後（repro＋29 個。サテライトはすべて 26100.1）。この状態をスナップショット **wli-win-t8** として取った。
- `dism /online /add-package /packagepath:<KB5143580 の msu> /norestart`：**exit 3010、907 秒**（n2d-standard-2）。「すでに入っている」で止まらない。
- 再起動の前：16 個の ja-JP サテライトと LP ja-JP で、26100.1 が削除待ち（5）、新しい版が入る待ち（96）。
- 再起動（約 2 分）の後（`evidence/logs/T9-2-after-reboot.txt`、`T9-cmp.txt`）：

| 項目 | 結果 |
|---|---|
| ja-JP サテライトが 26100.34029 になったもの（16 個） | Notepad／MSPaint／PowerShell-ISE／MediaPlayer／StepsRecorder／VBSCRIPT／WinOcr（各 amd64）、SnippingTool、SenseClient、ProjFS、Telnet、TFTP、EnterpriseClientSync（amd64・wow64） |
| 26100.1 のまま（en-US も 26100.1 なので一致）（12 個） | 上の各 wow64（Notepad、MSPaint、ISE、MediaPlayer、StepsRecorder、VBSCRIPT、WinOcr）、ServerCoreFonts の 5 個、SimpleTCP、SmbDirect のうち en-US が 26100.1 のもの |
| **一致しない（1 個）** | **InternetExplorer-Optional-Package~amd64：ja-JP 11.0.26100.1、en-US 11.0.26100.34029** |
| LP（ja-JP） | 26100.1 → **26100.34034** |
| ファイル | `ja-JP\notepad.exe.mui`、`ja-JP\mspaint.exe.mui` が 10.0.26100.1 → **10.0.26100.32860**（en-US と同じ） |
| 表示 | メモ帳、ペイントとも日本語（`evidence/T9-after-lcu-notepad.png`、`T9-after-lcu-paint.png`） |

- 補足：T8 までの記録で `notepad.exe` を 10.0.26100.1 としていたのは `FileVersion`（文字列）の値。実際の版（`FileVersionRaw`）は 10.0.26100.7309 だった（T9 から `FileVersionRaw` で記録）。

