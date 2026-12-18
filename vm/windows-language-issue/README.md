# GCE Windows Server 2025：日本語化してもメモ帳が英語のままになる事象の再現と修復

閉域網の Windows Server 2025 Datacenter（GCE）で、OS は日本語なのに従来版メモ帳だけが英語（`Untitled - Notepad`）のままになる。この事象を GCE で再現し、**閉域でできる修復方法**を確かめる。

- 作成日: 2026-12-18
- 状態: **検証は完了（T0〜T7）。VM は停止中。後片付け（destroy）は承認待ち**
- インプット: [GCE_WindowsServer2025_日本語化_再現検証インプット.md](GCE_WindowsServer2025_日本語化_再現検証インプット.md)（以下「インプット」）
- 料金: [COST.md](COST.md)／経緯: [HISTORY.md](HISTORY.md)／結果（記録シート）: [RESULTS.md](RESULTS.md)／ナレッジ: [knowledge.md](knowledge.md)
- **修復手順書: [procedure.md](procedure.md)**／**構築手順への反映案: [build-order.md](build-order.md)**
- 画面の証跡: [evidence/](evidence/)（GCE のスクリーンショット）

## 結論

| 問い | 答え |
|---|---|
| 原因は何か | **メモ帳の ja-JP サテライトが入っていない**。言語パックの cab だけを ISO から取り出して適用すると入らない（T3）。ISO のフォルダの中の言語パックをそのまま指定すると、導入済みの FOD のサテライトが一緒に自動で入る（T7） |
| 閉域でどう直すか | **ISO からメモ帳の ja-JP サテライトの cab を 2 つ（amd64・wow64、計 約 42KB）取り出し、`DISM /Add-Package` で入れる。LCU の当て直し、再起動、サインインのし直しはいずれも不要だった**（T4） |
| 効かない方法 | 言語機能 FOD（Language.Basic、Fonts.Jpan）の追加（T5）。LCU の再適用（本番で確認済み）。LXP（Server 2025 の LOF ISO には含まれていない） |
| ほかの方法 | メモ帳を削除して ISO から入れ直すと、サテライトも一緒に入る（T6）。ただし再起動が要り、メモ帳の本体が ISO の版（26100.1）に戻る |
| ISO をマウントせずに取り出せるか | **閉域のサーバの上で、Windows の標準機能だけでは取り出せない**（`tar.exe` は UDF の ISO を読めない。T2-A）。インターネット側の端末で cab だけを取り出して持ち込む（Linux なら pycdlib。T2-B）。Windows の端末なら 7-Zip（未検証）か、端末のほうでマウントしてコピーする（T2-C） |
| 注意 | 表示言語の設定は、そのユーザーの対話型セッション（RDP の画面）の中で行う。SSH からでは反映されなかった（T3a） |
| ほかのアプリも直すには | 同じ ISO の ja-JP サテライトを **29 個**入れる（一覧は procedure.md §7）。`Get-WindowsPackage` に出ない FOD（Telnet、TFTP など）もあるので、`scripts/add-lang-satellites.ps1` で選ぶ（T8） |
| 切り戻し | **サテライトは削除できない**（`0x800f0805`。T8）。適用前のスナップショットで戻すか、表示言語を英語に戻す。親の FOD がないサテライトも exit 0 で入ってしまうので、入れる前に一覧で確かめる |


## 0. 依頼で決まっていること（2026-12-18）

| # | 依頼 | この検証での扱い |
|---|---|---|
| 1 | Google Cloud で検証する | `miumosh-sb-test01`、東京。Terraform で作り、終わったら destroy する |
| 2 | **KB を無理に当てなくてよい**。累積更新（LCU）でのバージョン追従は後で行う | LCU の当て直し（インプットのケース 1 の③）と、WSUS のケース 6 は**行わない**。代わりに、LCU を当てなくても直るか（インプットのケース 2）を本命にする。公開イメージの最新版が本番と同じ 26100.34034 かどうかは T0 で確かめる |
| 3 | **ISO はマウントせず、コマンドで必要なファイルを取り出したい**。または GUI の手順 | T2 で、取り出す方法を 3 つ比べる（§3）。GUI の手順も書く |

