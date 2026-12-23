#!/usr/bin/env bash
# Yum サーバ（RHEL 8）で、RHUI から RHEL 10.2 EUS のパッケージを手動でダウンロードし、ローカルリポジトリを作る。
#   使い方: sudo bash rhel10-download.sh <パッケージ名の一覧ファイル> [追加で入れたいパッケージ...]
#   標準（非 EUS）の RHUI から取るとき: sudo RHEL10_SRC=std RHEL10_BASE=/repo/RHEL10-std bash rhel10-download.sh ...
# 前提: yum-server-rhel10-repo.sh で rh10-rh-cloud.repo（enabled=0）と RHEL 10 の証明書を置いてある。
# rhel8-download.sh との違い:
# - RHEL 10 にはモジュール（modules.yaml）がないので、手順 4 がない
# - --disablerepo='*' で RHEL 8 の repo を外す（RHEL 8 のモジュール情報を混ぜない）
set -euo pipefail
LIST=$1; shift || true
EXTRA=("$@")
# 取得元: RHEL10_SRC=eus（既定。EUS 10.2、rh10-rh-cloud.repo）／std（標準、rh10std-rh-cloud.repo。eus-to-rhui.md）
SRC=${RHEL10_SRC:-eus}
case $SRC in
  eus) SFX=eus-rhui-rpms ;;
  std) SFX=rhui-rpms ;;
  *) echo "RHEL10_SRC は eus か std" >&2; exit 1 ;;
esac
BASE=${RHEL10_BASE:-/repo/RHEL10}
declare -A REPO=( [baseos]=rhui-rhel-10-for-x86_64-baseos-$SFX [appstream]=rhui-rhel-10-for-x86_64-appstream-$SFX )
OPT=(-q --disablerepo='*' --enablerepo="${REPO[baseos]}" --enablerepo="${REPO[appstream]}")
W=$(mktemp -d); mkdir -p $W/dl

dnf "${OPT[@]}" repoquery --latest-limit 1 --qf '%{name}.%{arch}' 2>/dev/null | sort -u > $W/avail
sort -u "$LIST" | comm -12 $W/avail - > $W/get
echo "クライアントの $(sort -u "$LIST" | wc -l) 件中 $(wc -l < $W/get) 件が baseos/appstream にある"
xargs -a $W/get dnf "${OPT[@]}" download --destdir $W/dl
[ ${#EXTRA[@]} -gt 0 ] && dnf "${OPT[@]}" download --resolve --alldeps --destdir $W/dl "${EXTRA[@]}"
echo "ダウンロード: $(ls $W/dl | wc -l) 件"

for r in baseos appstream; do
  mkdir -p $BASE/$r/Packages
  dnf -q --disablerepo='*' --enablerepo="${REPO[$r]}" repoquery --qf '%{location}' 2>/dev/null | xargs -n1 basename | sort -u > $W/files-$r
  n=0
  for f in $(ls $W/dl | sort | comm -12 - $W/files-$r); do mv -f $W/dl/$f $BASE/$r/Packages/; n=$((n+1)); done
  echo "[$r] $n 件を配置"
  createrepo_c -q --update $BASE/$r
done
[ -z "$(ls $W/dl)" ] || { echo "振り分けできなかったファイル:"; ls $W/dl; }

cp -u /etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release-rhel10 /repo/keys/
restorecon -R /repo
du -sh $BASE/*
rm -rf $W
