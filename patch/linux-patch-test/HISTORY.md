# 経緯

## 2026-12-13

- 検証依頼（docs/RHELパッケージ統一管理_検証依頼.md）を受領。第 1 段階は Yum サーバ（8.8）とクライアント（8.8、10.2）。
- 公開イメージを確認した。
  - RHEL 8.8 は `rhel-8-8-sap-ha`（rhel-sap-cloud、ライセンス `rhel-8-sap`）だけ。通常の `rhel-8` は 8.10。
  - RHEL 10.2 は `rhel-10-2-eus`（rhel-cloud、ライセンス `rhel-10-server` と `rhel-10-server-eus`）。非 EUS の `rhel-10` は最新マイナー。
  - → 顧客の RHEL10 repo 定義が EUS 名なのは、10.2 の EUS イメージを使っているためと推測（T0 で確認）。
- ローカルに Ansible がないため、内部設定はシェルスクリプトで行う方針にした。
- Terraform を作成し、`terraform plan` で 14 リソースの作成を確認（未 apply）。
- Cloud Billing Catalog API で料金を確認し、COST.md を作成（約 61 円/時）。
- ユーザー判断で前提を変更した。
  - RHEL 8 は 8.8（SAP 版）をやめ、通常の `rhel-cloud/rhel-8`（最新マイナー＝8.10 の想定）にする。
  - Yum サーバでは reposync による全体同期をせず、RHUI から都度手動でダウンロードする運用を想定する。
  - 10.2 が EUS であることはユーザー認知済み。
  - ディスクはデータディスクを分けず、システムディスクを 1000GB にする。停止中のディスク代を抑えるため pd-standard にした。
- `terraform plan` で 13 リソースの作成を確認（未 apply）。料金は稼働中 約 55 円/時、全台停止中 約 13 円/時（COST.md）。
- 20:00 `terraform apply` 完了（13 リソース）。T0（初期状態）を記録。RHEL 8 は 8.10 だった。
- T1〜T3：RHUI の認証は TLS クライアント証明書で、証明書は製品ごとに許可パスが決まっている。RHEL 8 の証明書では RHEL 9／10 は 403。→ 仮説 A は成り立たない。
- Yum サーバの初期設定：IAP の切断と Squid の ACL エラーで 2 回やり直して完了。
- T5：RHEL 8 の手動ダウンロード＋createrepo_c。`--resolve` の repo 単位の失敗と、Yum サーバにある依存が落ちる問題を見つけ、スクリプトを直した。
- T7：クライアント RHEL 8 をローカル repo だけで更新できた。modules.yaml がないと、新しいクライアントが既定でないストリームを選ぶことを確認した。
- ユーザーから「nginx はなぜ入れているのか」と質問があった。→ AppStream のモジュールの試験用パッケージで、公開は httpd。RESULTS に明記した。
- T9：Squid の許可／拒否を確認した。
- ユーザーの承認を得て T4 を実施。RHEL 10.2 の証明書・秘密鍵・GPG 鍵を `/etc/pki/rhui-rhel10/` などにリネームして置き、`rh10-rh-cloud.repo`（10.2 直書き、enabled=0）で RHEL 10 のパッケージを取れた（技術的には可能）。秘密鍵は scratchpad 経由で運び、手元の tar は削除した。
- ユーザーから「GPG 鍵と証明書の違い」「RHEL 10 の config の置き方」の質問があり、回答した（RESULTS の T4 と knowledge に反映予定）。
- T6：RHEL 10.2 のパッケージは release key 2（RSA）で署名されており RHEL 8 の rpm でも検証できた。release key 4（V6）は RHEL 8 の rpm では取り込めない。
- T8：クライアント 10.2 もローカル repo だけで更新できた。RHUI クライアントの 10.4→10.5 更新では repo ファイルは同じ中身で上書きされなかったが、証明書と秘密鍵は入れ替わった。
- T10：ディスクを 1000→1010GB にオンラインで拡張できた。Terraform の変数も 1010 に合わせた。
- ユーザーの依頼で yum-patch-settings.md（バージョン・配置・設定値）と disk_size.md（容量）を作成。容量の根拠として、codeready／debug／source と RHEL 10 の残りの repo のサイズを repoinfo で追加測定した。
- ユーザーの依頼で yum-patch-settings.md に repo ごとの有効／無効の表（Yum サーバ §4.1、クライアント §7.1〜7.3）を追加。Yum サーバに推奨値（x86_64 の baseos／appstream の rpms と google-compute-engine だけ有効）を適用し、`dnf repolist`・一時有効・ダウンロードスクリプトへの影響がないことを確認した。
- ユーザーの依頼で yum-patch-settings-modification.md（3 台のパッチ関連ファイルのデフォルト値と変更すべき値）を作成。
- ユーザーの依頼で connection.md（接続方法）を作成。SSH のポート転送を試したところ、転送先を localhost にすると ::1 になって httpd が 403 を返したので、10.30.0.10／127.0.0.1 を使うよう記載した。
- ユーザー提示の設定（DocumentRoot、/repo/RHEL8・RHEL10、google-cloud.repo への [local-repo] 追記）と実際の設定を比較。baseurl=/RHEL8 は repodata がなく失敗、/RHEL8/baseos なら gpgkey なしでも成功することを確認。
- ユーザーから「SELinux の設定がないと動かないか」の質問。Enforcing で /repo が default_t だと httpd は 403（AVC denied read）になることを確認。試験中に ausearch が標準入力待ちで止まり、約 6 分 /repo が default_t のままだった（元に戻したことを確認済み）。
- ユーザーの依頼で動作確認テスト（ダウンロードなし）を作って実施。scripts/check-yum.sh（29 件）、check-client.sh（18 件×2 台）がすべて PASS。RHEL 10 の C16 は rpm 4.19 が署名を 2 行表示するための誤判定で、テストを直した。結果は yum-patch-settings-check.md。
- ユーザーの依頼で check-yum.sh／check-client.sh に、テストごとの「何を・どうやって・なぜ」とコマンドの説明をコメントで追記。判定ロジックは変えず、長い行を変数に分けた。再実行して全件 PASS（Yum 29、クライアント 18×2）を確認し、テスト用ファイルを削除した。
- ユーザーの依頼で yum-patch-architecture.html を作成。各サーバで何を設定するか、その根拠を構成図（SVG）と表で説明する。内容は RESULTS.md などの検証結果と各まとめ資料に合わせた。外部ファイルは読み込まない。
- ユーザーの依頼で patch-verification-summary.html を作成。Yum サーバ／RHEL クライアント／WSUS／Windows クライアントの検証に必要なこと（疎通とメタデータ取得まで）をタブ別に構成図つきでまとめた。第 2 段階の準備事項（Windows VM、FW、KMS、Squid ACL 追加）も記載。

