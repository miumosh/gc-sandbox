# 各サーバへの接続方法

- 作成日: 2026-12-13
- 全サーバとも外部 IP なし。**IAP（Identity-Aware Proxy）の TCP 転送経由の SSH** で入る

## 1. 接続先

| VM 名 | 役割 | OS | 内部 IP | ゾーン |
|---|---|---|---|---|
| `ptc-yum` | Yum／Squid サーバ | RHEL 8.10 | 10.30.0.10 | asia-northeast1-a |
| `ptc-cli-rhel8` | クライアント | RHEL 8.10 | 10.30.1.2 | asia-northeast1-a |
| `ptc-cli-rhel102` | クライアント | RHEL 10.2 | 10.30.1.3 | asia-northeast1-a |

| 項目 | 値 |
|---|---|
| プロジェクト | `miumosh-sb-test01` |
| ログインユーザー | `ptcadmin`（sudo 可。パスワードなし） |
| 認証 | インスタンスメタデータの `ssh-keys` に登録した公開鍵（Terraform で登録） |
| OS Login | 無効（`enable-oslogin=FALSE`）。gmail アカウントは組織のドメイン制限で OS Login を使えないため |
| プロジェクト共通の鍵 | ブロック（`block-project-ssh-keys=TRUE`） |
| ファイアウォール | `ptc-allow-iap-ssh`：35.235.240.0/20（IAP）→ tcp:22 だけ許可 |

## 2. 前提

| 項目 | 内容 |
|---|---|
| gcloud | `miumosh-sb-test01` にログイン済みで、IAP トンネルを使う権限がある（プロジェクトのオーナーなら可） |
| 秘密鍵 | `/tmp/claude-1000/s/882575249374/scratchpad/ptc_ed25519`（本検証専用、パスフレーズなし、リポジトリの外） |
| 公開鍵 | `/tmp/claude-1000/s/882575249374/scratchpad/ptc_ed25519.pub`（`terraform.tfvars` の `ssh_public_key_path`） |

> ⚠️ 鍵は Claude Code のセッション用の一時ディレクトリにある。再起動などで消えることがある。続けて使うなら `~/.ssh/` などに移し、`PTC_SSH_KEY` 環境変数（§3.1）と `terraform.tfvars` のパスを書き換える。鍵が消えた場合は、新しい鍵を作って `terraform apply` すれば、メタデータの公開鍵が差し替わる。

## 3. 接続方法

### 3.1 ヘルパースクリプト（推奨）

```bash
cd patch/linux-patch-test/scripts

./ssh.sh ptc-yum                          # 対話ログイン
./ssh.sh ptc-cli-rhel8 'sudo dnf repolist' # コマンドを 1 つ実行
./ssh.sh ptc-yum 'sudo bash -s' < some-script.sh   # ローカルのスクリプトを実行
```

- 中身は `ssh` ＋ `ProxyCommand="gcloud compute start-iap-tunnel %h 22 --listen-on-stdin ..."`。
- 鍵やゾーンを変えるときは環境変数で指定する：`PTC_SSH_KEY=~/.ssh/ptc_ed25519 PTC_ZONE=asia-northeast1-a ./ssh.sh ptc-yum`
- ホスト鍵の確認はしない設定（`StrictHostKeyChecking=no`、`UserKnownHostsFile=/dev/null`）。検証環境で VM を作り直すことが多いため。

### 3.2 ssh コマンドを直接使う

```bash
ssh -i /tmp/claude-1000/s/882575249374/scratchpad/ptc_ed25519 -o IdentitiesOnly=yes \
  -o ProxyCommand='gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=asia-northeast1-a' \
  ptcadmin@ptc-yum
```

`~/.ssh/config` に書く場合：

```
Host ptc-yum ptc-cli-rhel8 ptc-cli-rhel102
  User ptcadmin
  IdentityFile /tmp/claude-1000/s/882575249374/scratchpad/ptc_ed25519
  IdentitiesOnly yes
  ProxyCommand gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=asia-northeast1-a --verbosity=warning
```

→ `ssh ptc-yum` で入れる。

### 3.3 `gcloud compute ssh`（非推奨）

