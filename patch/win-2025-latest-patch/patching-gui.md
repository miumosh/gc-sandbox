# Windows Server 2025：カタログからの手動パッチ適用手順（GUI）

- 作成日: 2026-12-14
- 対象: Windows Server 2025 Datacenter（デスクトップエクスペリエンス）。検証環境では `wpt-win`
- 当てるもの（2026-12-14 時点の最新）:
  - OS の累積更新 **KB5143580**（OS ビルド 26100.34034、2026-12-10 の定例外リリース）
  - .NET Framework 3.5／4.8.1 の累積更新 **KB5137282**（2026-12-08）
- 根拠と検索方法: [docs/latest-patch-sources.md](docs/latest-patch-sources.md)。CLI での検証結果: [RESULTS.md](RESULTS.md)
- **GCE の Windows イメージは英語表示**。手順の画面名は「日本語（英語）」の形で書く。

## 所要時間の目安（検証環境 n2-custom-6-32768、pd-balanced 100GB での実測）

| 作業 | 時間 |
|---|---|
| ダウンロード（合計約 2.6GB） | 数十秒（Cloud NAT 経由で約 300MB/秒） |
| OS の累積更新の適用 | **方法 A（ダブルクリック）約 25 分**／方法 B（DISM）約 19 分 |
| 再起動（OS） | 方法 A の後 約 3 分／方法 B の後 約 2 分 |
| .NET の適用 | 約 1 分 |
| 再起動（.NET） | 約 30 秒 |
| **合計** | **方法 A で約 30 分、方法 B で約 23 分**（確認作業と、再起動の後の待ちは除く） |

- 適用中の画面は、進捗のバーが途中で長く止まって見えることがある（CPU 使用率は 20% 前後）。**止まって見えても中断しない**。
- vCPU やメモリを増やしても、大きくは速くならない（処理がほぼ 1 スレッドで、ディスクの I/O で時間が決まるため）。

---

## 0. 接続（検証環境だけ）

ローカル端末（WSL）で次を実行すると、パスワードの作成、IAP トンネル、リモートデスクトップの起動までまとめて行う。詳しくは [connection-rdp.md](connection-rdp.md)。

```bash
cd patch/win-2025-latest-patch/scripts
./rdp.sh --reset-password   # 表示されたパスワードはクリップボードにコピー済み。サインイン画面で貼り付ける
```

## 1. 適用前の確認

| # | 操作 | 確認すること（検証環境の値） |
|---|---|---|
| 1-1 | スタートを右クリック →「ファイル名を指定して実行（Run）」→ `winver` → OK | 「OS ビルド 26100.33650（OS Build 26100.33650）」 |
| 1-2 | スタート →「設定（Settings）」→「Windows Update」→「更新の履歴（Update history）」 | 品質更新プログラム（Quality updates）に KB5126646（2026-10）がある。※イメージに焼き込まれた更新は、ここに出ないことがある。そのときは 1-1 のビルド番号で判断する |
| 1-3 | エクスプローラー →「PC」 | C ドライブの空きが **15GB 以上**ある（検証では適用の前後で約 4GB 減った） |
| 1-4 | （本番）適用の前にバックアップやスナップショットを取る | 検証環境ではスナップショット `wpt-win-pre-patch` を取ってある |

## 2. カタログからダウンロードする

1. エクスプローラーで `C:\Patches\LCU` と `C:\Patches\NET` を作る。
   - **`C:\Patches\LCU` には、OS の累積更新の MSU 以外のファイルを置かない**（方法 B の DISM がフォルダ内の MSU をまとめて読むため）。
2. Microsoft Edge を開き、`https://www.catalog.update.microsoft.com/` を開く。
   - Edge を初めて起動すると、初期設定の画面が出る。「データなしで続行」などで閉じてよい。
3. 右上の検索欄に **`KB5143580`** と入れて「Search」。
   - **「Windows Server 2025」では検索しない**。カタログ上の名前は「Microsoft server operating system version 24H2」で、関係ない結果が 1,000 件以上出る。
   - KB 番号が分からないときは、`Cumulative Update for Microsoft server operating system version 24H2 for x64` で検索し、「Last Updated」の列で新しい順に並べ替える。ビルド番号（26100.xxxxx）が一番大きいものが最新。
4. 次のタイトルの行の「Download」を押す。
   - 「**2026-12 Cumulative Update for Microsoft server operating system version 24H2 for x64-based Systems (KB5143580) (26100.34034)**」
   - 「arm64」、「Windows 11」、「Dynamic Update」と書かれた行は選ばない。
5. 別のウィンドウが開き、リンクが **2 つ**出る。両方とも右クリック →「名前を付けてリンクを保存（Save link as）」で `C:\Patches\LCU` に保存する。
   - `windows11.0-kb5143580-x64_bb20f6fca5282bdfa7e60318a930a73da82e53e8.msu`（本体、約 1.9GB）
   - `windows11.0-kb5043080-x64_953449672073f8fb99badb4cc6d5d7849b9c83e8.msu`（チェックポイント累積更新、約 500MB）
   - ウィンドウが開かないときは、アドレスバーの右端に出るポップアップブロックのアイコンから、このサイトのポップアップを許可する。
