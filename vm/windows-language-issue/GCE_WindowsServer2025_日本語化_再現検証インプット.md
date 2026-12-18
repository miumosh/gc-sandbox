# GCE Windows Server 2025 Datacenter 日本語化（メモ帳が英語のまま）再現・修復検証 インプット資料

> この資料は、別の AI に検証計画・検証手順書・確定手順書を作成させるためのインプットである。
> 人名・IP アドレス・ホスト名・アカウント名は意図的に記載していない。必要な箇所は `<...>` のプレースホルダで示す。

---

## 0. この資料を受け取った AI への指示

### 0-1. 役割

Windows Server と Google Cloud（GCE）の構築・運用に詳しいエンジニアとして、以下の作業を行う。

1. 本番相当の環境で起きている事象を、検証環境（GCE）で **再現する手順** を作る。
2. 修復方法の候補を **検証ケース** として整理し、それぞれの手順・確認方法・判定基準を作る。
3. 検証結果をもとに、**確定した修復手順** と **今後の構築手順（漏れを防ぐ順番）** をまとめられる形式を用意する。

### 0-2. 守ること

- **閉域網が前提**。インターネットへの接続を前提とした手順（設定アプリの「言語の追加」、`Install-Language` による Windows Update からのダウンロードなど）は、修復手順として採用しない。比較用の検証として扱うのは可。
- 事実と推測を分けて書く。Microsoft の公式ドキュメントで裏付けが取れないものは「未確認」と明記する。
- パッケージ名・ファイル名は、ISO 内の実物で確認する前提で書く（名前を断定しない）。
- 各手順には、**実行コマンド・期待結果・失敗時の切り分け** をセットで書く。
- 検証 VM は作業前にスナップショット（またはマシンイメージ）を取り、ケースごとに戻せるようにする。

### 0-3. 期待する成果物

| No | 成果物 | 内容 |
|----|--------|------|
| 1 | 検証環境の構築手順 | GCE で閉域網を模した VM を用意する手順（gcloud コマンド付き） |
| 2 | 事象の再現手順 | 本番相当と同じ状態（メモ帳が英語）を作る手順と、再現できたかの判定方法 |
| 3 | 検証ケース一覧と手順 | セクション 6 のケースごとの手順・期待結果・判定基準 |
| 4 | 結果の記録シート | ケースごとに結果を書き込める表（Markdown） |
| 5 | 確定手順書のひな形 | 検証結果を入れれば、そのまま修復手順書になる形式 |
| 6 | 構築手順への反映案 | 新規構築時に同じ事象を起こさないための順番と確認項目 |

---

## 1. 背景

- Google Cloud 上の閉域システムで、Windows Server 2025 Datacenter のサーバを構築している。
- 構築時に日本語化を行い、OS（エクスプローラー・設定アプリなど）は日本語で表示されている。
- しかし **メモ帳だけが英語のまま**（タイトルが `Untitled - Notepad`、メニューが `File Edit Format View Help`）。
- 試験の項目に「標準アプリ（メモ帳など）が日本語で表示されること」があり、未達のため申し送りになっている。
- 当初は「Windows Update（WSUS）を実施すれば日本語になる」と考えられていたが、最新の累積更新（LCU）を単体で適用しても改善しなかった。
- パッチ配布は WSUS で行う構成（WSUS サーバは構築中、または構築予定）。

---

## 2. 環境情報

### 2-1. 本番相当環境（事象が出ている環境）

| 項目 | 内容 |
|------|------|
| クラウド | Google Cloud（Compute Engine） |
| OS | Microsoft Windows Server 2025 Datacenter |
| OS バージョン / ビルド | 10.0.26100 / 26100 |
| イメージのバージョン（dism） | 10.0.26100.34034 |
| ベースイメージ | GCE の公開 Windows Server 2025 Datacenter イメージ（英語版、en-US）と推定。**要確認** |
| ネットワーク | 閉域網（インターネットへの直接接続なし）。外部 IP・Cloud NAT の有無、Private Google Access の設定は **要確認** |
| 接続経路 | 踏み台を経由した RDP |
| パッチ配布 | WSUS（構築中／予定）。今回の LCU は単体の .msu で手動適用 |
| 日本語化の方法 | 「Languages and Optional Features」ISO から OS 言語パックの .cab のみを DISM で適用したと推定。**詳細手順は要確認** |
| 使用した ISO | Windows Server 2025 用 Languages and Optional Features ISO と推定。**ファイル名・入手元・バージョンは要確認** |