```bash
gcloud compute ssh ptc-yum --zone=asia-northeast1-a --tunnel-through-iap
```

- 入れるが、**gcloud が自分の鍵（`~/.ssh/google_compute_engine`）をインスタンスのメタデータに追加する**。メタデータは Terraform で管理しているので、次の `terraform plan` で差分が出る（apply すると追加した鍵は消える）。
- ユーザー名はローカルのユーザー名になる（`ptcadmin` ではない）。
- Claude Code のシェルからは使えない（`~/.ssh/google_compute_engine` にパスフレーズがあり、入力できないため）。

## 4. ファイルの受け渡し

IAP 経由の `scp` も同じ設定で使える。

```bash
# ローカル → VM
scp -i <秘密鍵> -o ProxyCommand='gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=asia-northeast1-a' \
  ./file ptcadmin@ptc-yum:/tmp/

# ヘルパーで済ませる場合（標準入出力で渡す）
./ssh.sh ptc-yum 'cat > /tmp/file' < ./file        # ローカル → VM
./ssh.sh ptc-yum 'sudo cat /etc/xxx' > ./xxx       # VM → ローカル
```

- **VM どうしでは SSH できない**。ファイアウォールで、クライアント → Yum サーバは tcp:80（httpd）と 3128（squid）しか許可していないため。VM 間でファイルを渡すときは、ローカルを経由する（RHEL 10 の証明書のコピーもこの方法で行った）。
- 長いスクリプトを `'sudo bash -s' < script.sh` で流すと、IAP の標準入力の転送が途中で切れることがあった。その場合は、先に `cat > /tmp/script.sh` で VM に置いてから `sudo bash /tmp/script.sh` で実行する。

## 5. サービスへのアクセス

| 用途 | 接続元 | URL／コマンド |
|---|---|---|
| ローカルリポジトリ（httpd） | クライアント（10.30.1.0/24） | `http://10.30.0.10/RHEL8/baseos/`、`http://10.30.0.10/RHEL10/baseos/` など |
| ローカルリポジトリ（httpd） | Yum サーバ自身 | `curl http://10.30.0.10/RHEL8/baseos/repodata/repomd.xml` |
| Squid（Microsoft Update 向けプロキシ） | クライアント（10.30.1.0/24） | `curl -x http://10.30.0.10:3128 http://download.windowsupdate.com/` |
| httpd をローカルのブラウザで見る | ローカル端末 | SSH のポート転送を使う（下記）。IAP で 80 番に直接つなぐことはできない（ファイアウォールで IAP から許可しているのは 22 番だけ） |

```bash
# ローカルの 8080 → ptc-yum の 80（転送先は localhost ではなく 10.30.0.10 か 127.0.0.1 にする）
./ssh.sh ptc-yum -N -L 8080:10.30.0.10:80
# → ブラウザで http://localhost:8080/RHEL8/
```

| 転送先（`-L 8080:<ここ>:80`） | 結果（2026-12-13 確認） |
|---|---|
| `localhost` | **403**。VM 上で `localhost` が IPv6 の `::1` になり、httpd の `Require ip 10.30.0.0/16 127.0.0.1` に当てはまらない |
| `127.0.0.1` | 200 |
| `10.30.0.10` | 200 |

## 6. つながらないとき

| 症状 | 原因と対処 |
|---|---|
| `4003: 'failed to connect to backend'` | VM の起動直後で sshd がまだ起動していない。少し待ってからやり直す（構築直後に RHEL 10.2 で発生した） |
| `4033: 'not authorized'` | gcloud のアカウントに IAP の権限がない。`gcloud config list` でアカウントとプロジェクトを確認する |
| `Permission denied (publickey)` | 鍵が違う、または鍵が消えた。§2 の注意を参照 |
| `kex_exchange_identification: Connection closed` | IAP のトンネルが確立できていない（上の 4003 と同時に出ることが多い） |
| VM が停止している | `gcloud compute instances start ptc-yum --zone=asia-northeast1-a` で起動する |
| `To increase the performance of the tunnel, consider installing NumPy` | 警告だけなので無視してよい |
