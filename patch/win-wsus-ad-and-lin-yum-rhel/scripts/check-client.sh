#!/usr/bin/env bash
# =============================================================================
# クライアント（RHEL 8／RHEL 10）の動作確認スクリプト
#
# ■ 目的
#   閉域のクライアントが「Yum サーバだけを参照して、パッチを当てられる」状態かを、
#   パッケージをダウンロードせずに確かめる。RHEL 8 と RHEL 10 の両方で同じスクリプトを使う
#   （OS のメジャー版を見て、repo 名や URL を切り替える）。
#
# ■ 実行方法（root で実行する。dnf clean／makecache に root が必要）
#   ./ssh.sh ptc-cli-rhel8 'cat > /tmp/check-client.sh' < check-client.sh
#   ./ssh.sh ptc-cli-rhel8 'sudo bash /tmp/check-client.sh </dev/null'
#   ※ C08 は、Yum サーバのテスト（check-yum.sh の Y11）で作るテスト用ファイルを使う。
#     先に check-yum.sh を実行しておく
#
# ■ 出力の形式（1 テスト 1 行）
#   ID|PASS または FAIL または INFO|詳細
#
# ■ テストの並び
#   C01 OS（情報のみ）       C02-C06 repo の設定      C07-C10 ネットワーク（疎通と閉域）
#   C11-C13 dnf の動作       C14-C16 GPG 鍵と署名     C17 RHEL 8：モジュール／RHEL 10：EUS
#   C18-C19 Squid
# =============================================================================

# ---- 設定値 -----------------------------------------------------------------
YUM=10.30.0.10   # Yum サーバの内部 IP

# ---- 判定の関数 ---------------------------------------------------------------
out(){ echo "$1|$2|$3"; }                                                    # 1 行出力
ok(){ [ "$2" = "$3" ] && out "$1" PASS "$4" || out "$1" FAIL "$4（期待: $3、実際: $2）"; }  # 実際の値と期待値を比べる

cd /

# ---- OS のメジャー版で値を切り替える ---------------------------------------------
# /etc/os-release の VERSION_ID（例: 8.10、10.2）から、. より前（メジャー版）を取り出す。
#   MAJ=8  → D=RHEL8（Yum サーバのディレクトリ）、L=local-rhel8（repo ファイル名と repo ID の先頭）
#   MAJ=10 → D=RHEL10、L=local-rhel10
. /etc/os-release
MAJ=${VERSION_ID%%.*}
D=RHEL$MAJ
L=local-rhel$MAJ

# =============================================================================
# C01 OS（情報のみ。判定しない）
# =============================================================================
# 何のサーバの結果かを残すため。releasever は RHEL 10.2 EUS では /etc/dnf/vars/releasever に
# 10.2 が書いてある。RHEL 8 ではファイルがない（$releasever は 8 になる）
out C01 INFO "OS: $(cat /etc/redhat-release)、releasever=$(cat /etc/dnf/vars/releasever 2>/dev/null || echo なし)"

# =============================================================================
# C02-C06 repo の設定
# =============================================================================

# C02 RHUI の repo（rh-cloud.repo）がすべて無効か
#   なぜ：閉域では RHUI に届かない。有効なものが残っていると、dnf.conf の
#         skip_if_unavailable=False のため、dnf の操作がすべてエラーで止まる
#   方法：ファイルの中で "enabled=1"（= の前後の空白も許す）で始まる行を数える。0 なら全部無効
ok C02 "$(grep -c '^enabled *= *1' /etc/yum.repos.d/rh-cloud.repo)" "0" "rh-cloud.repo（RHUI）の enabled=1 の数"

# C03 Google の repo（google-cloud.repo）がすべて無効か
#   なぜ：C02 と同じ。packages.cloud.google.com にも届かない
#   方法：C02 と同じ
ok C03 "$(grep -c '^enabled *= *1' /etc/yum.repos.d/google-cloud.repo)" "0" "google-cloud.repo の enabled=1 の数"

# C04 標準の repo ファイルが、パッケージの更新で置き換わっていないか
#   なぜ：rh-cloud.repo は RHUI クライアントパッケージの %config ファイル。パッケージ側の中身が
#         変わった版に更新されると、enabled=0 にした設定は .rpmsave に退避され、全部有効に戻る
#   方法：/etc/yum.repos.d/ に .rpmsave か .rpmnew があるかを数える
ok C04 "$(ls /etc/yum.repos.d/*.rpmsave /etc/yum.repos.d/*.rpmnew 2>/dev/null | wc -l)" "0" ".rpmsave/.rpmnew がない（標準 repo が元に戻っていない）"

# C05 有効な repo が、ローカルの baseos と appstream の 2 つだけか
#   なぜ：C02、C03 のファイル以外（例: 誰かが足した repo ファイル）も含めて、最終的に
#         dnf が使う repo を確かめる
#   方法：dnf repolist --enabled（設定ファイルから有効な repo を一覧にする）の 1 行目（見出し）を
#         除き、1 列目（repo ID）を並べ替えて 1 行にする
enabled_repos="$(dnf -q repolist --enabled 2>/dev/null | awk 'NR>1{print $1}' | sort | tr '\n' ' ')"
ok C05 "$enabled_repos" "$L-appstream $L-baseos " "有効な repo"

