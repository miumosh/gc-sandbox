# Cloud Storage 経由でパッチ（KB）を GCE に持ち込む手順（CLI）

- 作成日: 2026-12-14
- 目的: ローカル端末でカタログからダウンロードした MSU を Cloud Storage（GCS）に置き、GCE の Windows VM の中の gcloud で取得する
- 検証: サンプルの軽いテキスト（`sample.txt`、52 バイト）で確認した
- バケットは、ユーザーの指示で **gcloud（CLI）で作成**した（Terraform の管理外。後片付けは §6）

```
 ローカル端末（WSL）                       Google Cloud（miumosh-sb-test01）
 ┌─────────────────────┐  gcloud storage cp  ┌───────────────────────────────────────┐
 │ カタログから MSU を  │ ──────────────────→ │ gs://miumosh-sb-test01-wpt-kb/kb/2026-12/ │
 │ ダウンロード         │                     │ （東京、UBLA、公開アクセス防止）          │
 └─────────────────────┘                     └────────────────┬──────────────────────┘
                                                              │ storage.googleapis.com
                                          （Cloud NAT、または限定公開の Google アクセス）
                                                              ↓
                                   ┌───────────────────────────────────────────┐
                                   │ wpt-win（Windows Server 2025）              │
                                   │  gcloud（イメージに最初から入っている）     │
                                   │  → 認証（§3）→ gcloud storage cp → C:\Patches │
                                   └───────────────────────────────────────────┘
```

## 1. バケットを作る（ローカル端末）

```bash
PROJECT=miumosh-sb-test01
BUCKET=gs://${PROJECT}-wpt-kb

gcloud storage buckets create $BUCKET \
  --project=$PROJECT \
  --location=asia-northeast1 \
  --default-storage-class=STANDARD \
  --uniform-bucket-level-access \
  --public-access-prevention \
  --soft-delete-duration=0

gcloud storage buckets update $BUCKET --update-labels=purpose=wpt-kb-transfer
gcloud storage buckets describe $BUCKET
```

| オプション | 理由 |
|---|---|
| `--location=asia-northeast1` | VM と同じ東京。同じリージョン内なら、VM へのダウンロードにネットワークの料金がかからない |
| `--uniform-bucket-level-access` | 組織ポリシー（`storage.uniformBucketLevelAccess`）で強制されている。オブジェクトごとの ACL は使わず、IAM だけで権限を管理する |
| `--public-access-prevention` | インターネットに公開されないようにする（匿名のアクセスは 403 になることを確認した） |
| `--soft-delete-duration=0` | 削除したオブジェクトを保持しない（MSU は数 GB あるので、削除した後の保管料を避ける）。本番では要件に合わせる |

## 2. ファイルを置く（ローカル端末）

```bash
# 確認用のサンプル
echo "wpt gcs transfer test" > sample.txt
gcloud storage cp sample.txt $BUCKET/kb/2026-12/sample.txt

# 本番の MSU の場合（例）
gcloud storage cp ./windows11.0-kb5143580-x64_*.msu ./windows11.0-kb5137282-x64-ndp481_*.msu $BUCKET/kb/2026-12/

# 置いたものの確認（サイズとハッシュ）
gcloud storage ls -l $BUCKET/**
gcloud storage objects describe $BUCKET/kb/2026-12/sample.txt --format="value(size,md5_hash)"
```

- 月ごとにフォルダ（`kb/2026-12/`）を分けておくと、どの月のパッチかが分かりやすい。
- `gcloud storage cp` は、大きなファイルを自動で分割して並列にアップロードする。転送後に、ハッシュも自動で照合する。

## 3. VM の中の gcloud を認証する

### 現状（認証する前）

| 確認 | 結果（2026-12-14） |
|---|---|
| `gcloud auth list` | 「No credentialed accounts.」（VM にサービスアカウントを付けていないため、認証情報がない） |
| `gcloud storage cp gs://.../sample.txt` | 「You do not currently have an active account selected.」で失敗 |
| 匿名で `https://storage.googleapis.com/<bucket>/<object>` を取得 | 403（公開アクセス防止が効いている） |

### 方法 A：ユーザーアカウントでログインする（今回の方法）

RDP でサインインし、**PowerShell** で次を実行する。

```powershell
gcloud auth login
```

1. VM の中で Edge が開き、Google のログイン画面が出る。権限を付与されたアカウント（検証では `miumosh-sb-test01` のオーナー）でログインし、「許可（Allow）」を押す。
2. PowerShell に「You are now logged in as [...]」と出れば完了。
3. 確認：
   ```powershell
   gcloud auth list
   gcloud config list   # project が miumosh-sb-test01 になっていること（メタデータから自動で設定済み）
   ```

ブラウザを使えない場合（SSH のみなど）：

```powershell
gcloud auth login --no-browser
```

- 表示されたコマンドを、**ブラウザと gcloud がある別の端末**で実行し、そこでログインする。出力された文字列を VM 側に貼り付ける。

**注意**