### 2-2. 検証環境（これから作る）

| 項目 | 方針 |
|------|------|
| プロジェクト | 検証用プロジェクト `<検証用プロジェクトID>` |
| リージョン / ゾーン | `<リージョン>` / `<ゾーン>`（本番相当と同じにする） |
| イメージ | 本番相当と同じイメージファミリー（`windows-2025` / Datacenter）。可能なら同じイメージバージョン |
| マシンタイプ | `<マシンタイプ>`（本番相当と同じか、それに近いもの） |
| ネットワーク | 閉域を模す：外部 IP なし、Cloud NAT なし、下り通信をファイアウォールで制限 |
| ISO の持ち込み | GCS バケットに ISO を置き、Private Google Access 経由で取得する。または ISO を入れた追加ディスクをアタッチする |
| LCU | 本番相当と同じ KB（26100.34034 に対応する .msu）を用意する |

> 注意（GCE 固有）：GCE の Windows は、ライセンス認証のために Google の KMS サーバへの到達性が必要。閉域を模すときに下り通信をすべて塞ぐと、認証エラーになることがある。本番相当環境でどう通しているかを確認し、検証環境も合わせる。

---

## 3. 事象

| 項目 | 内容 |
|------|------|
| 事象 | OS の表示言語は日本語だが、メモ帳が英語のまま |
| 画面 | タイトル `Untitled - Notepad`、メニュー `File / Edit / Format / View / Help`、ステータスバー `Ln 1, Col 1 / 100% / Windows (CRLF)` |
| メモ帳の種類 | 従来版（Win32）のメモ帳。ストアアプリ（MSIX）版ではない |
| 試したこと | 最新の LCU（26100.34034）を単体の .msu で適用 → 改善せず |
| OS 側の表示 | 設定アプリ・エクスプローラー・スタートなどは日本語 |

---

## 4. 現状の確認結果（2026-12-17 取得）

### 4-1. 取得に使ったスクリプト

```powershell
$out = "C:\work\lang-check_$(Get-Date -Format yyyyMMdd_HHmm).txt"
& {
  "===== 1. OS ====="
  Get-ComputerInfo | Select-Object OsName, OsVersion, OsBuildNumber | Format-List

  "===== 2. メモ帳の種類 ====="
  Get-WindowsCapability -Online -Name *Notepad* | Select-Object Name, State | Format-Table -AutoSize
  Get-AppxPackage -AllUsers *WindowsNotepad* | Select-Object Name, Version | Format-Table -AutoSize
  (Get-Command notepad.exe).Source

  "===== 3. ja-JP 関連パッケージ ====="
  Get-WindowsPackage -Online | Where-Object PackageName -match "ja-JP" |
    Select-Object PackageName, PackageState, InstallTime | Sort-Object InstallTime | Format-Table -AutoSize

  "===== 4. 言語状態 (get-intl) ====="
  dism /online /get-intl

  "===== 5. 言語機能 FOD ====="
  Get-WindowsCapability -Online | Where-Object Name -match "ja-JP|JPAN" |
    Select-Object Name, State | Format-Table -AutoSize

  "===== 6. メモ帳の言語パッケージ ====="
  Get-WindowsPackage -Online | Where-Object PackageName -match "Notepad" |
    Select-Object PackageName, PackageState | Format-Table -AutoSize

  "===== 7. LXP ====="
  Get-AppxPackage -AllUsers *LanguageExperiencePack* | Select-Object Name, Version | Format-Table -AutoSize
  Get-AppxProvisionedPackage -Online | Where-Object DisplayName -match "LanguageExperiencePack" |
    Select-Object DisplayName, Version | Format-Table -AutoSize

  "===== 8. ユーザーの言語設定 ====="
  "UI Override : $(Get-WinUILanguageOverride)"
  Get-WinUserLanguageList | Select-Object LanguageTag | Format-Table -AutoSize
  "SystemLocale: $(Get-WinSystemLocale)"
  "Culture     : $(Get-Culture)"
  "HomeLocation: $((Get-WinHomeLocation).GeoId)"

  "===== 9. 累積更新と適用時刻 ====="
  Get-WindowsPackage -Online | Where-Object PackageName -match "RollupFix" |
    Select-Object PackageName, PackageState, InstallTime | Format-Table -AutoSize
  Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 5 HotFixID, InstalledOn | Format-Table -AutoSize

  "===== 10. 言語の総合確認 ====="
  Get-InstalledLanguage | Format-Table -AutoSize
  Get-WinUserLanguageList
  Get-WinSystemLocale
  (Get-CimInstance Win32_OperatingSystem).MUILanguages
} *>&1 | Out-File -FilePath $out -Encoding utf8
"出力先: $out"
```