## 2026-12-14

- Yum サーバで RHUI の curl が `fopen: No such file or directory` で失敗した。証明書を相対パス（`ca.crt` など）で指定したため、ホームディレクトリにファイルがなかったのが原因。正しいパスは `/etc/pki/rhui/{ca.crt,product/content.crt,key.pem}` で、秘密鍵が root 専用なので `sudo` が必要。
- ユーザーの依頼で patch-settings-checks.md を作成。patch-verification-summary.html から、Yum サーバ・Yum クライアント・WSUS・Windows クライアントの確認項目を抜き出した。WSUS の同期（WS05）はコメントアウトしてメモとして残し、Windows の `gpupdate /force` は実行せず `gpresult` で確認するだけにした。
- ユーザーの依頼で patching.md（各 VM に最新パッチを当てる手順）を作成。Windows の手順は第 2 段階の計画で、構築時に確かめる。
- Excel 版（patch-settings-checks.xlsx、patching.xlsx）は scripts/gen-xlsx.py で md の表から作る（md を正とする）。

## 2026-12-15

- ユーザーの依頼で、Windows（WSUS／AD）の検証を別ディレクトリ `../windows-patch-test` に分けた。ディレクトリ名を `win-wsus-ad-and-lin-yum-rhel` から `linux-patch-test` に変更し、README・patch-settings-checks.md・patching.md（と Excel）・patch-verification-summary.html から WSUS と Windows クライアントの記述を削除した。上の 2026-12-14 の記録にある Windows の項目は、Windows 側に引き継いだ。
- Squid は Yum サーバ上で検証済みの部品なので残した（「第 2 段階の WSUS 用」の表現は「WSUS 用プロキシの候補」に直した）。Windows 側の環境は独立していて、Squid は使わない。
- 稼働中の環境（ptc-*）はそのまま。Terraform の state はローカルなので、ディレクトリ名の変更の影響はない（`terraform plan` で差分なしを確認した）。

## 2026-12-18

