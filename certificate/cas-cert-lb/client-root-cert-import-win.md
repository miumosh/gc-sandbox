# CAS のルート CA 証明書を Windows に登録する手順

> 対象：`https://test.sample.com/` に HTTPS で接続する Windows 端末（Windows 10 / 11、Windows Server 2016 以降）
> 関連：[`client.md`](client.md) §4（全体の考え方）、[`client-root-cert-import-linux.md`](client-root-cert-import-linux.md)（RHEL 版）、[`knowledge.md`](knowledge.md) §9（ルート CA だけを配ればよい理由）
> 注意：この手順は Windows の実機では試していない（今回の検証は Debian の VM で、`curl --cacert` で確認しただけ）。一般的な Windows の仕様に基づいて書いている。

## 0. 要点

| 項目 | 内容 |
|---|---|
| 登録するもの | **ルート CA（`Sample Root CA`）の証明書 1 枚だけ**。下位 CA の証明書・サーバ証明書・秘密鍵は登録しない |
| 登録する場所 | **ローカル コンピューター** の **信頼されたルート証明機関**（`Cert:\LocalMachine\Root`） |
| 必要な権限 | 端末の管理者権限（グループ ポリシーで配る場合は、GPO を編集できる権限） |
| 方法の選び方 | 1〜数台 → §2（GUI）か §3（CLI）。ドメイン参加の端末が多い → §4（グループ ポリシー）。Intune 管理 → §5 |

「現在のユーザー」ではなく「ローカル コンピューター」に入れる理由：
- 端末のすべてのユーザーが使える。
- サービスとして動くアプリ（ログオンしているユーザーがいないプロセス）も使える。
- 「現在のユーザー」のルートに入れると、ユーザーごとに確認画面が出て、そのユーザーにしか効かない。

## 1. 準備：証明書ファイルを用意する

gcloud が使える管理用の端末（Linux / macOS / Cloud Shell など）で実行する。

```bash
# CAS からルート CA の証明書を取り出す（PEM 形式）
gcloud privateca roots describe root-ca --pool=root-pool --location=asia-northeast1 \
  --format="value(pemCaCertificates)" > sample-root-ca.pem

# 中身を確認し、SHA-256 の指紋を控える
openssl x509 -in sample-root-ca.pem -noout -subject -enddate -fingerprint -sha256
#   subject=O = Sample, CN = Sample Root CA
#   notAfter=...（今回の設定では作成から 10 年）
#   sha256 Fingerprint=AA:BB:...   ← 控えておく

# Windows 用に DER 形式（.cer）にする
openssl x509 -in sample-root-ca.pem -outform der -out sample-root-ca.cer
```

- PEM のまま拡張子を `.crt` にしても Windows は読み込める。ただし、DER の `.cer` の方がダブルクリックでも GPO でも確実に扱える。
- 証明書は秘密ではないので、ファイル共有などで端末に渡してよい。ただし、すり替えを防ぐため、**登録した後に指紋を照合する**（§6）。
- PowerShell だけで PEM を `.cer` に変換したい場合（openssl がない Windows の管理端末）：

  ```powershell
  # PowerShell 7 以降
  $c = [System.Security.Cryptography.X509Certificates.X509Certificate2]::CreateFromPem((Get-Content .\sample-root-ca.pem -Raw))
  [IO.File]::WriteAllBytes("$PWD\sample-root-ca.cer", $c.Export('Cert'))
  ```

## 2. GUI で登録する（1 台ずつ）

### 2.1 方法 A：証明書の管理コンソール（certlm.msc）から（推奨）

1. 管理者としてサインインし、`Win + R` →「`certlm.msc`」→ OK。
   - 「ローカル コンピューター証明書の管理」が開く。`certmgr.msc`（現在のユーザー）と間違えないこと。
2. 左側の「**信頼されたルート証明機関**」→「**証明書**」を右クリック →「**すべてのタスク**」→「**インポート**」。
3. 証明書のインポート ウィザード：
   1. 「保存場所」が「ローカル コンピューター」になっていることを確認 →「次へ」。
   2. 「ファイル名」で `sample-root-ca.cer` を選ぶ →「次へ」。
   3. 「証明書をすべて次のストアに配置する」→ 証明書ストアが「**信頼されたルート証明機関**」になっていることを確認 →「次へ」。
   4. 「完了」→「正しくインポートされました。」が出れば終わり。
4. 一覧に「Sample Root CA」が表示されることを確認する。

### 2.2 方法 B：ファイルをダブルクリックして

1. `sample-root-ca.cer` をダブルクリック →「全般」タブの「**証明書のインストール**」。
2. 「保存場所」で「**ローカル コンピューター**」を選ぶ →「次へ」（UAC の確認が出たら「はい」）。
   - 既定は「現在のユーザー」なので、**ここを必ず変える**。