### 4-2. 結果

#### 1. OS

| 項目 | 値 |
|------|----|
| OsName | Microsoft Windows Server 2025 Datacenter |
| OsVersion | 10.0.26100 |
| OsBuildNumber | 26100 |

#### 2. メモ帳の種類

| 項目 | 値 |
|------|----|
| Capability | `Microsoft.Windows.Notepad~~~~0.0.1.0` = **Installed** |
| Appx（`*WindowsNotepad*`） | なし |
| 実体 | `C:\Windows\system32\notepad.exe` |
| 判定 | **従来版（Win32）のメモ帳。FOD として入っている** |

#### 3. ja-JP 関連パッケージ（抜粋）

| パッケージ | バージョン | 状態 |
|------------|-----------|------|
| Microsoft-Windows-Server-LanguagePack-Package ~amd64~ja-JP~ | 10.0.26100.1 | Superseded |
| 同上 | 10.0.26100.1742 | Staged |
| 同上 | **10.0.26100.34034** | **Installed** |
| Microsoft-Windows-Licenses-ServerDatacenter-Package ~ja-JP~ | 10.0.26100.32370 | Installed |
| Microsoft-Windows-Licenses-ServerTurbine-Package ~ja-JP~ | 10.0.26100.32370 | Installed |
| Microsoft-Windows-MediaPlayer-Package ~ja-JP~ | 10.0.26100.34029 | Installed |
| Microsoft-Windows-Networking-RemoteAccess-PowerShell-Base-Package ~ja-JP~ | 10.0.26100.1 / 32698 | Staged |

読み取り：

- OS 言語パック（ja-JP）は入っており、LCU によって 26100.34034 まで更新されている。
- ISO から入れた最初の版（26100.1）が、LCU によって最新版に置き換わっている。
- **ja-JP の一覧に Notepad のパッケージがない。**

#### 4. 言語状態（`dism /online /get-intl`）

| 項目 | 値 |
|------|----|
| DISM バージョン | 10.0.26100.5074 |
| イメージのバージョン | 10.0.26100.34034 |
| 既定のシステム UI 言語 | en-US（OS をインストールしたときの言語。変更不要と判断） |
| システムロケール | ja-JP |
| 既定のタイムゾーン | Tokyo Standard Time |
| キーボード | 0411（日本語キーボード 106/109） |
| インストール済みの言語 | en-US：完全にローカライズされた言語 |
|  | **ja-JP：部分的にローカライズされた言語、MUI、フォールバック言語 en-US** |

#### 5. 言語機能 FOD

| Capability | 状態 |
|------------|------|
| Language.Basic~~~ja-JP~0.0.1.0 | **NotPresent** |
| Language.Fonts.Jpan~~~und-JPAN~0.0.1.0 | **NotPresent** |
| Language.Handwriting~~~ja-JP~0.0.1.0 | NotPresent |
| Language.OCR~~~ja-JP~0.0.1.0 | NotPresent |
| Language.Speech~~~ja-JP~0.0.1.0 | NotPresent |
| Language.TextToSpeech~~~ja-JP~0.0.1.0 | NotPresent |

#### 6. メモ帳の言語パッケージ

| パッケージ | バージョン | 状態 |
|------------|-----------|------|
| Microsoft-Windows-Notepad-FoD-Package ~amd64~en-US~ | 10.0.26100.1742 | Staged |
|  | 10.0.26100.32370 / 33648 | Superseded |
|  | **10.0.26100.34029** | **Installed** |
| Microsoft-Windows-Notepad-FoD-Package ~amd64~~（言語なし） | 10.0.26100.1742 | Staged |
|  | 10.0.26100.32522 / 33648 | Superseded |
|  | **10.0.26100.34029** | **Installed** |
| Microsoft-Windows-Notepad-FoD-Package ~wow64~en-US~ | **10.0.26100.1** | **Installed** |
| Microsoft-Windows-Notepad-FoD-Package ~wow64~~（言語なし） | 10.0.26100.1742 | Staged |
|  | 10.0.26100.32522 / 33648 | Superseded |
|  | **10.0.26100.34029** | **Installed** |

読み取り：

