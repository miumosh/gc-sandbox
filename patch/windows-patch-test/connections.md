# 各 VM への接続方法

- 作成日: 2026-12-16
- 全 VM とも外部 IP なし。**IAP（Identity-Aware Proxy）の TCP 転送**を経由して、CLI は **SSH**、画面は **RDP** で入る
- スクリプトは `scripts/` にある。ゾーンは VM 名から決める（`-h-` = 東京、`-d-` = 大阪。`scripts/lib.sh`）

## 1. 接続先

| VM 名 | 拠点 | 役割 | 内部 IP | ゾーン | SSH で入ったときのユーザー |
|---|---|---|---|---|---|
| `wsp-h-dc` | 本番 | DC・DNS | 10.50.1.10 | asia-northeast1-a | `wsp\wspadmin`（ドメイン） |
| `wsp-d-dc` | 災対 | DC・DNS | 10.50.11.10 | asia-northeast2-a | `wsp\wspadmin`（ドメイン） |
| `wsp-h-wsus` | 本番 | WSUS | 10.50.0.10 | asia-northeast1-a | `wsp-h-wsus\wspadmin`（ローカル） |
| `wsp-d-wsus` | 災対 | WSUS | 10.50.10.10 | asia-northeast2-a | `wsp-d-wsus\wspadmin`（ローカル） |
| `wsp-h-cli` | 本番 | クライアント | 10.50.1.20 | asia-northeast1-a | `wsp-h-cli\wspadmin`（ローカル） |
| `wsp-d-cli` | 災対 | クライアント | 10.50.11.20 | asia-northeast2-a | `wsp-d-cli\wspadmin`（ローカル） |

- SSH のユーザーは 2026-12-16 に `whoami` で確認した。DC はローカルユーザーを持たないので、最初の DC の昇格でドメインに移った `WSP\wspadmin` になる。メンバーサーバはドメインに参加してもローカルの `wspadmin` のまま。

| 項目 | 値 |
|---|---|
| プロジェクト | `miumosh-sb-test01` |
| ドメイン | `corp.wsp.test`（NetBIOS: `WSP`） |
| SSH の認証 | インスタンスメタデータの `ssh-keys` に登録した公開鍵（Terraform）。起動スクリプト（`terraform/startup.ps1`）が `C:\ProgramData\ssh\administrators_authorized_keys` に書く |
| OS Login | 無効（gmail アカウントは組織のドメイン制限で使えない） |
| ファイアウォール | `wsp-allow-iap-ssh-rdp`：35.235.240.0/20（IAP）→ tcp:22、3389 |

## 2. 前提

| 項目 | 内容 |
|---|---|
| gcloud | `miumosh-sb-test01` にログイン済みで、IAP トンネルを使う権限がある（プロジェクトのオーナーなら可） |
| 秘密鍵 | `/tmp/claude-1000/s/154421275479/scratchpad/wsp_ed25519`（検証専用、パスフレーズなし、リポジトリの外） |
| 公開鍵 | `/tmp/claude-1000/s/154421275479/scratchpad/wsp_ed25519.pub`（`terraform.tfvars` の `ssh_public_key_path`） |
| パスワード | `/tmp/claude-1000/s/154421275479/scratchpad/wsp-secrets.env`（`setup.sh` が作成）。`WSP_ADMIN_PW` = ドメインの Administrator、`WSP_DSRM_PW` = DSRM（ディレクトリサービス復元モード） |

> ⚠️ 鍵とパスワードは Claude Code のセッション用の一時ディレクトリにあるので、再起動などで消えることがある。続けて使うなら `~/.ssh/` などに移し、環境変数 `WSP_SSH_KEY`・`WSP_SECRETS` と `terraform.tfvars` のパスを書き換える。
> - 鍵が消えた場合：新しい鍵を作って `terraform apply` すると、メタデータの公開鍵が差し替わる。VM に反映されるのは次の起動時（起動スクリプトが書き直す）。
> - パスワードが消えた場合：ドメインの Administrator のパスワードは戻せない。SSH（鍵）で DC に入り、`net user Administrator <新しいパスワード> /domain` で設定し直す。

## 3. SSH（CLI）

Windows 側のシェルは **cmd.exe**。PowerShell を使うときは `powershell` を付ける。

```bash
cd patch/windows-patch-test/scripts

./ssh.sh wsp-h-cli                                   # 対話ログイン（cmd.exe）
./ssh.sh wsp-h-cli powershell                        # 対話ログイン（PowerShell）
./ssh.sh wsp-h-cli whoami                            # コマンドを 1 つ実行
./ssh.sh wsp-h-wsus "powershell -NoProfile -Command \"Get-WsusComputer -All\""   # | などを含むときは全体を "" で囲む
./scp.sh wsp-h-cli ./local.ps1 C:/wsp/               # ファイルを送る（scp.sh <VM> <ローカル> <リモート>）
```

`ssh.sh` を使わずに直接つなぐ場合：

```bash
ssh -i /tmp/claude-1000/s/154421275479/scratchpad/wsp_ed25519 -o IdentitiesOnly=yes \
  -o ProxyCommand='gcloud compute start-iap-tunnel %h 22 --listen-on-stdin --zone=asia-northeast1-a' \
  wspadmin@wsp-h-cli
```

### SSH の注意

