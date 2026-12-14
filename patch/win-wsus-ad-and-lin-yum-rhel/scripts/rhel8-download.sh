#!/usr/bin/env bash
# Yum サーバ（RHEL 8）で、RHUI から RHEL 8 のパッケージを手動でダウンロードし、ローカルリポジトリを作る。
#   使い方: sudo bash rhel8-download.sh <パッケージ名の一覧ファイル> [追加で入れたいパッケージ...]
#   一覧ファイルはクライアントで rpm -qa --qf '%{NAME}.%{ARCH}\n' | sort -u を実行して作る。
# reposync による全体同期はしない。一覧にある名前の最新版（＋追加パッケージとその依存）だけを取る。
#
# ポイント:
# - 依存関係は baseos と appstream にまたがるので、両方の repo を有効にしてまとめてダウンロードする。
#   その後、ファイル名で「どの repo のパッケージか」を調べて、repo ごとのディレクトリに振り分ける。
# - --resolve だけだと「Yum サーバに入っていない依存」しか取らない（検証で nginx の perl 依存が欠けた）。
#   そのため --alldeps を付けて、依存をすべて取る。
#   （クライアントに既にあるものも含むので量は増える）
set -euo pipefail
LIST=$1; shift || true
EXTRA=("$@")
BASE=/repo/RHEL8
declare -A REPO=( [baseos]=rhui-rhel-8-for-x86_64-baseos-rhui-rpms [appstream]=rhui-rhel-8-for-x86_64-appstream-rhui-rpms )
OPT=(-q --disablerepo='*' --enablerepo="${REPO[baseos]}" --enablerepo="${REPO[appstream]}")
W=$(mktemp -d); mkdir -p $W/dl

# 1) 両 repo にある名前のうち、クライアントに入っているもの
dnf "${OPT[@]}" repoquery --latest-limit 1 --qf '%{name}.%{arch}' 2>/dev/null | sort -u > $W/avail
sort -u "$LIST" | comm -12 $W/avail - > $W/get
echo "クライアントの $(sort -u "$LIST" | wc -l) 件中 $(wc -l < $W/get) 件が baseos/appstream にある"

# 2) 最新版をダウンロード（＋追加パッケージは依存も含めて）
xargs -a $W/get dnf "${OPT[@]}" download --destdir $W/dl
[ ${#EXTRA[@]} -gt 0 ] && dnf "${OPT[@]}" download --resolve --alldeps --destdir $W/dl "${EXTRA[@]}"
echo "ダウンロード: $(ls $W/dl | wc -l) 件"

# 3) repo ごとに振り分けて、メタデータを作る
for r in baseos appstream; do
  mkdir -p $BASE/$r/Packages
  dnf -q --disablerepo='*' --enablerepo="${REPO[$r]}" repoquery --qf '%{location}' 2>/dev/null | xargs -n1 basename | sort -u > $W/files-$r
  n=0
  for f in $(ls $W/dl | sort | comm -12 - $W/files-$r); do mv -f $W/dl/$f $BASE/$r/Packages/; n=$((n+1)); done
  echo "[$r] $n 件を配置"
  createrepo_c -q --update $BASE/$r
done
[ -z "$(ls $W/dl)" ] || { echo "振り分けできなかったファイル:"; ls $W/dl; }

# 4) AppStream のモジュール情報（modules.yaml）を RHUI のメタデータから取り込む
#    createrepo_c だけでは modules.yaml が作られず、モジュールのパッケージがクライアントで見えなくなる
md=$(ls -td /var/cache/dnf/${REPO[appstream]}-*/repodata | head -1)
mod=$(ls $md/*modules.yaml* | head -1)
echo "modules: $mod"
cp "$mod" $W/
f=$W/$(basename "$mod"); case $f in *.gz) gunzip -f $f; f=${f%.gz};; *.xz) unxz -f $f; f=${f%.xz};; esac
mv $f $W/modules.yaml
modifyrepo_c --mdtype=modules $W/modules.yaml $BASE/appstream/repodata/

# 5) GPG 鍵を公開（クライアントの gpgkey= で参照してもよい）
cp -u /etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release /repo/keys/RPM-GPG-KEY-redhat-release-rhel8
restorecon -R /repo
du -sh $BASE/*
rm -rf $W
