#!/usr/bin/env bash
# =============================================================================
# Yum サーバ（RHEL 8）の動作確認スクリプト
#
# ■ 目的
#   Yum サーバが「RHUI からパッケージを取れる」「取ったパッケージを httpd で
#   クライアントに配れる」状態かを、パッケージをダウンロードせずに確かめる。
#   使うのはメタデータの repomd.xml（数 KB）と、テスト用ファイル 1 つだけ。
#
# ■ 実行方法（root で実行する。semanage、httpd -S、証明書の読み取りに root が必要）
#   ./ssh.sh ptc-yum 'cat > /tmp/check-yum.sh' < check-yum.sh
#   ./ssh.sh ptc-yum 'sudo bash /tmp/check-yum.sh </dev/null'
#   ※ </dev/null を付けるのは、標準入力を読むコマンドがあったときに止まらないようにするため
#   ※ 終わったら sudo rm -rf /repo/test でテスト用ファイルを消す
#     （クライアント側のテスト C08 で使うので、クライアントのテストの後で消す）
#
# ■ 出力の形式（1 テスト 1 行）
#   ID|PASS または FAIL|詳細
#   例）Y10|PASS|http://10.30.0.10/<repo>/repodata/repomd.xml: 200 200 200 200
#
# ■ テストの並び
#   Y01-Y02 OS と SELinux       Y03-Y06 httpd          Y07-Y12 ローカルリポジトリ
#   Y13-Y18 RHUI と証明書        Y19-Y21 repo の設定    Y22-Y24 GPG 鍵と署名
#   Y25 必要なコマンド          Y26 Squid             Y27 ディスク容量
# =============================================================================

# ---- 設定値 -----------------------------------------------------------------
YUM=10.30.0.10                                         # Yum サーバの内部 IP（クライアントの baseurl と同じ）
R=https://rhui.googlecloud.com/pulp/content/content    # RHUI の「実体」の URL の先頭
# ※ repo 定義に書いてある mirrorlist（/pulp/mirror/...）は、証明書なしでも 200 を返して
#   実体の URL（/pulp/content/content/...）を教えるだけ。アクセス制御は実体の側で行われる
#   （RESULTS.md の T2）。そのため、ここでは実体の URL を直接たたく。

# ---- 判定の関数 ---------------------------------------------------------------
# out ID 結果 詳細 … 1 行出力する
out(){ echo "$1|$2|$3"; }
# ok ID 実際の値 期待値 説明 … 実際の値と期待値が同じなら PASS、違えば FAIL（両方の値を表示）
ok(){ [ "$2" = "$3" ] && out "$1" PASS "$4" || out "$1" FAIL "$4（期待: $3、実際: $2）"; }

cd /    # どのディレクトリから実行しても、相対パスの影響を受けないようにする

# =============================================================================
# Y01-Y02 OS と SELinux
# =============================================================================

# Y01 OS のバージョン
#   なぜ：手順と検証結果は RHEL 8.10 が前提。別のマイナー版だと dnf や rpm の動きが変わることがある
#   方法：/etc/os-release を読み込み（. で実行）、VERSION_ID 変数（例: 8.10）を取り出す
ok Y01 "$(. /etc/os-release; echo $VERSION_ID)" "8.10" "OS: $(cat /etc/redhat-release)"

# Y02 SELinux の状態
#   なぜ：Enforcing のときだけ、/repo のラベル（Y08、Y09）が httpd の動作に影響する。
#         Disabled／Permissive の環境なら、このテストは FAIL でも配信には問題ない
#   方法：getenforce は Enforcing／Permissive／Disabled のどれかを表示する
ok Y02 "$(getenforce)" "Enforcing" "SELinux: $(getenforce)"

# =============================================================================
# Y03-Y06 httpd（リポジトリの公開）
# =============================================================================

