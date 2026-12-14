#!/usr/bin/env bash
# Yum/Squid サーバ（ptc-yum、RHEL 8）の初期設定。root で実行する。
#   ./ssh.sh ptc-yum 'sudo bash -s' < yum-server-setup.sh
# 何度実行しても同じ結果になるように書く（Ansible 化しやすくするため）。
set -euxo pipefail

CLIENT_CIDR=10.30.1.0/24

# ---- 1. /repo（システムディスク上に置く。ディスクは GCE の自動拡張で 1000GB になっている） ----
dnf -y install httpd squid createrepo_c dnf-plugins-core yum-utils policycoreutils-python-utils
mkdir -p /repo/RHEL8 /repo/RHEL9 /repo/RHEL10 /repo/keys

# ---- 2. httpd（DocumentRoot=/repo） ----
cat > /etc/httpd/conf.d/repo.conf <<'CONF'
# ローカル Yum リポジトリ
DocumentRoot "/repo"
<Directory "/repo">
    Options Indexes FollowSymLinks
    AllowOverride None
    Require ip 10.30.0.0/16 127.0.0.1
</Directory>
CONF
# 既定の welcome ページを無効化（/ が 403 になるのを防ぐ）
[ -f /etc/httpd/conf.d/welcome.conf ] && mv /etc/httpd/conf.d/welcome.conf /etc/httpd/conf.d/welcome.conf.disabled
semanage fcontext -a -t httpd_sys_content_t '/repo(/.*)?' 2>/dev/null || semanage fcontext -m -t httpd_sys_content_t '/repo(/.*)?'
restorecon -R /repo
systemctl enable --now httpd
systemctl reload httpd

# ---- 3. squid（第 2 段階で WSUS の上位プロキシにする） ----
cat > /etc/squid/squid.conf <<CONF
# クライアントサブネットからだけ受け付け、許可したドメインにだけ中継する
acl localnet src ${CLIENT_CIDR}
acl SSL_ports port 443
acl Safe_ports port 80 443
acl CONNECT method CONNECT

# Microsoft Update（WSUS の上流同期に必要なドメイン）
# （.microsoft.com 全体は広すぎるので許可しない。親子関係のドメインを並べると squid が起動しない）
acl msupdate dstdomain .windowsupdate.com .update.microsoft.com .download.microsoft.com
acl msupdate dstdomain .delivery.mp.microsoft.com .dsp.mp.microsoft.com go.microsoft.com
acl msupdate dstdomain .ntservicepack.microsoft.com .wustat.windows.com .msftconnecttest.com

http_access deny !Safe_ports
http_access deny CONNECT !SSL_ports
http_access allow localhost manager
http_access deny manager
http_access allow localnet msupdate
http_access allow localhost
http_access deny all

http_port 3128
coredump_dir /var/spool/squid
refresh_pattern . 0 20% 4320
CONF
squid -k parse
systemctl enable --now squid
systemctl restart squid

# ---- 4. firewalld（GCE の RHEL イメージでは通常無効。有効なら穴を開ける） ----
if systemctl is-active -q firewalld; then
  firewall-cmd --permanent --add-service=http
  firewall-cmd --permanent --add-port=3128/tcp
  firewall-cmd --reload
fi

df -h /repo
systemctl is-active httpd squid
