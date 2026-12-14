# wpt-win への RDP 接続（IAP 経由・プライベート接続）

- 作成日: 2026-12-14
- VM には外部 IP がない。**IAP（Identity-Aware Proxy）の TCP 転送**で、ローカル端末の `localhost:13389` を VM の 3389 番につなぐ
- 外部 IP を付ける案は、検討したうえで見送った（2026-12-14）

```
 ローカル端末（WSL など）                  Google Cloud
 ┌──────────────────────────┐            ┌──────────────────────────────────┐
 │ mstsc → localhost:13389   │            │ IAP（35.235.240.0/20）            │
 │   ↓                       │  HTTPS     │   ↓ ファイアウォール              │
 │ gcloud start-iap-tunnel ──┼──────────→ │     wpt-allow-iap-ssh-rdp（22,3389）│
 └──────────────────────────┘            │   ↓                              │
                                          │ wpt-win 10.40.0.2:3389（外部 IP なし）│
                                          └──────────────────────────────────┘
```

## 1. いちばん簡単な方法（スクリプト）

### WSL / Linux から

```bash
cd patch/win-2025-latest-patch/scripts

./rdp.sh --reset-password   # 初回と、切り戻しの後：パスワードを作り直してから接続
./rdp.sh                    # 2 回目以降：そのまま接続
```

スクリプトが行うこと：

1. VM が起動しているか確認する（止まっていれば、メッセージを出して終了）
2. （`--reset-password` のとき）パスワードを作り直し、**画面に表示して、Windows のクリップボードにコピーする**
3. IAP トンネルを張る（`localhost:13389` → `wpt-win:3389`）
4. ユーザー名（`wptadmin`）を入れた `.rdp` ファイルを Windows の `%TEMP%` に作り、**リモートデスクトップ（mstsc.exe）を起動する**
5. サインイン画面でパスワードを貼り付ける（Ctrl+V）。証明書の警告は「はい（Yes）」で進めてよい（VM の自己署名証明書のため）
6. 作業が終わったら、スクリプトの端末で **Ctrl+C** を押す（トンネルが閉じる）

| オプション | 内容 |
|---|---|
| `--reset-password` | パスワードを作り直す（既存の `wptadmin` のパスワードを変える） |
| `--no-mstsc` | トンネルだけ張る。RDP クライアントは自分で起動して `localhost:13389` に接続する |
| `--port 23389` | ローカルのポートを変える（13389 が使用中のとき） |

環境変数 `WPT_VM`、`WPT_ZONE`、`WPT_USER` で、VM 名、ゾーン、ユーザー名を変えられる。

### Windows の PowerShell から（Windows に gcloud を入れている場合）

```powershell
cd patch\win-2025-latest-patch\scripts
.\rdp.ps1 -ResetPassword    # 初回と、切り戻しの後
.\rdp.ps1                   # 2 回目以降
```

- 実行ポリシーで止められたら `powershell -ExecutionPolicy Bypass -File .\rdp.ps1` で実行する。
- `rdp.ps1` は ASCII だけで書いてある（Windows PowerShell 5.1 は BOM なしの日本語を文字化けさせるため）。

## 2. 手で行う場合（スクリプトの中身）

```bash
# (1) パスワードを作る（初回と、切り戻しの後）
gcloud compute reset-windows-password wpt-win --user=wptadmin --zone=asia-northeast1-a

# (2) トンネルを張る（この端末は開いたままにする）
gcloud compute start-iap-tunnel wpt-win 3389 --local-host-port=localhost:13389 --zone=asia-northeast1-a

# (3) リモートデスクトップ接続（mstsc）で localhost:13389 に接続。ユーザー名 wptadmin（または .\wptadmin）
```

## 3. 前提

| 項目 | 内容 |
|---|---|
| gcloud | `miumosh-sb-test01` にログイン済み（プロジェクトのオーナーなら IAP トンネルの権限がある） |
| VM | 起動していること（`gcloud compute instances describe wpt-win --zone=asia-northeast1-a --format='value(status)'` が RUNNING） |
| ファイアウォール（GCP） | `wpt-allow-iap-ssh-rdp`：35.235.240.0/20 → tcp:22, 3389 |
| ファイアウォール（Windows） | RDP はイメージの初期設定で許可されている（変更不要） |
| WSL の場合 | `.wslconfig` で `localhostForwarding=True`（既定）。WSL 内で張ったトンネルに、Windows の mstsc から `localhost` でつながる |

