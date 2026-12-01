# CAS のルート CA 証明書を Linux（RHEL）に登録する手順

> 対象：`https://test.sample.com/` に HTTPS で接続する RHEL 7 / 8 / 9（Rocky Linux・AlmaLinux・CentOS Stream なども同じ）
> 関連：[`client.md`](client.md) §4（全体の考え方）、[`client-root-cert-import-win.md`](client-root-cert-import-win.md)（Windows 版）、[`knowledge.md`](knowledge.md) §9（ルート CA だけを配ればよい理由）
> 注意：この手順は RHEL の実機では試していない（今回の検証は Debian の VM で、`curl --cacert` で確認しただけ）。一般的な RHEL の仕様に基づいて書いている。

## 0. 要点

| 項目 | 内容 |
|---|---|
| 登録するもの | **ルート CA（`Sample Root CA`）の証明書 1 枚だけ**（PEM 形式）。下位 CA の証明書・サーバ証明書・秘密鍵は登録しない |
| 置く場所 | `/etc/pki/ca-trust/source/anchors/` |
| 反映のコマンド | `update-ca-trust extract` |
| 必要な権限 | root（`sudo`） |
| 必要なパッケージ | `ca-certificates`（RHEL には最初から入っている） |

仕組み：`anchors/` に置いた証明書と、OS が持つ公的なルート証明書を、`update-ca-trust` が 1 つにまとめる。まとめた結果は `/etc/pki/ca-trust/extracted/` に書き出され、OpenSSL・GnuTLS・NSS・Java がそれを読む。

## 1. 準備：証明書ファイルを用意する

gcloud が使える管理用の端末で実行する。

```bash
# CAS からルート CA の証明書を取り出す（PEM 形式）
gcloud privateca roots describe root-ca --pool=root-pool --location=asia-northeast1 \
  --format="value(pemCaCertificates)" > sample-root-ca.pem

# 中身を確認し、SHA-256 の指紋を控える
openssl x509 -in sample-root-ca.pem -noout -subject -enddate -fingerprint -sha256
#   subject=O = Sample, CN = Sample Root CA
#   notAfter=...（今回の設定では作成から 10 年）
#   sha256 Fingerprint=AA:BB:...   ← 控えておく
```

- ファイルは `-----BEGIN CERTIFICATE-----` で始まる PEM 形式のまま使う（RHEL は DER 形式でも読めるが、PEM にそろえておく）。
- 証明書は秘密ではないので、`scp` や構成管理ツールで配ってよい。ただし、すり替えを防ぐため、**配った先で指紋を照合する**（§4）。

## 2. CLI で登録する（1 台ずつ）

```bash
# 1. 証明書を置く（所有者 root、権限 644）
sudo install -m 644 -o root -g root sample-root-ca.pem \
  /etc/pki/ca-trust/source/anchors/sample-root-ca.pem

# 2. 信頼ストアを作り直す
sudo update-ca-trust extract
```

- RHEL 9 では `sudo update-ca-trust` だけでもよい（`extract` が既定）。RHEL 7 では、初回に `update-ca-trust enable` が必要な場合がある（古い RHEL 6 からの名残。今は既定で有効）。
- SELinux が有効でも、`install` で置けばラベルは正しく付く。`cp` で別の場所から持ってきた場合などに気になるなら、`sudo restorecon -v /etc/pki/ca-trust/source/anchors/sample-root-ca.pem` を実行する。
- **やってはいけないこと**：`/etc/pki/tls/certs/ca-bundle.crt`（または `/etc/pki/ca-trust/extracted/` の中）を直接編集すること。次に `update-ca-trust` が実行されたとき（`ca-certificates` パッケージの更新時など）に上書きされて消える。

### 別の方法：`trust anchor` コマンド

```bash
sudo trust anchor --store sample-root-ca.pem
```

- 証明書を `/etc/pki/ca-trust/source/` に保存し、そのまま信頼ストアにも反映する（`update-ca-trust` の実行は不要）。
- ファイル名を自分で決められないので、どれを入れたかを後で追いやすいのは §2 の方法。構成管理ツールで配るなら §2 の方法にそろえる。

## 3. 多数のサーバに配る（Ansible の例）

```yaml
- name: Trust Sample Root CA
  hosts: rhel_clients
  become: true
  tasks:
    - name: Put root CA certificate
      ansible.builtin.copy:
        src: files/sample-root-ca.pem
        dest: /etc/pki/ca-trust/source/anchors/sample-root-ca.pem
        owner: root
        group: root
        mode: "0644"
      notify: update-ca-trust

  handlers:
    - name: update-ca-trust
      ansible.builtin.command: update-ca-trust extract
```

- ファイルが変わったときだけ `update-ca-trust` を実行する（`notify` と `handlers`）。
- Ansible がない場合は、同じ 2 行（`install` と `update-ca-trust extract`）を、キックスタート（`%post`）やイメージ作成の手順に入れておく。GCE の VM なら、起動スクリプトやカスタム イメージに入れる。

## 4. 登録できたかを確認する