# Y03 httpd が動いていて、OS の起動時にも自動で起動するか
#   なぜ：止まっているとクライアントは何も取れない。enabled でないと再起動後に止まったままになる
#   方法：systemctl is-active → active／inactive、systemctl is-enabled → enabled／disabled
httpd_state="$(systemctl is-active httpd)/$(systemctl is-enabled httpd)"
ok Y03 "$httpd_state" "active/enabled" "httpd: $httpd_state"

# Y04 httpd の設定ファイルに文法の誤りがないか
#   なぜ：誤りがあると、次に httpd を再起動・reload したときに起動しなくなる
#   方法：httpd -t は設定を読み込んで検査だけする（起動はしない）。正常なら "Syntax OK"
ok Y04 "$(httpd -t 2>&1)" "Syntax OK" "httpd -t: $(httpd -t 2>&1)"

# Y05 実際に使われている DocumentRoot が /repo か
#   なぜ：httpd.conf は /var/www/html のままで、conf.d/repo.conf の DocumentRoot "/repo" で
#         上書きしている。ファイルを見るだけでは、どちらが効いているか分からない
#   方法：httpd -S は、読み込んだ後の設定（仮想ホストや DocumentRoot）を表示する。
#         その中の行  Main DocumentRoot: "/repo"  から、awk で " と " の間を取り出す
docroot="$(httpd -S 2>/dev/null | awk -F'"' '/Main DocumentRoot/{print $2}')"
ok Y05 "$docroot" "/repo" "Main DocumentRoot: $docroot"

# Y06 80 番ポートで待ち受けているか
#   なぜ：プロセスが動いていても、Listen の設定が違うとクライアントは接続できない
#   方法：ss -H（見出しなし）-l（待ち受け中）-t（TCP）-n（名前解決しない）で、
#         送信元ポート（＝自分のポート）が 80 の行を数える。1 行以上なら listen
listen80=$(ss -Hltn 'sport = :80' | wc -l)
ok Y06 "$([ "$listen80" -ge 1 ] && echo listen)" "listen" "80/tcp: $(ss -Hltn 'sport = :80' | awk '{print $4}' | tr '\n' ' ')"

# =============================================================================
# Y07-Y12 ローカルリポジトリ（/repo）
# =============================================================================

# Y07 各 repo に repodata/repomd.xml があるか
#   なぜ：dnf は baseurl の下の repodata/repomd.xml を最初に読む。これがないと repo として使えない
#         （baseurl=/RHEL8 のように 1 つ上を指すと失敗するのもこのため）
#   方法：4 つのディレクトリそれぞれで、ファイルがあるか（[ -f ]）を数える
n=0; miss=""
for r in RHEL8/baseos RHEL8/appstream RHEL10/baseos RHEL10/appstream; do
  if [ -f /repo/$r/repodata/repomd.xml ]; then n=$((n+1)); else miss="$miss $r"; fi
done
ok Y07 "$n" "4" "repodata があるディレクトリ: $n/4${miss:+（なし:$miss）}"

# Y08 /repo に SELinux のラベルの規則が登録されているか
#   なぜ：SELinux が Enforcing だと、httpd は httpd_sys_content_t のラベルのファイルしか読めない。
#         /repo は / 直下に作ったので、規則がないと default_t になり 403 になる（RESULTS.md の補足）
#   方法：semanage fcontext -l は「パス → ラベル」の規則の一覧を表示する。
#         1 列目が /repo(/.*)? の行の最後の列（例: system_u:object_r:httpd_sys_content_t:s0）から、
#         cut で 3 つ目（タイプ）を取り出す
rule="$(semanage fcontext -l | awk '$1=="/repo(/.*)?"{print $NF}')"
ok Y08 "$(echo "$rule" | cut -d: -f3)" "httpd_sys_content_t" "fcontext 規則: /repo(/.*)? → $rule"