# C06 ローカル repo で、パッケージの署名を検証する設定（gpgcheck=1）になっているか
#   なぜ：gpgcheck=0 だと、改ざんされたパッケージや Red Hat 以外のパッケージも入ってしまう
#   方法：local-rhelN.repo の gpgcheck= の値を取り出し、重複を除く（sort -u）。
#         全 repo が 1 なら "1" の 1 行だけになる
ok C06 "$(awk -F= '/^gpgcheck/{print $2}' /etc/yum.repos.d/$L.repo | sort -u | tr -d ' ')" "1" "$L.repo の gpgcheck"

# =============================================================================
# C07-C10 ネットワーク（Yum サーバに届く／外には出られない）
# =============================================================================

# C07 Yum サーバの repomd.xml を取れるか（baseos と appstream）
#   なぜ：dnf が最初に読むファイル。ファイアウォール（tcp:80）、httpd、SELinux のどれかに
#         問題があると、ここで失敗する。dnf より先に curl で見ると原因を切り分けやすい
#   方法：curl -s（進捗なし）-o /dev/null（中身を捨てる）-m 10（10 秒でタイムアウト）
#         -w '%{http_code} '（応答コードだけ表示）
codes="$(for r in baseos appstream; do curl -s -o /dev/null -m 10 -w '%{http_code} ' http://$YUM/$D/$r/repodata/repomd.xml; done)"
ok C07 "$codes" "200 200 " "Yum サーバの repomd.xml（$D/baseos, appstream）"

# C08 Yum サーバに置いたテスト用ファイルを取れるか
#   なぜ：Yum サーバで「ファイルを置いて restorecon」した直後に、クライアントから取れるかを確かめる
#         （パッケージを追加したときと同じ流れ）
#   方法：check-yum.sh の Y11 が作った /repo/test/hello.txt（中身 "yum-check <時刻>"）の先頭の単語を比べる
ok C08 "$(curl -s -m 10 http://$YUM/test/hello.txt | cut -d' ' -f1)" "yum-check" "Yum サーバのテストファイル /test/hello.txt"

# C09-C10 インターネット（RHUI、Google）に直接は届かないか
#   なぜ：閉域になっていることの確認。届いてしまうと、標準の repo を無効にし忘れたときに
#         気づけない（Yum サーバを通さずにパッチが当たってしまう）
#   方法：curl -m 8 で 8 秒待つ。届かなければ応答コードは 000 で、curl の終了コード（$?）は
#         28（タイムアウト）になる。ファイアウォールの外向き拒否はパケットを捨てるだけなので、
#         「拒否」ではなく「タイムアウト」になる
ok C09 "$(curl -s -o /dev/null -m 8 -w '%{http_code}' https://rhui.googlecloud.com/ ; echo " rc=$?")" "000 rc=28" "RHUI に直接は届かない（閉域。タイムアウト）"
ok C10 "$(curl -s -o /dev/null -m 8 -w '%{http_code}' https://packages.cloud.google.com/ ; echo " rc=$?")" "000 rc=28" "Google のパッケージサーバに直接は届かない"

# =============================================================================
# C11-C13 dnf の動作（パッケージはダウンロードしない）
# =============================================================================

# まず dnf のキャッシュを消す。古いキャッシュが残っていると、Yum サーバに届かなくても
# 成功したように見えることがあるため
dnf clean all -q

# C11 ローカル repo のメタデータを取れるか
#   なぜ：dnf の操作（check-update、install、update）はすべて、最初にメタデータを取る。
#         ここが通れば、repo の定義（baseurl など）と repodata の中身が正しい
#   方法：dnf makecache はメタデータだけを取ってキャッシュする（パッケージは取らない）。終了コード 0 なら成功
ok C11 "$(dnf -q makecache >/dev/null 2>&1; echo $?)" "0" "dnf makecache（ローカル repo のメタデータ取得）"

# C12 更新の確認ができるか
#   なぜ：パッチを当てる前に必ず実行するコマンド。エラーにならないことを確かめる
#   方法：dnf check-update の終了コードは、0=更新なし、100=更新あり、1=エラー。0 か 100 なら PASS
dnf -q check-update >/dev/null 2>&1; rc=$?
ok C12 "$([ $rc = 0 -o $rc = 100 ] && echo ok)" "ok" "dnf check-update（rc=$rc。0=更新なし、100=更新あり）"

# C13 依存関係の解決ができるか（ダウンロードはしない）
#   なぜ：ローカル repo に、パッケージに必要な依存がそろっているかを確かめる。
#         依存が欠けていると、ここで "nothing provides ..." のエラーになる
#   方法：dnf --assumeno reinstall which … インストール済みの小さなパッケージ（which）の
#         再インストールを計画させ、確認の質問に自動で「いいえ」と答える。
#         依存の解決が済むと "Operation aborted." と出て、ダウンロードの前に止まる
ok C13 "$(dnf -q --assumeno reinstall which 2>&1 | grep -c 'Operation aborted')" "1" "依存解決だけ（dnf --assumeno reinstall which。ダウンロードしない）"

