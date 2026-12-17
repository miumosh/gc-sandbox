#!/usr/bin/env bash
# クライアント RHEL 10.2：標準の repo（RHUI、Google）を無効化し、Yum サーバのローカル repo だけを参照する。root で実行。
set -euxo pipefail
YUM=10.30.0.10
# 1) 標準の repo を無効化（ファイルは消さない。enabled=0 にする）
sed -i 's/^enabled=1/enabled=0/' /etc/yum.repos.d/rh-cloud.repo /etc/yum.repos.d/google-cloud.repo
# 2) ローカル repo は専用ファイルにする（標準の repo ファイルはパッケージ更新で置き換わるため追記しない）
cat > /etc/yum.repos.d/local-rhel10.repo <<REPO
[local-rhel10-baseos]
name=Local RHEL 10.2 BaseOS (${YUM})
baseurl=http://${YUM}/RHEL10/baseos/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release

[local-rhel10-appstream]
name=Local RHEL 10.2 AppStream (${YUM})
baseurl=http://${YUM}/RHEL10/appstream/
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release
REPO
dnf clean all -q
dnf repolist