```bash
# 1. 信頼ストアに入っているか
trust list --filter=ca-anchors | grep -B2 -A3 'Sample Root CA'
#   pkcs11:id=...;type=cert
#       type: certificate
#       label: Sample Root CA
#       trust: anchor
#       category: authority

# 2. 指紋（SHA-256）を §1 で控えた値と照合する
openssl x509 -in /etc/pki/ca-trust/source/anchors/sample-root-ca.pem -noout -fingerprint -sha256

# 3. まとめた束に入ったか
grep -c 'BEGIN CERTIFICATE' /etc/pki/tls/certs/ca-bundle.crt   # 登録の前後で 1 増える

# 4. 実際に HTTPS でつながるか（--cacert を付けない）
curl -sS -o /dev/null -w '%{http_code}\n' https://test.sample.com/
#   200 なら OK。登録できていないと「SSL certificate problem: unable to get local issuer certificate」

# 5. 証明書の階層を見る
openssl s_client -connect test.sample.com:443 -servername test.sample.com </dev/null 2>/dev/null \
  | grep -E '^ *[0-9] s:|Verify return code'
#   0 s:...（サーバ証明書）
#   1 s:O = Sample, CN = Sample Sub CA Tokyo   ← 大阪に切り替え中は Osaka
#   2 s:O = Sample, CN = Sample Root CA
#   Verify return code: 0 (ok)
```

- 動いているアプリ（Web サーバ、Java のアプリなど）は、起動したときに証明書を読み込むことが多い。登録した後に**アプリを再起動**する。

## 5. 削除する

```bash
sudo rm /etc/pki/ca-trust/source/anchors/sample-root-ca.pem
sudo update-ca-trust extract
```

- `trust anchor --store` で入れた場合は、`sudo trust anchor --remove sample-root-ca.pem`（または `trust list` に出る `pkcs11:` の URI を指定）。

## 6. OS の信頼ストアを使わないアプリ

| アプリ | 対応 |
|---|---|
| curl / wget / OpenSSL / dnf / yum / Git / Python 標準の `ssl`・`urllib` | 不要 |
| Java（RHEL の `java-*-openjdk` パッケージ） | 不要。`update-ca-trust` が `/etc/pki/ca-trust/extracted/java/cacerts` も作り直し、JDK の `cacerts` はそこへのリンクになっている。**アプリの再起動は必要** |
| Java（ベンダーから配布された JDK を自分で置いたもの） | その JDK の `cacerts` に入れる：`keytool -importcert -cacerts -alias sample-root-ca -file sample-root-ca.pem -noprompt`（既定のパスワード `changeit`）。または `-Djavax.net.ssl.trustStore=/etc/pki/ca-trust/extracted/java/cacerts` で OS 側を使わせる |
| Python（pip で入れた `requests`） | certifi の証明書の束を使う。`export REQUESTS_CA_BUNDLE=/etc/pki/tls/certs/ca-bundle.crt` を設定する（RHEL のパッケージ版 `python3-requests` は OS の束を使うので不要） |
| Node.js | `export NODE_EXTRA_CA_CERTS=/etc/pki/ca-trust/source/anchors/sample-root-ca.pem` を設定する |
| Firefox（RHEL のデスクトップ） | ポリシー（`/etc/firefox/policies/policies.json`）の `Certificates` → `Install` で PEM ファイルを指定する |
| コンテナ | ホストの設定は引き継がれない。イメージの中で同じ手順を行う（UBI / RHEL 系は §2、Debian 系は §7） |

- systemd のサービスに環境変数を渡すなら、`systemctl edit <サービス名>` で `[Service]` に `Environment=REQUESTS_CA_BUNDLE=...` を書く。

## 7. 参考：ほかのディストリビューション

| ディストリビューション | 置く場所 | 反映のコマンド |
|---|---|---|
| RHEL / Rocky / Alma / Fedora / Amazon Linux | `/etc/pki/ca-trust/source/anchors/*.pem` | `update-ca-trust extract` |
| Debian / Ubuntu（今回の検証用クライアント VM） | `/usr/local/share/ca-certificates/*.crt`（**拡張子は `.crt` が必須**） | `update-ca-certificates` |
| SUSE（SLES / openSUSE） | `/etc/pki/trust/anchors/*.pem` | `update-ca-certificates` |

今回の検証では、クライアント VM（Debian 12）の信頼ストアには入れていない。`/tmp/root.pem` に置き、`curl --cacert /tmp/root.pem` で確認した。

## 8. うまくいかないとき

| 症状 | 考えられる原因と対処 |
|---|---|
| `curl: (60) SSL certificate problem: unable to get local issuer certificate` | 登録できていない／`update-ca-trust` を実行していない → §4 の 1 で確認する |
| curl は通るが、アプリが通らない | アプリが独自の証明書を使っている、または再起動していない → §6 |
| `trust list` に出るが、`ca-bundle.crt` に入らない | 証明書が CA 証明書ではない（サーバ証明書や下位 CA の証明書を置いた）／ファイルが壊れている → `openssl x509 -in <ファイル> -noout -text` で `CA:TRUE` と Subject を確認する |
| `curl: (51) ... no alternative certificate subject name matches` | IP アドレスや、証明書に入っていない名前で接続している → `https://test.sample.com/` で接続する（ルート CA の登録とは別の問題） |

## 9. 運用上の注意

- **ルート CA を作り直すと、証明書も変わる**。`terraform destroy` → `apply` で作り直した場合も同じ。新しい証明書を配り直す必要がある（今回の検証環境のルート CA は削除済み）。
- ルート CA を入れ替えるときは、**新旧両方を先に配り**（`anchors/` に 2 ファイル置いてよい）、全サーバに行き渡ってからサーバ証明書を切り替え、最後に古い方を外す（[`client.md`](client.md) §4.4）。
- 東京・大阪の下位 CA は、どちらも同じルート CA の下にある。**大阪に切り替えても、配る証明書は変わらない**。