3. 「証明書をすべて次のストアに配置する」→「参照」→「**信頼されたルート証明機関**」→ OK →「次へ」。
   - 「証明書の種類に基づいて、自動的に証明書ストアを選択する」を選ぶと、意図したストアに入らないことがあるので使わない。
4. 「完了」→「正しくインポートされました。」が出れば終わり。

## 3. CLI で登録する（1 台ずつ・スクリプト）

**管理者として**起動した PowerShell またはコマンド プロンプトで実行する。

### 3.1 PowerShell

```powershell
Import-Certificate -FilePath C:\work\sample-root-ca.cer -CertStoreLocation Cert:\LocalMachine\Root
```

### 3.2 certutil（コマンド プロンプトでも可）

```bat
certutil -addstore -f Root C:\work\sample-root-ca.cer
```

- `-f` は、すでに登録されている場合も上書きして成功扱いにする（スクリプトで何度実行してもよいように）。

### 3.3 複数台にまとめて実行する（PowerShell リモート）

```powershell
$targets = 'pc001','pc002'                 # 対象の端末
$bytes   = [IO.File]::ReadAllBytes('C:\work\sample-root-ca.cer')
Invoke-Command -ComputerName $targets -ScriptBlock {
    param($b)
    $p = Join-Path $env:TEMP 'sample-root-ca.cer'
    [IO.File]::WriteAllBytes($p, $b)
    Import-Certificate -FilePath $p -CertStoreLocation Cert:\LocalMachine\Root | Out-Null
    Remove-Item $p
} -ArgumentList (,$bytes)
```

- 台数が多いドメイン環境では、§4（グループ ポリシー）の方が、新しく参加した端末にも自動で入るので確実。

## 4. グループ ポリシーで登録する（Active Directory）

ドメインに参加している端末すべて（または特定の OU）に、自動で配る方法。

### 4.1 GPO を作って設定する

1. ドメイン管理用の端末で「**グループ ポリシーの管理**」（`gpmc.msc`）を開く。
2. 配りたい範囲の OU（例：`Computers\Clients`）を右クリック →「**このドメインに GPO を作成し、このコンテナーにリンクする**」→ 名前（例：`Trust - Sample Root CA`）→ OK。
   - 既存の GPO に入れてもよい。ただし、後で外すときのために、専用の GPO にしておくと管理しやすい。
3. 作った GPO を右クリック →「**編集**」。
4. 「グループ ポリシー管理エディター」で、次の場所を開く：

   ```
   コンピューターの構成
     └ ポリシー
         └ Windows の設定
             └ セキュリティの設定
                 └ 公開キーのポリシー
                     └ 信頼されたルート証明機関
   ```

5. 「信頼されたルート証明機関」を右クリック →「**インポート**」→ ウィザードで `sample-root-ca.cer` を選ぶ →「次へ」→ ストアが「信頼されたルート証明機関」であることを確認 →「完了」。
6. 右側に「Sample Root CA」が表示されれば設定完了。

設定値のまとめ：

| 項目 | 値 |
|---|---|
| 構成の種類 | **コンピューターの構成**（ユーザーの構成ではない） |
| 場所 | ポリシー → Windows の設定 → セキュリティの設定 → 公開キーのポリシー → 信頼されたルート証明機関 |
| インポートするファイル | `sample-root-ca.cer`（ルート CA の証明書だけ） |
| リンク先 | 証明書を入れたい端末のコンピューター アカウントがある OU（ユーザーの OU ではない） |

### 4.2 端末に反映する

- 何もしなくても、コンピューターのポリシーの定期更新（既定で 90 分 ±30 分）か、次の再起動で入る。
- すぐに入れたい場合は、端末で次を実行する：

  ```bat
  gpupdate /force
  ```

- 反映されたかの確認：

  ```bat
  gpresult /r /scope computer
  ```

  「適用されたグループ ポリシー オブジェクト」に `Trust - Sample Root CA` が出ていればよい。証明書そのものの確認は §6。

### 4.3 グループ ポリシーで配った証明書の特徴

- 端末側では、`certlm.msc` の「信頼されたルート証明機関」に表示される。ただし、実体はポリシー用のレジストリ（`HKLM\SOFTWARE\Policies\Microsoft\SystemCertificates\Root`）に入る。
- 端末の管理者が `certlm.msc` で消しても、次のポリシー更新でまた入る。
- **外すときは GPO 側で消す**（§7.2）。GPO のリンクを外す、または GPO から証明書を削除すると、端末からも消える。

## 5. Intune で登録する（参考）

1. Intune 管理センター →「**デバイス**」→「**構成**」→「作成」→「新しいポリシー」。
2. プラットフォーム「Windows 10 以降」、プロファイルの種類「**テンプレート**」→「**信頼済み証明書**」。
3. 証明書ファイルに `sample-root-ca.cer` を指定し、保存先ストアを「**コンピューター証明書ストア - ルート**」にする。
4. 割り当てで、対象のデバイス グループを指定する。

## 6. 登録できたかを確認する