| 内容 | 理由と対処 |
|---|---|
| **AD を変更する操作（サイト、OU、GPO、ユーザー）は、SSH のままでは「Access is denied」になる** | 鍵認証は S4U ログオンで、トークンにドメインのグループ（Domain Admins など）が入らない（RESULTS.md の T1）。ドメインの Administrator の資格情報で実行する：`scripts/ps/run-as-admin.ps1`（`Invoke-Command -ComputerName localhost -Credential`）、または RDP で入る |
| ネットワーク上のほかのサーバのファイル共有などに、SSH のセッションから入れない | 同じ理由（S4U のトークンはほかのサーバへ資格情報を渡せない）。`-Credential` を明示する |
| `| < > &` が cmd.exe に解釈される | PowerShell のコマンド全体を `"..."` で囲み、1 つの引数として渡す（上の例） |
| IAP の警告（NumPy を入れると速くなる）が出る | 動作には影響しない。`ssh.sh`／`scp.sh` は `--verbosity=error` で抑えている |

## 4. RDP（画面）

**ドメインの Administrator（`WSP\Administrator`）で入る**のがいちばん簡単。6 台すべてに入れて、AD・GPO・WSUS の管理画面も使える。パスワードは `wsp-secrets.env` の `WSP_ADMIN_PW`。

```bash
cd patch/windows-patch-test/scripts

# パスワードを Windows のクリップボードにコピーしておく（WSL）
. /tmp/claude-1000/s/154421275479/scratchpad/wsp-secrets.env && printf '%s' "$WSP_ADMIN_PW" | clip.exe

# トンネルを張ってリモートデスクトップを起動する（ユーザー名は入力済み。終わったら Ctrl+C）
WSP_USER='WSP\Administrator' ./rdp.sh wsp-h-wsus
WSP_USER='WSP\Administrator' ./rdp.sh wsp-d-dc --port 23389     # 2 台目を同時に開くときはポートを変える
```

- `rdp.sh` は、IAP トンネル（localhost:13389 → VM:3389）を張り、`mstsc.exe` を起動する。トンネルだけ張るときは `--no-mstsc` を付けて、RDP クライアントで `localhost:13389` に接続する。
- 手動でトンネルを張る場合：`gcloud compute start-iap-tunnel wsp-h-wsus 3389 --local-host-port=localhost:13389 --zone=asia-northeast1-a`

### ローカルユーザー（wspadmin）で入る場合

| 対象 | 方法 |
|---|---|
| メンバーサーバ（WSUS、クライアント） | `./rdp.sh <VM> --reset-password` でローカルの `wspadmin` のパスワードを作り直し、ユーザー名は **`.\wspadmin`** にする（`wspadmin` だけだとドメインの `WSP\wspadmin` と区別できない） |
| DC | ローカルユーザーがないので使わない。`--reset-password` はドメインの `WSP\wspadmin` のパスワードを変えることになる。`WSP\Administrator` を使う |

- `--reset-password` と `WSP_USER='WSP\Administrator'` を一緒に使わない（ドメインの Administrator のパスワードが変わり、`wsp-secrets.env` と合わなくなる）。
- RDP は、wsp-d-cli で IAP トンネルが張れることを確認済み（2026-12-16）。ログオンまでは未確認。入れなかった場合は下の表に追記する。

### ドメインのアカウントで入れないとき

| 症状・原因 | 確認と対処 |
|---|---|
| DC と同時に起動したメンバーサーバで、セキュアチャネルが切れたまま（2026-12-16 wsp-d-cli で発生） | `./ssh.sh <VM> "nltest /sc_query:corp.wsp.test"` が `1311 ERROR_NO_LOGON_SERVERS` なら、`./ssh.sh <VM> "nltest /sc_reset:corp.wsp.test"` を実行して `Status = 0` に戻す |
| ログオンはできるが画面が暗いまま（2026-12-16 wsp-d-cli で発生。初回ログオンで AppX の登録が途中で止まり、explorer.exe が 0xc0000409 で落ち続ける） | アプリケーションログにイベント ID 1000（explorer.exe）が出ているか確認する。ログオンしたまま、ユーザーのセッション内で `scripts/ps/fix-shell.ps1` を実行する（`schtasks /create /tn wsp-fix-shell /tr "powershell -ExecutionPolicy Bypass -File C:\wsp\fix-shell.ps1" /sc once /st 23:59 /ru WSP\Administrator /it` → `schtasks /run`）。RDP の画面では、Ctrl+Alt+End でタスクマネージャーを開いて同じスクリプトを実行してもよい |
| 自拠点の DC が止まっている | DC を先に起動する。東京の DC が止まっていても、大阪のクライアントは大阪の DC（wsp-d-dc）で認証できる |

## 5. VM の起動と停止

```bash
cd patch/windows-patch-test/terraform
export GOOGLE_OAUTH_ACCESS_TOKEN=$(gcloud auth print-access-token)
terraform apply -var vm_running=false   # 全台停止（約 12 円/時）
terraform apply                         # 全台起動（約 183 円/時）
```

- 起動後、SSH に入れるまで数分かかる（起動スクリプトが sshd を起動する）。
- DC が両方とも止まっているとドメインのログオンと名前解決ができないので、起動直後は DC が上がるのを待ってからほかの VM を使う。
