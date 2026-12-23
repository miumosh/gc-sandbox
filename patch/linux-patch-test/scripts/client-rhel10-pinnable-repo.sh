#!/usr/bin/env bash
# クライアント RHEL 10：版を releasever で選べるローカル repo を設定する。root で実行。
#   使い方: bash client-rhel10-pinnable-repo.sh eus 10.2   … EUS 10.2 に固定（10.2 の修正を受け取り続ける）
#           bash client-rhel10-pinnable-repo.sh dist       … 固定なし（標準の最新マイナー版に上がる）
set -euo pipefail
KIND=$1; VER=${2:-}; YUM=${YUM:-10.30.0.10}
[ "$KIND" = eus ] || [ "$KIND" = dist ] || { echo "eus か dist" >&2; exit 1; }
[ "$KIND" = dist ] || [ -n "$VER" ] || { echo "eus には版が必要" >&2; exit 1; }
if [ -n "$VER" ]; then echo "$VER" > /etc/dnf/vars/releasever; else rm -f /etc/dnf/vars/releasever; fi
for r in baseos appstream; do cat <<REPO
[local-rhel10-$r]
name=Local RHEL 10 $KIND \$releasever $r
baseurl=http://$YUM/rhel10/$KIND/\$releasever/$r/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release

REPO
done > /etc/yum.repos.d/local-rhel10.repo
dnf clean all -q; dnf repolist -v | grep -E '^Repo-(id|baseurl|pkgs)'