## 1. 全体像

```
 ローカル端末（インターネット側）
   ├ Microsoft の評価センターから LOF ISO をダウンロード（約 6.4GB）
   ├ （T2-B）ISO から必要な cab だけを取り出す
   └ gcloud storage cp ──────────────┐
                                     ▼
              gs://miumosh-sb-test01-wli-lof（東京。読み取りは VM の SA だけ）
                                     │ private.googleapis.com（199.36.153.8/30）
 ┌─ wli-subnet 10.60.0.0/24（wli-vpc）閉域 ─┼──────────────────────────┐
 │  wli-win  Windows Server 2025 Datacenter  ▼                         │
 │   e2-standard-4、ブート 120GB pd-balanced、外部 IP なし、NAT なし   │
 │   外向き：private.googleapis.com:443 と KMS（35.190.247.13:1688）だけ │
 └────────────────────────────────────────────────────────────────────┘
        ↑ IAP（35.235.240.0/20）から tcp:22（SSH。CLI 作業）、tcp:3389（RDP。画面の確認）

 スナップショット：wli-win-base（構築直後）、wli-win-repro（事象を再現した状態）
   ← 修復のケースごとに wli-win-repro へ戻す
```

## 2. 前提と判断

| # | 項目 | 判断 | 理由・根拠 |
|---|---|---|---|
| 1 | ISO | **Windows Server 2025 の「Languages and Optional Features」ISO**（評価センター）。`26100.1.240331-1435.ge_release_amd64fre_SERVER_LOF_PACKAGES_OEM.iso`、6,864,345,088 バイト、更新日 2024-05-20 | 評価センターの Windows Server 2025 のページに「Download this ISO」として載っている（`https://go.microsoft.com/fwlink/?linkid=2273506`）。リダイレクトの先とサイズは `curl -I` で確認した（2026-12-18）。**本番で使った ISO と同じものかは未確認**（インプット §8 No.2） |
| 2 | イメージ | `windows-server-2025-dc-v20261216`（公開イメージの最新） | KB を当てずに、本番（26100.34034）に近いビルドにするため。本番のベースイメージ（インプット §8 No.5）が分かれば、それに合わせる |
| 3 | マシンタイプ | `e2-standard-4`（4 vCPU／16GB） | 本番のマシンタイプは不明。言語の部品の追加は CPU とディスクで時間が決まるので、2 vCPU は避けた |
| 4 | ディスク | 120GB、pd-balanced | イメージは 50GB。ISO（6.4GB）、ISO から取り出したファイル（最大で同じくらい）、言語パックの分を見込む |
| 5 | 閉域の作り方 | NAT と外部 IP なし。外向きは **private.googleapis.com（199.36.153.8/30）の 443 と KMS の 1688 だけ**を許可し、ほかは拒否する。Cloud DNS の限定公開ゾーンで `*.googleapis.com` を private.googleapis.com に向ける | Windows Update や Microsoft のサーバに届かないことを、ファイアウォールで保証する。GCS（ISO の取得）と KMS（ライセンス認証。`../../patch/windows-patch-test` で確認済みの方法）だけは使えるようにする |
| 6 | ISO の持ち込み | GCS のバケットに置き、**VM に付けたサービスアカウント（バケットの読み取りだけ）**で、VM の中の gcloud から取得する | 人のログインが要らず、閉域でも使える（`../../patch/win-2025-latest-patch/gcs-transfer.md` の方法 B。そこでは未実施だった） |
| 7 | 接続 | CLI は IAP 経由の SSH（OS 標準の OpenSSH を起動スクリプトで起動する）。画面は RDP、または GCE のスクリーンショット | `../../patch/win-2025-latest-patch` と同じ。gmail アカウントは OS Login を使えない |
| 8 | **メモ帳の表示の確かめ方** | ①MUI ファイル（`System32\ja-JP\notepad.exe.mui`）があるか、②パッケージの状態、③**画面**：検証用ユーザーを自動ログオンにして、ログオン時にメモ帳を起動し、`instances.getScreenshot`（GCE の画面の取得）で画像を取る。最後に RDP でも目で確かめる | 合格の基準（インプット §6-2）が画面の表示だから。①②だけでは「表示が日本語」の証明にならない |
| 9 | LCU の当て直し | **しない**（依頼 #2） | サテライトは ISO の版（26100.1）のまま入る。OS（26100.34034）との版の違いで表示に問題が出ないかは、T4 で確かめる |
| 10 | 自動更新 | 止める（specialize のスクリプトで `NoAutoUpdate=1`） | 閉域なので届かないが、本番の設定と合わせる |