# Y09 /repo 以下に、ラベルが httpd_sys_content_t でないファイルが残っていないか
#   なぜ：規則（Y08）があっても、ほかの場所から mv したファイルは元のラベルを引き継ぐ。
#         restorecon -R /repo を忘れると、そのファイルだけ 403 になる
#   方法：find の -context で SELinux のラベルを条件にできる。
#         \! -context '*:httpd_sys_content_t:*' ＝「ラベルが httpd_sys_content_t でない」ものを探して数える
bad=$(find /repo \! -context '*:httpd_sys_content_t:*' | wc -l)
ok Y09 "$bad" "0" "httpd_sys_content_t 以外のラベルのファイル: $bad 件"

# Y10 httpd 経由で、各 repo の repomd.xml を取れるか
#   なぜ：ファイルがあっても（Y07）、httpd の設定・SELinux・パーミッションのどれかが悪いと配れない。
#         クライアントと同じ URL で取ってみるのが一番確実
#   方法：curl -s（進捗を出さない）-o /dev/null（中身は捨てる）-m 10（10 秒でタイムアウト）
#         -w '%{http_code}'（HTTP の応答コードだけ表示）。4 つとも 200 なら PASS
codes=""
for r in RHEL8/baseos RHEL8/appstream RHEL10/baseos RHEL10/appstream; do
  codes="$codes$(curl -s -o /dev/null -m 10 -w '%{http_code}' http://$YUM/$r/repodata/repomd.xml) "
done
ok Y10 "$codes" "200 200 200 200 " "http://$YUM/<repo>/repodata/repomd.xml: $codes"

# Y11 新しく置いたファイルを httpd で取れるか
#   なぜ：運用ではパッケージを足していく。「置いて、restorecon して、配れる」流れを、
#         パッケージの代わりに小さなテスト用ファイルで確かめる。クライアントのテスト C08 でも使う
#   方法：/repo/test/hello.txt に "yum-check <時刻>" と書き、restorecon でラベルを付け直して、
#         curl で中身を取る。cut -d' ' -f1 で先頭の単語（yum-check）だけを比べる
mkdir -p /repo/test
echo "yum-check $(date +%s)" > /repo/test/hello.txt
restorecon -R /repo/test
ok Y11 "$(curl -s -m 10 http://$YUM/test/hello.txt | cut -d' ' -f1)" "yum-check" "テストファイル /repo/test/hello.txt を httpd で取得"

# Y12 RHEL 8 の appstream に、モジュール情報（modules.yaml）が登録されているか
#   なぜ：createrepo_c だけでは modules.yaml は作られない。ないと、クライアントが既定でない
#         ストリーム（例: nginx 1.24）を選ぶおそれがある（RESULTS.md の T7）
#   方法：repomd.xml は、repodata の中のファイルの目録。modifyrepo_c --mdtype=modules で
#         追加すると <data type="modules"> の項目ができるので、その行を数える
ok Y12 "$(grep -c '<data type="modules">' /repo/RHEL8/appstream/repodata/repomd.xml)" "1" "RHEL8 appstream の repomd.xml に modules がある"

# =============================================================================
# Y13-Y18 RHUI（パッケージの取得元）と証明書
# =============================================================================

# Y13 RHUI のホスト名を DNS で引けるか
#   なぜ：引けないと、以降の RHUI のテストはすべて失敗する。原因の切り分けのために最初に見る
#   方法：getent ahostsv4 は OS の名前解決（/etc/hosts → DNS）で IPv4 アドレスを引く
rhui_ip="$(getent ahostsv4 rhui.googlecloud.com | awk 'NR==1{print $1}')"
ok Y13 "$([ -n "$rhui_ip" ] && echo ok)" "ok" "DNS: rhui.googlecloud.com → $rhui_ip"

# 以下の curl のオプション
#   --cacert <CA>      RHUI サーバの証明書を確かめるための CA（/etc/pki/rhui/ca.crt）
#   --cert <証明書>    自分（クライアント）の証明書。RHUI はこれを見て、取ってよいパスか判断する
#   --key <秘密鍵>     上の証明書の秘密鍵
c=/etc/pki/rhui   # RHEL 8 の RHUI 証明書（google-rhui-client-rhel8 パッケージが入れたもの）