- メモ帳の本体（言語なし）と en-US のパッケージはあるが、**ja-JP のパッケージ（amd64・wow64 とも）がない**。
- **これがメモ帳が英語のままになっている直接の原因と判断している**（検証で確定させたい点）。
- wow64 の en-US だけ 26100.1 のまま Installed になっている点は、今回の事象との関係は不明（参考情報）。

#### 7. LXP

| 項目 | 結果 |
|------|------|
| `Get-AppxPackage -AllUsers *LanguageExperiencePack*` | なし |
| `Get-AppxProvisionedPackage`（LanguageExperiencePack） | なし |

#### 8. ユーザーの言語設定（試験用ユーザー）

| 項目 | 値 |
|------|----|
| UI Override | ja |
| ユーザーの言語一覧 | ja（日本語、IME 0411、Spellchecking True、Handwriting True） |
| SystemLocale | ja-JP |
| Culture | ja-JP |
| HomeLocation | 122（日本） |

→ ユーザー側の設定は問題なしと判断。

#### 9. 累積更新（LCU）

| パッケージ | 状態 | InstallTime |
|------------|------|-------------|
| Package_for_RollupFix ~26100.1742.1.10 | Staged | 0001/01/01（ベースイメージ由来と推定） |
| Package_for_RollupFix ~26100.32522.1.11 | Superseded | 2026/03/06 |
| Package_for_RollupFix ~26100.33650.1.28 | Superseded | 2026/10/26 |
| Package_for_RollupFix ~26100.34034.1.1 | **Installed** | **2026/12/17** |

| HotFixID | InstalledOn |
|----------|-------------|
| KB5134634 | 2026/12/17 |
| KB5143580 | 2026/12/17 |
| KB5137282 | 2026/12/17 |
| KB5126645 | 2026/10/26 |

> どの KB が LCU（26100.34034）に当たるかは **要確認**。

#### 10. 言語の総合確認

| Language | Language Packs | Language Features |
|----------|----------------|-------------------|
| en-US | LpCab | BasicTyping, Handwriting, Speech, TextToSpeech, OCR |
| ja-JP | LpCab | **None** |

| 項目 | 値 |
|------|----|
| OS で利用できる UI 言語（MUILanguages） | en-US, ja-JP |

### 4-3. 現時点の結論（仮説）

| 区分 | 内容 |
|------|------|
| 確定している事実 | 従来版メモ帳の ja-JP サテライトパッケージが入っていない。言語機能 FOD（Basic など）も入っていない。LXP も入っていない。OS 言語パックとユーザー設定は日本語になっている |
| 原因の仮説 | 初期構築時に ISO から **OS 言語パックの .cab だけ** を適用し、導入済み FOD（メモ帳など）の ja-JP サテライトと言語機能 FOD を入れなかった。累積更新は導入済みのパッケージを更新するだけなので、足りない言語部品は入らない |
| 否定したい仮説 | 「WSUS 経由の Windows Update で解消する」→ 言語パック・FOD・LXP は WSUS では配布されないため、解消しないと考えている（検証で確認） |
| 修復案（仮） | ISO から ①メモ帳の ja-JP サテライト（amd64・wow64）②Language.Basic / Fonts.Jpan などを追加 → ③LCU を手動で当て直し → ④再起動・再ログオン |

---

## 5. 前提知識（用語）

| 用語 | 意味 |
|------|------|
| 言語パック（LP） | OS 全体の表示を各言語にするパッケージ。`Microsoft-Windows-Server-Language-Pack_x64_ja-jp.cab` |
| FOD（Features on Demand） | あとから追加できる OS の機能。メモ帳・ペイント・ワードパッド・PowerShell ISE・言語機能など |
| FOD サテライト | FOD ごとの言語別リソースパッケージ。メモ帳の日本語表示は `Microsoft-Windows-Notepad-FoD-Package~...~ja-JP~` に入っている |
| 言語機能 FOD | `Language.Basic`（入力・スペルチェック）、`Language.Fonts.Jpan`（日本語フォント）、OCR、手書き、音声など |
| LXP | Language Experience Pack。設定アプリやストアアプリ向けの翻訳（.appx） |
| LCU | 累積更新。導入済みのパッケージを最新版に更新する。足りない言語部品は追加しない |
| Languages and Optional Features ISO | 言語パック・FOD・サテライト・LXP がまとめて入った ISO。OS と同じリリース（Server 2025 用）を使う |

参考（Microsoft の公式ドキュメント）：