# =============================================================================
# C14-C16 GPG 鍵と署名
# =============================================================================

# C14 rpm のデータベースに Red Hat の release key 2 が取り込まれているか
#   なぜ：パッケージの署名を検証するための鍵。RHEL 8 と RHEL 10.2 のパッケージはどちらも
#         この鍵（fd431d51）で署名されている。取り込まれていれば gpgkey= がなくても検証できる
#   方法：取り込んだ鍵は rpm のデータベースに "gpg-pubkey-<鍵 ID の下 8 桁>" として登録される
ok C14 "$(rpm -q gpg-pubkey-fd431d51 >/dev/null && echo yes)" "yes" "rpmdb に Red Hat release key 2（fd431d51）"

# C15 repo 定義の gpgkey= で指定した鍵ファイルがあるか
#   なぜ：鍵がまだ rpmdb にないとき、dnf はこのファイルから鍵を取り込む。ないとインストールに失敗する
#   方法：[ -s ファイル ] は「ファイルがあって、空でない」ときに真
ok C15 "$([ -s /etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release ] && echo yes)" "yes" "gpgkey ファイル /etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release"

# C16 ローカル repo から入れたパッケージが、Red Hat の鍵で署名されているか
#   なぜ：Yum サーバが RHUI から取ったものをそのまま配っていること（作り直したり、別の出所の
#         パッケージが混ざったりしていないこと）を確かめる
#   方法：rpm -qi <パッケージ> の Signature 欄から "Key ID <16 桁>" を取り出す。
#         199e2f91fd431d51 は release key 2（下 8 桁が fd431d51）。
#         RHEL 10（rpm 4.19）は同じ署名を 2 行表示するので、sort -u で重複を除く
ok C16 "$(rpm -qi which | grep -o 'Key ID [0-9a-f]*' | awk '{print $3}' | sort -u)" "199e2f91fd431d51" "インストール済みパッケージ（which）の署名鍵（Red Hat release key 2）"

# =============================================================================
# C17 RHEL 8：モジュール情報／RHEL 10：EUS の releasever
# =============================================================================
if [ "$MAJ" = 8 ]; then
  # C17（RHEL 8）ローカル repo のモジュール情報（modules.yaml）が効いているか
  #   なぜ：modules.yaml がないと、モジュールのパッケージ（nginx、php など）で既定でない
  #         ストリームが選ばれるおそれがある（RESULTS.md の T7）
  #   方法：dnf module list nginx は、modules.yaml に書いてあるストリームの一覧を出す。
  #         "nginx" で始まる行（1.14、1.16、1.18、1.20、1.22、1.24 の 6 行）を数える。
  #         modules.yaml がなければ 0 行になる
  #   ※ nginx はモジュールの確認用に選んだだけで、インストールはしない
  ok C17 "$(dnf -q module list nginx 2>/dev/null | grep -c '^nginx')" "6" "モジュール情報（dnf module list nginx のストリーム数。modules.yaml が効いている）"
else
  # C17（RHEL 10）releasever が 10.2 に固定されているか
  #   なぜ：EUS は「10.2 のまま修正だけを受け取る」ためのもの。固定が外れると、RHUI に戻したときに
  #         10.3 以降に上がってしまう。ローカル repo の URL には使っていないが、確認しておく
  #   方法：/etc/dnf/vars/releasever の中身を見る
  ok C17 "$(cat /etc/dnf/vars/releasever)" "10.2" "EUS の releasever 固定"
fi

# =============================================================================
# C18-C19 Squid（第 2 段階の WSUS 用プロキシ）
# =============================================================================

# C18 許可したドメイン（Microsoft Update）には Squid 経由で届くか
#   なぜ：第 2 段階で WSUS がこの経路を使う。クライアントのサブネットから Squid を使えるかを、
#         RHEL のクライアントで先に確かめておく
#   方法：curl -x http://<Squid>:3128 でプロキシを指定する。http:// の URL なので、
#         Squid が中身を取ってきて返す（応答 200）
ok C18 "$(curl -s -o /dev/null -m 15 -x http://$YUM:3128 -w '%{http_code}' http://download.windowsupdate.com/)" "200" "Squid 経由：許可ドメイン（download.windowsupdate.com）"

# C19 許可していないドメインは Squid が拒否するか
#   なぜ：Squid が「何でも通すプロキシ」になっていないことの確認（閉域の抜け道にしない）
#   方法：https:// の URL は、curl が Squid に CONNECT を送ってトンネルを作ろうとする。
#         Squid が拒否すると CONNECT に 403 を返し、curl は応答コード 000、終了コード 56
#         （受信エラー）で終わる。squid の access.log には TCP_DENIED/403 と出る
ok C19 "$(curl -s -o /dev/null -m 15 -x http://$YUM:3128 -w '%{http_code}' https://www.example.com/ 2>/dev/null; echo " rc=$?")" "000 rc=56" "Squid 経由：許可していないドメインは拒否（CONNECT 403）"