# Y14 証明書なしでは 403 になるか（アクセス制御が効いていることの確認）
#   なぜ：Y15 の 200 が「証明書のおかげで取れた」ことを裏付けるため。200 なら何かがおかしい
#   方法：--cert／--key を付けずに、RHEL 8 baseos の repomd.xml を取る
ok Y14 "$(curl -s -o /dev/null -m 15 -w '%{http_code}' --cacert $c/ca.crt \
          $R/dist/rhel8/rhui/8/x86_64/baseos/os/repodata/repomd.xml)" \
   "403" "RHUI（証明書なし）→ 403（アクセス制御が効いている）"

# Y15-Y16 RHEL 8 の証明書で、baseos と appstream の repomd.xml を取れるか
#   なぜ：RHEL 8 のパッケージを手動でダウンロードできる状態かを確かめる。
#         Cloud NAT 経由でインターネットに出られることの確認も兼ねる
#   方法：Y14 と同じ URL に、証明書と秘密鍵を付けて取る
ok Y15 "$(curl -s -o /dev/null -m 15 -w '%{http_code}' --cacert $c/ca.crt --cert $c/product/content.crt --key $c/key.pem \
          $R/dist/rhel8/rhui/8/x86_64/baseos/os/repodata/repomd.xml)" \
   "200" "RHUI RHEL 8 baseos（RHEL 8 の証明書）"
ok Y16 "$(curl -s -o /dev/null -m 15 -w '%{http_code}' --cacert $c/ca.crt --cert $c/product/content.crt --key $c/key.pem \
          $R/dist/rhel8/rhui/8/x86_64/appstream/os/repodata/repomd.xml)" \
   "200" "RHUI RHEL 8 appstream（RHEL 8 の証明書）"

# Y17 コピーした RHEL 10 の証明書で、RHEL 10.2 EUS の repomd.xml を取れるか
#   なぜ：RHEL 10 のパッケージを取るには RHEL 10 の証明書が必要（RHEL 8 の証明書では 403）。
#         コピーした証明書が今も使えるかを確かめる（RHUI クライアントの更新で入れ替わることがある）
#   方法：URL は eus/rhel10/rhui/10.2/...。$releasever を使わず 10.2 を直接書く（repo 定義と同じ）
c=/etc/pki/rhui-rhel10   # RHEL 10.2 からコピーした証明書（ファイル名が RHEL 8 と同じなので別ディレクトリ）
for r in baseos appstream; do
  ok Y17-$r "$(curl -s -o /dev/null -m 15 -w '%{http_code}' --cacert $c/ca.crt --cert $c/content.crt --key $c/key.pem \
               $R/eus/rhel10/rhui/10.2/x86_64/$r/os/repodata/repomd.xml)" \
     "200" "RHUI RHEL 10.2 EUS $r（コピーした RHEL 10 の証明書）"
done

# Y18 証明書と秘密鍵の組み合わせが正しく、期限まで 1 年以上あるか
#   なぜ：コピーするときに、別のサーバの秘密鍵と取り違えると接続できない。
#         期限切れが近いと、ある日突然取れなくなる
#   方法：
#     openssl x509 -in <証明書> -noout -pubkey  … 証明書に入っている公開鍵を取り出す
#     openssl pkey -in <秘密鍵> -pubout         … 秘密鍵から公開鍵を作る
#     → 2 つのハッシュ（sha256sum）が同じなら、組み合わせは正しい
#     openssl x509 -checkend <秒>               … その秒数の後も有効なら終了コード 0（ここでは 365 日）
#     openssl x509 -enddate                     … 期限の日時を表示
for p in /etc/pki/rhui/product/content.crt /etc/pki/rhui-rhel10/content.crt; do
  # 秘密鍵の場所：RHEL 8 は /etc/pki/rhui/key.pem（証明書は product/ の下）、RHEL 10 は同じディレクトリ
  if [ "$p" = /etc/pki/rhui/product/content.crt ]; then k=/etc/pki/rhui/key.pem; else k=/etc/pki/rhui-rhel10/key.pem; fi
  m1=$(openssl x509 -in $p -noout -pubkey | sha256sum | cut -c1-16)
  m2=$(openssl pkey -in $k -pubout 2>/dev/null | sha256sum | cut -c1-16)
  res=$([ "$m1" = "$m2" ] && openssl x509 -in $p -noout -checkend $((86400*365)) >/dev/null && echo ok)
  ok "Y18-$(basename $(dirname $p))" "$res" "ok" "$p：秘密鍵と一致、1 年以上有効（期限 $(openssl x509 -in $p -noout -enddate | cut -d= -f2)）"
