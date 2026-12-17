```bash
# 1. 定義の確認（どのリポジトリが、どの設定で読まれているか）
# 有効なものも無効なものも含めて全部表示
dnf repolist --all

# 詳しい情報（baseurl、pkg数、Repo-revision、Repo-updated、期限切れ設定）
dnf repolist -v --enabled

# 実際に使われる設定値（変数を展開した後の baseurl、gpgcheck、proxy、sslverify など）
dnf config-manager --dump local-rhel8-baseos
dnf config-manager --dump-variables        # $releasever / $basearch の値

# 定義ファイルそのもの（どのファイルに書いてあるか）
grep -H -E '^\[|baseurl|enabled|gpg' /etc/yum.repos.d/*.repo
grep -v '^#' /etc/dnf/dnf.conf



# 2. 疎通（L3 → L4 → L7 の順）
BASEURL=$(dnf config-manager --dump local-rhel8-baseos | awk -F' = ' '/^baseurl/{print $2}')
echo $BASEURL

ping -c2 10.30.0.10                                  # ICMP は止められていることもあるので参考程度
timeout 3 bash -c '</dev/tcp/10.30.0.10/80' && echo port-open   # nc がなくても確認できる
curl -sS -o /dev/null -w '%{http_code} %{time_total}s\n' "$BASEURL/repodata/repomd.xml"

# 403 が返るときは、たいていサーバ側の SELinux コンテキスト（httpd_sys_content_t になっていない）かパーミッションが原因です。404 のときはパスか $releasever の展開結果が間違っています。


# 3. メタデータの正常性
# repomd.xml が参照しているファイルが、すべて実際に取得できるか
curl -s "$BASEURL/repodata/repomd.xml" | grep -oP 'href="\K[^"]+' | while read f; do
  printf '%s %s\n' "$(curl -s -o /dev/null -w '%{http_code}' "$BASEURL/$f")" "$f"
done

# どんなメタデータが含まれているか（type の一覧）
curl -s "$BASEURL/repodata/repomd.xml" | grep -oP '<data type="\K[^"]+'