## 4. 動作確認の結果（2026-12-14）

| 確認 | 結果 |
|---|---|
| `./rdp.sh --no-mstsc` でトンネルを張り、**Windows 側から** `localhost:13389` に RDP の接続要求を送る | RDP の応答（`03 00 00 13`）が返った。WSL → IAP → VM の経路で届いている |
| `reset-windows-password` と、実際のサインイン | ユーザーが `rdp.sh --reset-password` でサインインできた（VM 側で `query user` に wptadmin の RDP セッションが出た） |
| コピー＆ペースト | **最初の版のスクリプトでは効かなかった**。VM 側（`fDisableClip=0`、`rdpclip.exe` 動作中）とローカル側（クリップボードを止めるポリシーなし）に問題はなく、スクリプトが作る `.rdp` に `redirectclipboard:i:1` がなかった → スクリプトで明示するように修正した |

## 5. つながらないとき

| 症状 | 原因と対処 |
|---|---|
| 「VM wpt-win は TERMINATED です」 | VM が止まっている。`cd terraform && terraform apply`（`vm_running` を true に戻す）で起動する |
| 「ローカルの 13389 番は使用中」 | 前のトンネルが残っている。その端末で Ctrl+C するか、`--port 23389` を使う |
| トンネルで `4003: failed to connect to backend` | VM が起動中、または Windows がまだ立ち上がっていない。1〜2 分待つ（再起動の直後は 2〜3 分） |
| トンネルで `4033: not authorized` | IAP トンネルの権限（`roles/iap.tunnelResourceAccessor`）がない。gcloud のアカウントを確認する |
| サインインで「資格情報が機能しませんでした」 | パスワードが違う。**切り戻した後は、パスワードがスナップショットの時点に戻る**（スナップショットはパスワードを作る前に取ったので、`wptadmin` のパスワードは誰も知らない状態）→ `./rdp.sh --reset-password` |
| mstsc から `localhost` につながらない（WSL の場合） | WSL の localhost の転送が効いていない。Windows 側の gcloud で `rdp.ps1` を使うか、WSL で `--local-host-port=0.0.0.0:13389` にして `<WSL の IP>:13389` に接続する（WSL の IP は `hostname -I`） |
| コピー＆ペーストが効かない | (1) `.rdp` に `redirectclipboard:i:1` があるか（スクリプトは修正済み。**接続し直すと効く**。接続中には変えられない）。(2) それでも効かなければ、VM の中でタスクマネージャーから `rdpclip.exe` を終了し、「ファイル名を指定して実行（Run）」で `rdpclip` を起動し直す（クリップボードの中継が固まることがある） |
| 画面が遅い | IAP 経由なので、直接の接続より遅い。`pip install numpy`（gcloud が使う Python に入れる）で、トンネルの速度が上がることがある |

## 6. ファイルの受け渡し

- **RDP のドライブのリダイレクト**が使える。mstsc の「オプションの表示（Show Options）」→「ローカル リソース（Local Resources）」→「詳細（More...）」→ ドライブにチェックを入れると、VM のエクスプローラーで `\\tsclient\C` としてローカルのドライブが見える。**カタログからローカルにダウンロードした MSU を VM に持ち込むときにも使える**（ただし IAP 経由なので、2GB の転送には時間がかかる）。
- クリップボードのコピー＆ペーストも使える（テキスト、小さいファイル）。

## 7. 参考：SSH（CLI 作業用）

```bash
cd patch/win-2025-latest-patch/scripts
./ssh.sh                                   # 対話ログイン（cmd.exe）
./ssh.sh powershell -NoProfile -Command "Get-HotFix"
./scp.sh ./file wptadmin@wpt-win:C:/wpt/   # ファイルを送る
```

- 鍵は `/tmp/claude-1000/s/465289459682/scratchpad/wpt_ed25519`（Claude Code のセッション用の一時ディレクトリ。消えることがある）。消えた場合は、新しい鍵を作って `terraform.tfvars` の `ssh_public_key_path` を変え、`terraform apply` して VM を再起動する（起動スクリプトが鍵を登録し直す）。
- SSH の仕組み（GCE のエージェントが Windows Server 2025 の OpenSSH に対応していないため、起動スクリプトで設定している）は [RESULTS.md](RESULTS.md) の補足を参照。