done

# =============================================================================
# Y19-Y21 repo の設定（どの repo を有効にしているか）
# =============================================================================

# Y19 有効な repo が推奨どおり 3 つだけか
#   なぜ：dnf.conf が skip_if_unavailable=False なので、有効な repo が 1 つでも取れないと
#         dnf 全体が失敗する。不要な repo（aarch64、debug、source など）はメタデータの取得も遅くする
#   方法：dnf repolist --enabled は設定ファイルから有効な repo を一覧にする（-q で見出しの余計な行を減らす）。
#         awk 'NR>1' で 1 行目の見出しを除き、1 列目（repo ID）を並べ替えて 1 行にする
enabled_repos="$(dnf -q repolist --enabled 2>/dev/null | awk 'NR>1{print $1}' | sort | tr '\n' ' ')"
ok Y19 "$enabled_repos" \
   "google-compute-engine rhui-rhel-8-for-x86_64-appstream-rhui-rpms rhui-rhel-8-for-x86_64-baseos-rhui-rpms " \
   "有効な repo"

# Y20 RHEL 10 の repo 定義が無効のままか
#   なぜ：有効にすると、Yum サーバ（RHEL 8）自身の dnf update に RHEL 10 のパッケージが混ざり、
#         OS を壊すおそれがある。RHEL 10 のパッケージは --enablerepo で取るときだけ使う
#   方法：rh10-rh-cloud.repo の中で "enabled=1"（= の前後の空白も許す）の行を数える
ok Y20 "$(grep -c '^enabled *= *1' /etc/yum.repos.d/rh10-rh-cloud.repo)" "0" "rh10-rh-cloud.repo の enabled=1 の数"

# Y21 標準の repo ファイルが、パッケージの更新で置き換わっていないか
#   なぜ：rh-cloud.repo は RHUI クライアントパッケージの %config ファイル。パッケージ側の中身が
#         変わった版に更新すると、こちらで変えた設定は .rpmsave に退避され、全部有効の状態に戻る
#   方法：/etc/yum.repos.d/ に .rpmsave か .rpmnew があるかを数える（あれば置き換わった形跡）
ok Y21 "$(ls /etc/yum.repos.d/*.rpmsave /etc/yum.repos.d/*.rpmnew 2>/dev/null | wc -l)" "0" "repo ファイルの .rpmsave/.rpmnew（RHUI クライアント更新で置き換わった形跡）"

# =============================================================================
# Y22-Y24 GPG 鍵とパッケージの署名
# =============================================================================

# Y22 rpm のデータベースに Red Hat の release key 2 が取り込まれているか
#   なぜ：RHEL 8 と RHEL 10.2 のパッケージは、どちらもこの鍵（鍵 ID fd431d51）で署名されている。
#         この鍵がないと、署名の検証（Y23、Y24）ができない
#   方法：取り込んだ GPG 鍵は rpm のデータベースに "gpg-pubkey-<鍵 ID の下 8 桁>" という
#         名前のパッケージとして登録される。rpm -q でそれがあるかを見る
ok Y22 "$(rpm -q gpg-pubkey-fd431d51 >/dev/null && echo yes)" "yes" "rpmdb に Red Hat release key 2（fd431d51）"