```powershell
# 1. 証明書が入っているか（ローカル コンピューターのルート）
Get-ChildItem Cert:\LocalMachine\Root |
  Where-Object Subject -like '*CN=Sample Root CA*' |
  Format-List Subject, NotAfter, Thumbprint
```

```bat
:: 2. 指紋（SHA-256）を §1 で控えた値と照合する
::    出力の「Cert Hash(sha256)」を見る（Thumbprint は SHA-1 なので別の値）
certutil -dump C:\work\sample-root-ca.cer
```

```powershell
# 3. 実際に HTTPS でつながるか（Windows 標準の curl.exe は OS の信頼ストアを使う）
curl.exe -sS -o NUL -w "%{http_code}`n" https://test.sample.com/
#   200 なら OK。証明書のエラーなら「SEC_E_UNTRUSTED_ROOT」などが出る
```

- ブラウザ（Edge / Chrome）で `https://test.sample.com/` を開き、鍵マーク →「証明書」で、発行元の階層が `Sample Root CA` → `Sample Sub CA Tokyo`（大阪に切り替え中は `Sample Sub CA Osaka`）→ サーバ証明書 になっていることも確認できる。
- ブラウザを開いたままで登録した場合は、ブラウザを再起動してから確認する。

## 7. 削除する

### 7.1 手で入れた場合

```powershell
Get-ChildItem Cert:\LocalMachine\Root |
  Where-Object Subject -like '*CN=Sample Root CA*' | Remove-Item
```

```bat
:: または（<拇印> は §6 の Thumbprint）
certutil -delstore Root <拇印>
```

### 7.2 グループ ポリシーで入れた場合

- GPO の「信頼されたルート証明機関」から証明書を右クリック →「削除」。または、GPO のリンクを外す。
- 端末側は、次のポリシー更新（`gpupdate /force`）で消える。

## 8. OS の信頼ストアを使わないアプリ

OS に登録しただけでは信頼されないアプリがある。そのアプリを使う場合は、個別に対応する。

| アプリ | 対応 |
|---|---|
| Edge / Chrome / curl.exe / .NET / PowerShell（`Invoke-WebRequest`） | 不要（OS の信頼ストアを使う） |
| Firefox | ポリシー（`C:\Program Files\Mozilla Firefox\distribution\policies.json`、または GPO 用の Firefox 管理用テンプレート）で `"Certificates": {"ImportEnterpriseRoots": true}` にする。OS に登録したルート証明書を読み込むようになる |
| Java | JDK ごとの `cacerts` に入れる：`keytool -importcert -cacerts -alias sample-root-ca -file sample-root-ca.cer -noprompt`（既定のパスワードは `changeit`）。または、起動オプション `-Djavax.net.ssl.trustStoreType=Windows-ROOT` で OS の信頼ストアを使わせる |
| Python（requests） | 独自の証明書の束（certifi）を使う。環境変数 `REQUESTS_CA_BUNDLE` に PEM ファイルのパスを指定する。または `pip-system-certs` などで OS の信頼ストアを使わせる |
| Node.js | 環境変数 `NODE_EXTRA_CA_CERTS` に PEM ファイル（`sample-root-ca.pem`）のパスを指定する |
| Git for Windows | `git config --system http.sslBackend schannel` で OS の信頼ストアを使わせる |

## 9. うまくいかないとき

| 症状 | 考えられる原因と対処 |
|---|---|
| ブラウザで「この接続ではプライバシーが保護されません」（`NET::ERR_CERT_AUTHORITY_INVALID`） | ルート CA が登録されていない。または「現在のユーザー」に入れて、別のユーザーで使っている → §6 の 1 で `LocalMachine\Root` にあるか確認する |
| 登録したのに信頼されない | ブラウザやアプリを再起動していない／違う証明書を入れた（ルート CA を作り直した後の古い証明書など） → §6 の 2 で指紋を照合する |
| 名前が合わない（`NET::ERR_CERT_COMMON_NAME_INVALID`） | IP アドレスや、証明書に入っていない名前で接続している → `https://test.sample.com/` で接続する（ルート CA の登録とは別の問題） |
| GPO が効かない | GPO をユーザーの OU にリンクしている／「ユーザーの構成」に入れている → コンピューターの OU にリンクし、「コンピューターの構成」に入れる。`gpresult /r /scope computer` で確認する |
| `Import-Certificate` が「アクセスが拒否されました」 | 管理者として PowerShell を起動していない |

## 10. 運用上の注意

- **ルート CA を作り直すと、証明書も変わる**。`terraform destroy` → `apply` で作り直した場合も同じ。新しい証明書を配り直す必要がある（今回の検証環境のルート CA は削除済み）。
- ルート CA を入れ替えるときは、**新旧両方を先に配り**、全端末に行き渡ってからサーバ証明書を切り替え、最後に古い方を外す（[`client.md`](client.md) §4.4）。
- 東京・大阪の下位 CA は、どちらも同じルート CA の下にある。**大阪に切り替えても、配る証明書は変わらない**。