6. 同じように **`KB5137282`** を検索し、「2026-12 Cumulative Update for .NET Framework 3.5 and 4.8.1 for Microsoft server operating system version 24H2 for **x64** (KB5137282)」をダウンロードして、`C:\Patches\NET` に保存する。
   - `windows11.0-kb5137282-x64-ndp481_bbcebf76a7279994641423104869a95bfff81be6.msu`（約 93MB）

## 3. ファイルの確認

1. 各 MSU を右クリック →「プロパティ（Properties）」→「デジタル署名（Digital Signatures）」タブで、署名者が「Microsoft Corporation」であることを確認する。署名を選んで「詳細（Details）」を押し、「このデジタル署名は問題ありません。（This digital signature is OK.）」と出ること。
2. （任意）ハッシュを確認する。スタートを右クリック →「ターミナル（管理者）（Terminal (Admin)）」で次を実行し、出た値が、ファイル名の `_` の後ろの 40 文字と一致することを確認する。
   ```powershell
   Get-ChildItem C:\Patches -Recurse -Filter *.msu | ForEach-Object { "{0}  {1}" -f (Get-FileHash $_.FullName -Algorithm SHA1).Hash.ToLower(), $_.Name }
   ```

## 4. OS の累積更新を当てる

方法 A か方法 B のどちらかで行う。**どちらも Microsoft の KB の記事に書かれている方法**。

### 方法 A：MSU をダブルクリック（Windows Update スタンドアロン インストーラー）

- **本体（KB5143580）だけをダブルクリックすればよい**。検証環境（ビルド 26100.33650 から）では、チェックポイント KB5043080 を当てなくても入った（T6）。
- チェックポイントが必要になるのは、適用先のビルドが 26100.1742（2024-09）より古いとき。その場合は、**先に KB5043080、次に KB5143580** の順にダブルクリックする（KB の記事の「1 つずつ順番に入れる方法」）。
- 必要か分からなければ、**先に KB5043080 をダブルクリックしてもよい**。既に中身が入っていれば「この更新プログラムはお使いのコンピューターには適用できません（The update is not applicable to your computer）」と出て終わり、何も変わらない（T9 でユーザーが確認。エラーコード 0x80240017）。

```bash
┌───────────────────────────────────────┬───────────────────────────────────────────────────┐
│               OS ビルド               │                     KB5043080                     │
├───────────────────────────────────────┼───────────────────────────────────────────────────┤
│ 26100.1742 以上（今回は 26100.33650）  │ 不要。本体（KB5143580）だけをダブルクリックする       │
├───────────────────────────────────────┼───────────────────────────────────────────────────┤
│ 26100.1742 より小さい                  │ 必要。KB5043080 → 再起動 → KB5143580 の順に当てる   │
└───────────────────────────────────────┴───────────────────────────────────────────────────┘
```


1. `C:\Patches\LCU\windows11.0-kb5143580-x64_...msu` をダブルクリックする。
2. 「Windows Update スタンドアロン インストーラー（Windows Update Standalone Installer）」が「このコンピューターの更新プログラムを検索しています（Searching for updates on this computer...）」と表示する。**ここで 10〜15 分ほど止まって見える**（検証では約 15 分）。閉じずに待つ。
3. 「次の Windows ソフトウェア更新プログラムをインストールしますか?（Do you want to install the following Windows software update?）Security Update for Windows (KB5143580)」と聞かれるので、「はい（Yes）」を押す。
4. 「更新プログラムのダウンロードとインストール（Download and Install Updates）」の画面で進捗が出る。**手順 1 から合計で約 25 分**かかる。
5. 「インストールの完了（Installation complete）」と出たら、「今すぐ再起動（Restart Now）」を押す。再起動は約 3 分。

### 方法 B：DISM でまとめて入れる（チェックポイントの順番を DISM が自動で決める）

1. スタートを右クリック →「ターミナル（管理者）（Terminal (Admin)）」を開く。
2. 次を実行する（**本体のファイルを指定する**。同じフォルダのチェックポイントは、DISM が自動で読む）。
   ```
   DISM /Online /Add-Package /PackagePath:C:\Patches\LCU\windows11.0-kb5143580-x64_bb20f6fca5282bdfa7e60318a930a73da82e53e8.msu
   ```
3. 進捗が 100% になり「The operation completed successfully.」（「操作は正常に完了しました。」）と出たら、再起動するかを聞かれるので「Y」で再起動する。**約 19 分**かかる。
   - 検証環境では、チェックポイント KB5043080 は「適用対象外」として飛ばされ、本体だけが入った（イメージに中身が既に含まれているため）。

