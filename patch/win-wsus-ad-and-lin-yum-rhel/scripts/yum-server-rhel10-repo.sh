#!/usr/bin/env bash
# Yum サーバ（RHEL 8）に RHEL 10.2 EUS の RHUI repo 定義を置く。root で実行。
# 前提: /etc/pki/rhui-rhel10/{ca.crt,key.pem,content.crt} と
#       /etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10 を RHEL 10.2 インスタンスからコピー済み。
# ポイント:
# - 証明書のファイル名は RHEL 8 と同じなので、別ディレクトリ（rhui-rhel10）に置く
# - RHEL 8 上では $releasever が 8 になるので、URL に 10.2 を直接書く
# - 普段の dnf では使わないよう enabled=0。ダウンロードのときだけ --enablerepo で使う
set -euo pipefail
REL=10.2
P=/etc/pki/rhui-rhel10
out=/etc/yum.repos.d/rh10-rh-cloud.repo
: > $out
for r in baseos appstream; do
cat >> $out <<REPO
[rhui-rhel-10-for-x86_64-${r}-eus-rhui-rpms]
name=Red Hat Enterprise Linux 10 for x86_64 - ${r} - EUS ${REL} from RHUI (RPMs) [for download on RHEL 8]
mirrorlist=https://rhui.googlecloud.com/pulp/mirror/content/eus/rhel10/rhui/${REL}/x86_64/${r}/os
enabled=0
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10
sslverify=1
sslcacert=${P}/ca.crt
sslclientcert=${P}/content.crt
sslclientkey=${P}/key.pem

REPO
done
cat $out