- モジュールのパッケージがクライアントでインストールできないという報告について、机上で原因を整理した。最有力は、Yum サーバでの `repoquery`／`dnf download` にサーバ自身のモジュールの絞り込みがかかり、クライアントが使うストリームのパッケージがダウンロードされないこと（modules.yaml は取り込み済み）。実機での確認はこれから。
- 停止中の 3 台を起動しようとしたところ、asia-northeast1-a で e2-medium／e2-standard-2 とも在庫切れで起動できなかった。ユーザーの了承（料金が少し上がってもよい）を得て、`gcloud compute instances set-machine-type` で 3 台とも **n2d-standard-2** に変更して起動した。ディスク・IP は変わらない。
- Terraform の `yum_machine_type`／`client_machine_type` の既定値も n2d-standard-2 に合わせた。`terraform plan` は ADC の認証切れ（invalid_grant）で未実行。
- ユーザーの依頼で default-repo-settings.md を作成。RHEL 8／10.2 の `/etc/yum.repos.d/` の既定の内容を、構築直後の T0 ログから切り出した。`rh-cloud.repo` は SHA-256 が RPM データベースの値と一致したので確定。今の実機との差分は `enabled=` の行だけ。RHEL 8 の RHUI の repo は aarch64・debug・source も含めて 27 個すべて enabled=1、RHEL 10.2 EUS は 12 個すべて enabled=1。
- ユーザーの依頼で middle-install-settings.md を作成。httpd、squid、cronie、rsyslog、datadog-agent、ds_agent、podman をクライアントに入れるための設定を、読み取りだけのコマンドで確かめた（インストール・ダウンロードはしていない）。RHUI にある 5 つは今の設定のまま、ダウンロードを足すだけで入る見込み。RHEL 8 の httpd／squid／podman はモジュール（2.4／4／container-tools:rhel8）で、Yum サーバのモジュール状態がクライアントの既定と同じため、絞り込みあり・なしで repoquery の結果は同じだった。rsyslog は RHEL 8／10 とも AppStream。datadog-agent は Datadog の repo（Yum サーバから 200 で届く）、ds_agent は Trend Micro から RPM を手で取る必要がある。クライアントから Squid 経由の Datadog は 403（ACL が MS Update だけを許可）。
- middle-install-settings.md に、別のシステムで実装するときに必要なもの（8 章：決めること・Yum サーバ・ネットワーク・クライアント・作業の順番・運用）と、インストールできなくなる要因（9 章）を追記した。

## 2026-12-19

- ユーザーから「GCE の RHEL 10 は EUS の repo が既定で有効なのはなぜか」と質問があった。ユーザーの了承を得て、EUS ではない `rhel-cloud/rhel-10` で VM（`ptc-rhel10-chk`、n2d-standard-2、外部 IP なし、ptc-svc-subnet）を一時的に作った。起動スクリプトの出力をシリアルコンソールで確かめた（T11）。結果は RHEL 10.3、`google-rhui-client-rhel10-10.4-1`、通常版（`dist`）の repo 15 個（すべて enabled=1）、`/etc/dnf/vars/releasever` なし。EUS の repo が有効だったのは、EUS 版のイメージを選んだためと確定した。default-repo-settings.md の 5 章に記録した。VM は確認後に削除した（作成 21:49 ごろ〜削除 21:52）。

## 2026-12-23