## 3. 検証項目

インプット §6 のケースとの対応も書く。**修復のケースは、すべて wli-win-repro（事象を再現した状態）から始める。**

| No | 内容（インプットのケース） | 確認すること | 合格の基準 |
|---|---|---|---|
| T0 | 構築して、そのままの状態を記録 | ビルド（UBR）、ライセンス認証、外に出られないこと（Windows Update に届かない）、GCS に届くこと、`scripts/lang-check.ps1` の結果 | 認証済み、外へは不可、GCS は可 |
| T1 | ISO を GCS から VM に取得 → **スナップショット wli-win-base** | 取得にかかった時間、ハッシュ（SHA-256）がローカルで取ったものと一致するか | 一致 |
| **T2** | **ISO をマウントしないで、必要なファイルを取り出す** | A：**Windows 標準の `tar.exe`**（libarchive）で ISO の中を一覧・取り出せるか。B：インターネット側の端末で、必要な cab だけを取り出して持ち込む（Linux の場合は Python の pycdlib。Windows の場合は 7-Zip）。C（比較）：`Mount-DiskImage` → コピー → `Dismount-DiskImage` を 1 つのスクリプトで行う | どの方法で、メモ帳のサテライト（amd64・wow64）、言語パック、`Language.*` の cab の**実物のファイル名**が取れるか |
| T3 | **事象の再現**（ケース 0）：言語パックの cab だけを `DISM /Add-Package` → 表示言語・地域・システムロケールを日本語にする → 再起動 → **スナップショット wli-win-repro** | OS は日本語、メモ帳は英語。lang-check の結果がインプット §4 と同じか（ja-JP の Notepad パッケージなし、`Language.*` が NotPresent） | 再現できる |
| **T4** | **本命の修復**（ケース 1＋2）：メモ帳の ja-JP サテライト（amd64・wow64）の cab だけを `DISM /Add-Package`。**LCU は当てない** | 再起動が要るか。メモ帳の表示。サテライトの版（26100.1）と OS の版の違いで問題が出ないか | **メモ帳が「無題 - メモ帳」「ファイル 編集 書式 表示 ヘルプ」** |
| T5 | 言語機能 FOD の追加（ケース 3）：`Language.Basic`／`Language.Fonts.Jpan` を `DISM /Add-Capability /Source:<取り出したフォルダ> /LimitAccess` | メモ帳のサテライトが自動で入るか。`get-intl` の表示（「部分的にローカライズ」が変わるか） | 記録のみ |
| T6 | メモ帳の入れ直し（ケース 4）：`Microsoft.Windows.Notepad` を削除 → `Add-Capability /Source /LimitAccess` で再追加 | ja-JP のサテライトも一緒に入るか（インプット §8 No.10） | 記録のみ |
| T7 | **推奨の構築順**（ケース 7）：wli-win-base から、言語パック → 言語機能 FOD → 入っている FOD のサテライト → 表示言語 → 設定のコピー（ようこそ画面と新しいユーザー） | 最初からメモ帳も含めてすべて日本語になるか。新しく作ったユーザーでも日本語か。**メモ帳以外に、サテライトが足りない FOD がないか**（lang-check の 6c） | すべて日本語 |
| T8 | 手順書を仕上げる | 確定した修復手順（CLI と GUI）、構築手順への反映案（インプットの成果物 5、6） | |
| T9 | 後片付け（**承認を得てから** `terraform destroy`。バケット、ISO、スナップショットも消える） | | |