# Y23-Y24 /repo に置いてあるパッケージの署名を検証できるか
#   なぜ：ダウンロードしたパッケージが壊れていない・改ざんされていないことを、配る前に確かめられるか。
#         RHEL 10 のパッケージを RHEL 8 の rpm で検証できるかも見る（RESULTS.md の T6）
#   方法：rpm -K <ファイル> はパッケージのハッシュ（digests）と署名（signatures）を検証する。
#         正常なら "digests signatures OK"。対象は /repo にある bash のパッケージ 1 つ（ls | grep -m1 で最初の 1 つ）
f10=/repo/RHEL10/baseos/Packages/$(ls /repo/RHEL10/baseos/Packages | grep -m1 '^bash-')
f8=/repo/RHEL8/baseos/Packages/$(ls /repo/RHEL8/baseos/Packages | grep -m1 '^bash-')
ok Y23 "$(rpm -K $f10 2>&1 | grep -o 'signatures OK')" "signatures OK" "既に置いてある RHEL 10 のパッケージ（$(basename $f10)）の署名を RHEL 8 の rpm で検証"
ok Y24 "$(rpm -K $f8 2>&1 | grep -o 'signatures OK')" "signatures OK" "既に置いてある RHEL 8 のパッケージ（$(basename $f8)）の署名を検証"

# =============================================================================
# Y25 必要なコマンド
# =============================================================================

# Y25 手動ダウンロードの手順で使うコマンドが入っているか
#   なぜ：どれかが欠けると、ダウンロードやリポジトリ作成の途中で止まる
#     createrepo_c   … Packages/ から repodata/ を作る
#     modifyrepo_c   … repodata/ に modules.yaml を追加する
#     semanage       … SELinux のラベルの規則を登録する（policycoreutils-python-utils）
#     restorecon     … 規則どおりにラベルを付け直す
#     dnf download   … パッケージをインストールせずにダウンロードする（dnf-plugins-core）
#   方法：command -v でコマンドがあるかを調べ、ないものだけ "no-<名前>" と表示する。
#         dnf download はプラグインなので、--help が動くかで調べる。何も表示されなければ PASS
missing="$(for t in createrepo_c modifyrepo_c semanage restorecon; do command -v $t >/dev/null || echo "no-$t"; done
           dnf download --help >/dev/null 2>&1 || echo no-dnf-download)"
ok Y25 "$missing" "" "必要なコマンド（createrepo_c、modifyrepo_c、dnf download、semanage、restorecon）"

# =============================================================================
# Y26 Squid（第 2 段階の WSUS 用プロキシ）
# =============================================================================

# Y26 squid が動いていて、設定に誤りがないか
#   なぜ：WSUS が Microsoft Update に出る経路になる。設定の誤り（例: 親子関係のドメインを
#         並べる）があると、次の再起動で squid が起動しなくなる
#   方法：systemctl is-active squid、squid -k parse（設定を読み込んで検査だけする）の出力に
#         FATAL か ERROR を含む行がいくつあるかを数える
sq_err=$(squid -k parse 2>&1 | grep -c -E 'FATAL|ERROR')
ok Y26 "$(systemctl is-active squid)/$sq_err" "active/0" "squid: $(systemctl is-active squid)、設定の構文エラー $sq_err 件"

# =============================================================================
# Y27 ディスク容量
# =============================================================================

# Y27 /repo のディスクの使用率が 80% 未満か
#   なぜ：満杯になるとダウンロードや createrepo_c が失敗する。XFS は空きが少ないと遅くもなる。
#         80% を超えたら、古いパッケージの削除かディスクの拡張（disk_size.md）を考える
#   方法：df --output=pcent で使用率（例: " 2%"）だけを出し、空白と % を消して数字にする
use=$(df --output=pcent /repo | tail -1 | tr -d ' %')
ok Y27 "$([ "$use" -lt 80 ] && echo ok)" "ok" "/repo の使用率 ${use}%（サイズ・空き: $(df -h --output=size,avail /repo | tail -1 | xargs)）"