- 言語の概要：<https://learn.microsoft.com/windows-hardware/manufacture/desktop/languages-overview>
  - FOD にサテライトがある場合、ローカライズされた文字列は言語パックや FOD 本体ではなくサテライトに入っていることがある。手順どおりに入れないと、メモ帳・ワードパッド・ペイント・PowerShell ISE などがローカライズされない。
  - 言語パックを入れたら、LCU を再インストールする必要がある。LCU がすでに入っている場合、Windows Update は再配信しないため、手動で入れる。
  - Windows 11 以降では、ISO をリポジトリとして使って言語を追加すると、導入済みの FOD に合うサテライトも一緒に入る（Server 2025 で同じ動きになるかは **未確認**）。
- FOD と言語パック：<https://learn.microsoft.com/windows/deployment/update/fod-and-lang-packs>

---

## 6. 検証ケース（案）

各ケースは、**ケース 0 の状態（事象を再現した状態）のスナップショット** から開始する。

| ケース | 目的 | 内容 | 期待結果（仮説） |
|--------|------|------|------------------|
| 0 | 事象の再現 | 公開イメージから VM 作成 → ISO から OS 言語パック .cab のみ適用 → LCU 適用 → 表示言語を ja-JP に設定 → 再起動 | OS は日本語、メモ帳は英語。セクション 4 と同じ確認結果になる |
| 1 | 本命の修復 | メモ帳の ja-JP サテライト（amd64・wow64）を `add-package` → LCU 当て直し → 再起動 | メモ帳が日本語になる |
| 2 | LCU 当て直しの要否 | ケース 1 から LCU の当て直しを省略 | 日本語になるか、バージョン不整合などの問題が出るかを確認 |
| 3 | 言語機能の影響 | `Language.Basic` / `Fonts.Jpan` を `add-capability /source:<ISO>` で追加のみ | サテライトが自動で入るか（入ればメモ帳も日本語）。get-intl の表示が変わるか |
| 4 | メモ帳の入れ直し | `Microsoft.Windows.Notepad` を remove → `add-capability /source:<ISO>` で再追加 | ja-JP サテライトも一緒に入るか |
| 5 | LXP の影響 | LXP（.appx）のみ追加 | 従来版メモ帳は英語のまま（LXP では直らないことの確認） |
| 6 | WSUS / Windows Update の影響 | WSUS（用意できれば）または追加の .msu を適用 | メモ帳は英語のまま（WSUS では直らないことの確認） |
| 7 | 推奨構築順の確認 | 新しい VM で「LP → 言語機能 FOD → サテライト → LCU → 表示言語設定 → 設定のコピー」の順で実施 | 最初からすべて日本語になる。get-intl が「完全にローカライズ」になるかも確認 |
| 8 | イメージ化の影響（任意） | ケース 7 の VM を GCESysprep でイメージ化 → 新しい VM を作成 | 新しい VM・新しいユーザーでもメモ帳が日本語 |
| 9 | cab の個別持ち込み | ISO 全体ではなく、必要な .cab だけを持ち込んで `add-package` | ケース 1 と同じ結果になる（持ち込みを最小にできるかの確認） |

### 6-1. ケースごとに取得するもの

- セクション 4-1 のスクリプトの出力（実施前・実施後）
- メモ帳の画面のスクリーンショット（タイトル・メニュー・ステータスバー）
- 実行したコマンドと、その出力（成功／エラーコード）
- 適用した .cab / .msu のファイル名とハッシュ値（`Get-FileHash`）

### 6-2. 判定基準

| 判定 | 条件 |
|------|------|
| 合格 | メモ帳のタイトルが `無題 - メモ帳`、メニューが `ファイル 編集 書式 表示 ヘルプ` |
| 合格（補足） | `Microsoft-Windows-Notepad-FoD-Package ~amd64~ja-JP~` と `~wow64~ja-JP~` が Installed で、LCU と同じバージョン |
| 参考 | `Get-InstalledLanguage` の ja-JP に BasicTyping などが表示される。get-intl の ja-JP の種類 |

---

## 7. 修復手順の候補（ケース 1・3 の詳細）