やらないこと：インプットのケース 5（LXP。従来版メモ帳とは関係がないため、T7 で LXP の有無を記録するだけにする）、ケース 6（WSUS。依頼 #2）、ケース 8（イメージ化。任意だったため）。ケース 9（cab だけの持ち込み）は T2-B と T4 で確かめる。

### T2 の補足（マウントしないで取り出す方法）

| 方法 | どこで行うか | 長所 | 短所・確かめること |
|---|---|---|---|
| A：`tar.exe -xf <ISO> <ISO の中のパス>` | 閉域のサーバ | Windows に標準で入っている（`C:\Windows\System32\tar.exe`）。ほかのソフトが要らない | Microsoft の ISO は UDF 形式。**Windows の tar（libarchive）が UDF の ISO を読めるかは未確認**（T2 で確認） |
| B：インターネット側の端末で cab だけ取り出す | 持ち込む前の端末 | **持ち込むのが数 MB の cab だけ**になる（ISO 全体の 6.4GB を持ち込まなくてよい）。持ち込みの申請も軽くなる | 取り出すソフト（7-Zip、pycdlib など）が要る。T5、T6 のように ISO 全体（`/Source`）が必要な方法には使えない |
| C：`Mount-DiskImage` を含むスクリプト | 閉域のサーバ | 標準の機能だけ。UDF を確実に読める | マウントする（依頼では避けたい方法）。比較のために確かめる |
| GUI | — | 7-Zip の「展開」（B と同じ）。エクスプローラーで ISO をダブルクリックすると、マウントになる（C と同じ） | 手順は T8 で、画面に沿って書く |

## 4. 想定される失敗と切り分け

| 症状 | 切り分け |
|---|---|
| ライセンス認証されない | 外向きの 35.190.247.13:1688、限定公開の Google アクセスの設定（T0） |
| VM の中の gcloud で GCS に届かない | `Resolve-DnsName storage.googleapis.com` が 199.36.153.8〜11 になるか、443 の許可、SA のスコープ（`devstorage.read_only`）とバケットの IAM |
| `DISM /Add-Package` が 0x800f081e など | cab が OS の版（Server 2025、26100）と合っていない。言語パックの前にサテライトを入れようとした。CBS.log（`C:\Windows\Logs\CBS\CBS.log`）を確認する |
| `DISM /Add-Capability` が 0x800f081f（ソースが見つからない） | `/Source` が ISO の `LanguagesAndOptionalFeatures` フォルダ（メタデータの cab がある所）を指しているか |
| メモ帳が英語のまま | MUI ファイルの有無。ユーザーの表示言語（`Get-WinUILanguageOverride`）。サインアウトしてサインインし直したか |

## 5. 構築・切り戻しの手順

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # project_id と鍵のパスを設定
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform init && terraform apply

# ISO を GCS に置く（ローカル端末）
gcloud storage cp <ISO> gs://miumosh-sb-test01-wli-lof/iso/

# スナップショット：止めてから取り、起動する（取った後も snapshots に名前を残す。外すと消える）
terraform apply -var vm_running=false
terraform apply -var vm_running=false -var 'snapshots=["base"]'
terraform apply -var 'snapshots=["base"]'

# 切り戻し：ブートディスクをスナップショットから作り直す（VM も作り直す）
terraform apply -var 'snapshots=["base","repro"]' -var restore_snapshot=repro
# 同じスナップショットへの 2 回目以降の切り戻し
terraform apply -var 'snapshots=["base","repro"]' -var restore_snapshot=repro -replace=google_compute_disk.boot
```

## 6. 接続

```bash
scripts/ssh.sh powershell -NoProfile -Command "Get-HotFix"     # SSH（IAP 経由）
gcloud compute reset-windows-password wli-win --user=wliadmin --zone=asia-northeast1-a
gcloud compute start-iap-tunnel wli-win 3389 --local-host-port=localhost:13389 --zone=asia-northeast1-a
```