- ユーザーの依頼で、RHEL 10 の取得元を EUS 10.2 の RHUI から標準の RHUI に切り替える検証と、ライセンス規約の調査を行い、eus-to-rhui.md にまとめた（「よしなに進めてよい」との指示）。
- 停止中だった ptc-yum と ptc-cli-rhel102 を起動した（ptc-cli-rhel8 は使わないので停止のまま）。
- Terraform に一時 VM `ptc-rhel10-std`（`rhel-cloud/rhel-10`＝10.3、n2d-standard-2、svc サブネット、変数 `create_rhel10_std`）を追加して作成し、証明書・秘密鍵・CA・GPG 鍵を Yum サーバの `/etc/pki/rhui-rhel10-std/` などにコピーした後、削除した（作成から削除まで約 20 分）。作業端末の tar は削除した。
- 分かったこと：標準の証明書は `dist/rhel10/...`（15 パス、extensions を含む）だけ、EUS の証明書は `eus/rhel10/...`（12 パス）だけを取れる。GPG 鍵は同じ。標準の `/rhui/10/` は 10.3 で、10.2 のクライアントに配るとマイナーアップグレード（更新 210、新規 9）になる。クライアントの一覧の名前だけを取る方法では、10.3 で増えた依存（rpm-plugin-syslog、samba-*-libs）が足りず失敗した。一覧を全部 `--resolve --alldeps` で取るとテストトランザクションが通り、署名も 219 件すべて OK。標準の `/rhui/10.2/` は 10.3 の公開で更新が止まっていて、EUS より古い。
- 元の VM を削除した後もコピーした証明書は使えた。RHUI クライアントの RPM（証明書入り）は Google の公開 repo から認証なしで取れる。→ RHUI は技術的には使い方を制限しておらず、守るべき線は規約で決まる。
- 規約：Google の Service Specific Terms → Red Hat Cloud CSSA。2.1（Portal の中で自分のためだけ）、2.2（料金を払っていない Instance の維持に使うなら Red Hat に払う）を確認した。EUS の中身を EUS を払っていない VM に配るのは問題になる可能性が高く、標準への切り替えでこのリスクはなくなる。証明書を別の VM（RHEL 8）で使うことの可否は公開資料では決着しないので、Google Cloud サポートへの確認を勧め、質問の案を書いた。
- `scripts/rhel10-download.sh` を、`RHEL10_SRC=std|eus`、`RHEL10_BASE` で取得元と置き場所を選べるようにした（既定は EUS のまま）。
- ユーザーから「実際の運用はどうすべきか」と質問。標準の repo の redhat-release と kernel のビルド日を調べ、標準の 10.2 は 10.3 の公開（kernel は 2026-11-04 が最後）で修正が止まり、猶予がないことを確認した。クライアントのイメージ（EUS 版だけか、標準版を含むか）で方針を分け、eus-to-rhui.md の 6 章にまとめた。
- ユーザーの依頼で、参考資料に jpaztech の記事（Azure の EUS／非 EUS の切り替え手順）を加え、eus-to-rhui.md の 6-5 で今回の結果と比べた。食い違いはない（非 EUS にすると最新のマイナー版になる、EUS は版が分岐している、releasever を消す）。記事にはライセンスの記載がなく、非 EUS→EUS の手順を Google Cloud の標準版の VM でそのまま使うと、EUS の料金を払わずに EUS の中身を使うことになる点を注記した。
- ユーザーの依頼で、概要版 eus-to-rhui.summary.md（変更できるか、必要なこと、懸念点：規約・コスト・その他）を作成した。
- ユーザーの指示で ptc-yum と ptc-cli-rhel102 を停止した。3 台とも停止中（ディスク代だけかかる）。
- ユーザーの依頼で、default-repo-settings.md の 5 章に、標準版 RHEL 10（rhel-10）の既定の repo ファイル 3 つの中身を追記した。rh-cloud.repo は google-rhui-client-rhel10-10.4-1 を公開 repo からメモリ上に読み込んでファイルだけ取り出し（RPM 本体はディスクに書いていない）、sha256 が T11 の値と一致。google-cloud.repo と redhat.repo は T11 の sha256 が EUS 版と一致したので同じ中身。
- ユーザーの依頼で、eus-to-rhui.summary.md に「10.2 に固定して非 EUS で使う場合の期限」を追記した。Red Hat の公開情報で、標準のマイナー版は 6 か月（"RHEL Standard provides a 6-month lifecycle for each minor release."）、10.2 の GA は 2026-05-19、10.3 は 2026-11-10。非 EUS の 10.2 の修正は 2026-11 で終了済み（実機の kernel の最後のビルド 2026-11-04 と一致）。EUS の 10.2 は Google の EOS 2028-05、Red Hat の ELCP では GA から 6 年。
- ユーザーの依頼で、非 EUS 化の設定変更、概要の再整理、マイナー版の固定あり・なしの動き、`docs/yum-repo-metadata.md` の評価を `20261223/` にまとめ、タブと折りたたみの `summary.html` を作った（`gen-html.py` で md から生成）。
- `docs/yum-repo-metadata.md` の構成は未検証だったので、ローカルの Docker（AlmaLinux 8）で確かめた（RESULTS の T12）。親ディレクトリで `createrepo_c` を実行する構成ではモジュールのパッケージが dnf に拒否され、`--download-metadata` の構成では入る。資料の `baseurl` は、repo ID の先頭の `rhui-` が抜けている。GCP の VM は起動していない。
- ユーザーの依頼で、EUS と標準の両方を配る Yum サーバを作り、クライアントの固定と参照先の全組み合わせを実機で検証した（RESULTS の T13）。固定 10.2＋EUS は 32 件を受け取れ、固定 10.2＋標準は 0 件。T12 も RHUI で再確認した。
- 23:37 に 3 台を起動。`ptc-cli-rhel102` のスナップショット `ptc-cli-rhel102-pre-20261223` を取り、そこから一時 VM `ptc-cli-rhel102-up` を gcloud で作って（Terraform 管理外）10.3 への更新と再起動を試した。検証後に一時 VM を削除し、3 台を停止した。スナップショットは残している。
- 残った変更：`ptc-cli-rhel102` は EUS のパッチを当て（kernel 211.86.1）、`local-rhel10.repo` を `/rhel10/eus/$releasever/` に変えた。Yum サーバに `/repo/rhel10/`（2.1GB）、`/repo/RHEL8-meta/`（730MB）、`/repo/RHEL8-flat/`（25MB）、`/etc/yum.repos.d/rh10-multi.repo`（`enabled=0`）を足した。既存の repo は変えていない。
- ユーザーの依頼で、`20261223/` の資料と `summary.html` に図 4 つ（全体の構成、固定と参照先ごとの結果、修正が届く期間、リポジトリの構成）と、運用の注意点、検証環境の状態を追加した。図は `gen-figs.py` で作る。