| 項目 | 内容 |
|---|---|
| 認証情報の保存場所 | `%APPDATA%\gcloud`（`C:\Users\wptadmin\AppData\Roaming\gcloud`）。**リフレッシュトークンが残る**ので、同じ Windows ユーザーでログインした人なら誰でも、そのアカウントの権限で GCP を操作できる |
| 権限の範囲 | ログインしたアカウントの権限がそのまま使える（オーナーなら、プロジェクトの全リソースを操作できる）。バケットの読み取りだけに絞れない |
| 使い終わったら | **`gcloud auth revoke --all`** でトークンを無効にして消す（§6） |
| 閉域の場合 | ログインには `accounts.google.com`（ブラウザ）と `oauth2.googleapis.com`（トークンの取得）が必要。限定公開の Google アクセスで届くのは `*.googleapis.com` だけなので、`--no-browser` で別の端末からログインする方法になる（**未検証**） |

### 方法 B：VM にサービスアカウントを付ける（本番向けの推奨）

人のログインもトークンの保存もなく、VM のメタデータサーバから一時的なトークンが自動で発行される。**本検証では実施していない**（コマンドの例だけ）。

```bash
# 1) 読み取り専用のサービスアカウントを作り、このバケットの読み取りだけを付与する
gcloud iam service-accounts create wpt-kb-reader --project=$PROJECT --display-name="wpt KB reader"
gcloud storage buckets add-iam-policy-binding $BUCKET \
  --member=serviceAccount:wpt-kb-reader@${PROJECT}.iam.gserviceaccount.com \
  --role=roles/storage.objectViewer

# 2) VM に付ける（VM の停止が必要。wpt-win は Terraform 管理なので、本来は compute.tf の service_account ブロックで行う）
gcloud compute instances stop wpt-win --zone=asia-northeast1-a
gcloud compute instances set-service-account wpt-win --zone=asia-northeast1-a \
  --service-account=wpt-kb-reader@${PROJECT}.iam.gserviceaccount.com \
  --scopes=https://www.googleapis.com/auth/devstorage.read_only
gcloud compute instances start wpt-win --zone=asia-northeast1-a
```

- VM の中では `gcloud auth login` は不要。gcloud は自動でサービスアカウントを使う。
- 権限は「このバケットの読み取りだけ」に絞れる。
- 閉域でも、限定公開の Google アクセスがあれば使える（メタデータサーバとトークンの発行は VPC の外に出ない）。

| 比較 | 方法 A（ユーザーでログイン） | 方法 B（サービスアカウント） |
|---|---|---|
| VM 側の操作 | 毎回（またはトークンが残る間）ログインが要る | 不要 |
| 権限 | ログインした人の権限すべて | バケットの読み取りだけ |
| サーバーに残るもの | リフレッシュトークン（revoke を忘れると残る） | なし |
| 閉域 | ログインのための経路に工夫が要る | 限定公開の Google アクセスがあれば使える |
| 準備 | なし | SA の作成、IAM の付与、VM への設定（停止が必要） |

## 4. VM で取得する（PowerShell）

```powershell
$B = 'gs://miumosh-sb-test01-wpt-kb'
New-Item -ItemType Directory -Force C:\Patches\2026-12 | Out-Null

gcloud storage ls -l "$B/kb/2026-12/"
gcloud storage cp "$B/kb/2026-12/*" C:\Patches\2026-12\

# 照合：GCS 上の MD5 と、ダウンロードしたファイルの MD5
gcloud storage objects describe "$B/kb/2026-12/sample.txt" --format="value(md5_hash)"
gcloud storage hash C:\Patches\2026-12\sample.txt --skip-crc32c
```

- MSU の場合は、ファイル名の末尾の SHA-1 でも照合できる（`Get-FileHash -Algorithm SHA1`）。
- 取得した後の適用は [patching-gui.md](patching-gui.md) の §3 以降と同じ。

## 5. 検証結果

| 確認 | 結果 |
|---|---|
| バケットの作成（§1） | 成功。`gs://miumosh-sb-test01-wpt-kb`、ASIA-NORTHEAST1、UBLA 有効、公開アクセス防止 enforced、ソフト削除 0 秒 |
| サンプルを置く（§2） | 成功。`kb/2026-12/sample.txt`（52 バイト、md5 `OIhpshgsM1E4/MJ3OQf60w==`） |
| 認証する前の取得（§3） | 失敗（想定どおり）。gcloud：アカウントなし。匿名：403 |
| 方法 A でログインした後の取得（§4） | （ユーザーのログインの後に記入） |

## 6. 後片付け

```powershell
# VM：トークンを無効にして消す
gcloud auth revoke --all
gcloud auth list    # 「No credentialed accounts.」に戻ること
Remove-Item C:\Patches\2026-12 -Recurse
```

```bash
# ローカル端末：バケットを中身ごと削除する（承認を得てから）
gcloud storage rm --recursive gs://miumosh-sb-test01-wpt-kb
```

## 7. 料金

| 項目 | 単価（東京） | 今回 |
|---|---|---|
| 保存（Standard） | 約 0.023 ドル/GB・月 | サンプルだけなら 0 円同然。MSU 2.6GB を 1 か月置くと約 0.06 ドル（約 9 円） |
| VM へのダウンロード | 同じリージョン内なら無料 | 0 円 |
| 操作（Class A/B） | 1 万回あたり数セント | 0 円同然 |
| ローカル端末からのアップロード | 無料（インターネットからの受信） | 0 円 |