### 再起動について

- 再起動のときに「更新プログラムを構成しています」と出る。検証環境では、再起動を押してから再びサインインできるまで約 2 分だった。
- **再起動した後は、2〜3 分待ってから次の作業に進む**。検証では、再起動の約 1.5 分後に始めた処理が「システムのシャットダウンが進行中です」で失敗した（Windows が再起動の後処理を続けていたため）。

## 5. .NET Framework の累積更新を当てる

- **OS の LCU の後に再起動せず、続けて .NET を当ててもよい**（T9 で確認）。その場合、OS の LCU の完了画面では「閉じる（Close）」を押し、.NET を当ててから 1 回だけ再起動する。
  - ただし、**再起動の途中で自動的にもう 1 回再起動が入る**（合計約 5.5 分）。失敗と勘違いして電源を切らない。

1. `C:\Patches\NET\windows11.0-kb5137282-x64-ndp481_...msu` をダブルクリックする → 「はい」。
   - DISM の場合は `DISM /Online /Add-Package /PackagePath:C:\Patches\NET\windows11.0-kb5137282-x64-ndp481_bbcebf76a7279994641423104869a95bfff81be6.msu`
2. **約 1 分**で終わる。再起動を求められるので再起動する（約 30 秒）。

## 6. 適用後の確認

| # | 操作 | 期待する結果 |
|---|---|---|
| 6-1 | `winver` | 「**OS ビルド 26100.34034（OS Build 26100.34034）**」 |
| 6-2 | 「設定（Settings）」→「Windows Update」→「更新の履歴（Update history）」 | 品質更新プログラムに「2026-12 Security Update (KB5143580) (26100.34034)」、その他の更新に「.NET Framework ... (KB5137282)」がある |
| 6-3 | 「コントロール パネル（Control Panel）」→「プログラム（Programs）」→「インストールされた更新プログラムを表示（View installed updates）」 | KB5143580、KB5137282 がある。**サービス スタック更新 KB5134634 も一緒に入っている**（LCU に含まれていて自動で入る） |
| 6-4 | `C:\Patches` | 不要なら削除する（約 2.6GB） |

## 7. 不足している KB の確認

Windows Update に「何が足りないか」を聞く（スキャンするだけで、インストールはしない）。

1. スタートを右クリック →「ターミナル（管理者）（Terminal (Admin)）」を開き、次を実行する。
   ```powershell
   $s = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
   $r = $s.Search("IsInstalled=0 and IsHidden=0")
   $r.Updates | ForEach-Object { $_.Title }
   ```
2. 検証環境での結果（OS と .NET を当てた後）：

| 出てきたもの | 意味 | 対応 |
|---|---|---|
| Update for Microsoft Defender Antivirus antimalware platform - KB4052623 | Defender のプラットフォーム | 必要ならカタログから取る（随時出る） |
| Windows Malicious Software Removal Tool x64 - v5.148 (KB890830) | 悪意のあるソフトウェアの削除ツール | 必要ならカタログから取る（毎月出る） |
| Update for Windows Security platform - KB5007651 | Windows セキュリティのプラットフォーム | 必要ならカタログから取る（随時出る） |

- OS の累積更新と .NET が出てこなければ、**月例の OS と .NET の更新は足りている**。
- 残る 3 つは、いずれもセキュリティ更新プログラムではない（分類は Definition Updates や Update Rollups）。「不足ゼロ」にしたいときは、カタログから exe を取って、管理者として実行する。
  - KB5007651 はダウンロード画面に exe が 2 つ出る。**x64 用は `securityhealthsetup_c79162c3cca8a3e4db2584fe08c9dfb6cab99845.exe`**（もう一方は ARM64 用。ファイル名では区別できない）
  - KB4052623 は `updateplatform.amd64fre_...exe` を使う（arm64、x86 は使わない）
  - KB890830 は `windows-kb890830-x64-v5.148_...exe`
- 「設定」→「Windows Update」→「更新プログラムのチェック」でも確認できる。ただし、**そのまま「ダウンロードしてインストール」を押すと、インターネットから入ってしまう**。閉域を想定した確認では、上の PowerShell の方法を使う。
- Microsoft Update（Windows 以外の Microsoft 製品）も含めると、**PowerShell 7 の更新（PowerShell LTS v7.6.11、KB5021051）も出る**。GCE の Windows イメージには PowerShell 7.4 が最初から入っているため。

## 8. 切り戻し（検証環境だけ）

ローカル端末で実行する。**パッチを当てたディスクは削除される**。

```bash
cd patch/win-2025-latest-patch/terraform
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform apply -replace=google_compute_disk.boot
```

- 約 3 分で、スナップショットを取った時点（ビルド 26100.33650）に戻る。RDP のパスワードも、スナップショットの時点のものに戻る（パスワードをスナップショットの後に作った場合は、手順 0-1 をやり直す）。
