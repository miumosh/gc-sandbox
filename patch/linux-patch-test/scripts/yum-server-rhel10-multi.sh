#!/usr/bin/env bash
# Yum サーバ（RHEL 8）で、RHEL 10 の EUS と標準の両方を版ごとに分けて配る。root で実行。
#   使い方: bash yum-server-rhel10-multi.sh <クライアントのパッケージ一覧（name.arch）> [eus/10.2 dist/10.2 dist/10 ...]
#   置き場所: /repo/rhel10/<eus|dist>/<版>/{baseos,appstream}
# クライアントは baseurl=http://<Yum>/rhel10/<eus|dist>/$releasever/baseos/ で版を選ぶ。
# 前提: EUS の証明書が /etc/pki/rhui-rhel10/、標準の証明書が /etc/pki/rhui-rhel10-std/ にある。
set -euo pipefail
LIST=$1; shift
[ $# -gt 0 ] || set -- eus/10.2 dist/10.2 dist/10
REPOFILE=/etc/yum.repos.d/rh10-multi.repo
for s in "$@"; do
  kind=${s%/*}; ver=${s#*/}
  case $kind in eus) P=/etc/pki/rhui-rhel10 ;; dist) P=/etc/pki/rhui-rhel10-std ;; *) echo "eus か dist" >&2; exit 1 ;; esac
  for r in baseos appstream; do
    id=rh10-$kind-$ver-$r
    grep -qF "[$id]" $REPOFILE 2>/dev/null && continue
    cat >> $REPOFILE <<REPO
[$id]
name=RHEL 10 $kind $ver $r (for download on RHEL 8)
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/$kind/rhel10/rhui/$ver/x86_64/$r/os
enabled=0
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10
sslverify=1
sslcacert=$P/ca.crt
sslclientcert=$P/content.crt
sslclientkey=$P/key.pem

REPO
  done
done

fetch() { # 1 つの取得元を取って repo を作る。キャッシュを分けて並列に動かせるようにする
  local s=$1 kind=${1%/*} ver=${1#*/} W r f; W=$(mktemp -d); mkdir -p "$W/dl"
  local ids=rh10-$kind-$ver O=(-q --setopt=cachedir=/var/cache/dnf-rh10/$1 --disablerepo='*')
  dnf "${O[@]}" --enablerepo="$ids-*" --refresh repoquery --latest-limit 1 --qf '%{name}.%{arch}' | sort -u > "$W/avail"
  sort -u "$LIST" | comm -12 "$W/avail" - > "$W/get"
  # マイナー版が上がると依存が増えるので、必ず依存もすべて取る
  xargs -a "$W/get" dnf "${O[@]}" --enablerepo="$ids-*" download --resolve --alldeps --destdir "$W/dl"
  for r in baseos appstream; do
    mkdir -p "/repo/rhel10/$s/$r/Packages"
    dnf "${O[@]}" --enablerepo="$ids-$r" repoquery --qf '%{location}' | sed 's#.*/##' | sort -u > "$W/f-$r"
    ls "$W/dl" | sort | comm -12 - "$W/f-$r" | while read -r f; do mv -f "$W/dl/$f" "/repo/rhel10/$s/$r/Packages/"; done
    createrepo_c -q --update "/repo/rhel10/$s/$r"
  done
  echo "[$s] baseos $(ls /repo/rhel10/$s/baseos/Packages | wc -l) 件、appstream $(ls /repo/rhel10/$s/appstream/Packages | wc -l) 件、振り分け残り $(ls "$W/dl" | wc -l) 件、$(ls /repo/rhel10/$s/baseos/Packages | grep -E '^(redhat-release-1|kernel-core)' | tr '\n' ' ')"
}
pids=(); for s in "$@"; do fetch "$s" & pids+=($!); done
rc=0; for p in "${pids[@]}"; do wait "$p" || rc=1; done
restorecon -R /repo
exit $rc