```powershell
# ISO をマウント（例：D:）
Mount-DiskImage -ImagePath "C:\work\<LanguagesAndOptionalFeatures>.iso"
$src = "D:\LanguagesAndOptionalFeatures"   # ISO 内の実際のフォルダ名に合わせる

# ISO 内のファイルを確認
Get-ChildItem $src -Recurse -File | Where-Object { $_.Name -match "Notepad" -and $_.Name -match "ja-JP" } |
  Select-Object Name, FullName

# ケース 1：メモ帳の ja-JP サテライト（amd64・wow64）
Get-ChildItem $src -Recurse -Filter "Microsoft-Windows-Notepad-FoD-Package*ja-JP*.cab" |
  ForEach-Object { dism /online /add-package /packagepath:"$($_.FullName)" /norestart }

# ケース 3：言語機能 FOD
foreach ($c in "Language.Basic~~~ja-JP~0.0.1.0","Language.Fonts.Jpan~~~und-JPAN~0.0.1.0","Language.OCR~~~ja-JP~0.0.1.0") {
  dism /online /add-capability /capabilityname:$c /source:$src /limitaccess /norestart
}

# LCU の当て直し
dism /online /add-package /packagepath:"C:\work\<26100.34034 の LCU>.msu"

Restart-Computer
```

再起動後、試験用ユーザーでサインインし直し、セクション 4-1 のスクリプトとメモ帳の画面で確認する。

---

## 8. 未確認事項（検証の前に確認したい）

| No | 確認したいこと | 確認先・方法 |
|----|----------------|--------------|
| 1 | 初期構築時に実施した日本語化の手順（どの cab を、どのコマンドで、どの順番で入れたか） | 構築手順書・作業記録 |
| 2 | 使用した ISO のファイル名・入手元・バージョン（Server 2025 用か） | 構築記録・持ち込み記録 |
| 3 | ISO 内にメモ帳の ja-JP サテライト（amd64・wow64）が実在するか、正確なファイル名 | ISO をマウントして検索 |
| 4 | LCU（26100.34034）に対応する KB 番号と .msu ファイル | Microsoft Update カタログ・作業記録 |
| 5 | ベースイメージのイメージ名・バージョン | GCE のインスタンス情報（`gcloud compute disks describe` の sourceImage） |
| 6 | 閉域網の構成（外部 IP・Cloud NAT・Private Google Access・KMS への到達経路） | ネットワーク設計書 |
| 7 | ISO を閉域網へ持ち込む方法（GCS 経由・ディスク経由など）と申請手順 | 運用ルール |
| 8 | 試験で日本語化を確認する対象アプリの範囲（メモ帳のみか、ペイント・ワードパッド・PowerShell ISE なども含むか） | 試験仕様書 |
| 9 | 同じ手順で構築したほかのサーバの有無（同じ事象が出ている可能性） | 構築対象一覧 |
| 10 | Server 2025 で、ISO をソースに指定して言語機能を追加したときにサテライトも自動で入るか | ケース 3・4 で確認 |

---

## 9. 検証環境の作り方（参考）

```bash
# 変数
PROJECT=<検証用プロジェクトID>
ZONE=<ゾーン>
VM=<検証VM名>

# 閉域を模した VM（外部 IP なし）
gcloud compute instances create $VM \
  --project=$PROJECT --zone=$ZONE \
  --machine-type=<マシンタイプ> \
  --image-family=windows-2025 --image-project=windows-cloud \
  --subnet=<検証用サブネット> --no-address \
  --boot-disk-size=100GB

# ISO を GCS に置く（インターネット側の端末から）
gcloud storage cp <LanguagesAndOptionalFeatures>.iso gs://<検証用バケット>/

# ケースごとに戻せるようにスナップショットを取る
gcloud compute snapshots create <スナップショット名> \
  --project=$PROJECT --source-disk=$VM --source-disk-zone=$ZONE
```

- RDP は IAP トンネルなど、外部 IP なしで接続できる方法を使う。
- ISO の取得は、Private Google Access を有効にしたサブネットから `gcloud storage cp` などで行う。
- Windows のパスワードは `gcloud compute reset-windows-password` で発行する。

---

## 10. 補足

- **WSUS について**：言語パック・FOD・LXP は「更新プログラム」ではないため、WSUS では配布されない。インターネットにつながる端末で日本語の部品が自動で入るのは、設定アプリが Microsoft のサーバから直接取得しているためで、閉域網では同じ動きにならない。
- **社内のソース**：ISO の中身をファイル共有に置き、グループポリシー「オプション コンポーネントのインストールおよびコンポーネントの修復のための設定を指定する」で指定しておくと、あとで FOD を追加するときも社内から取得できる。
- **申し送りの修正**：「Windows Update（WSUS）の実施で解消する」という記載は、検証結果に合わせて「ISO から日本語の部品を追加し、LCU を当て直す」などに修正する。
