#!/usr/bin/env bash
# クライアント RHEL 10.2 で、releasever の固定と参照先の組み合わせごとに、何が更新候補に出るかを調べる。
# インストールはしない。/etc/dnf/vars/releasever は終了時に元に戻す。root で実行。
YUM=http://10.30.0.10/rhel10; V=/etc/dnf/vars/releasever; D=$(mktemp -d); cp -p $V $D/orig
trap 'cp -p $D/orig $V; echo "復元: releasever=$(cat $V)"' EXIT
t() { # 説明 releasever（- はファイルなし） パス...
  local name=$1 rel=$2; shift 2; rm -rf $D/repos; mkdir $D/repos; local i=0
  for p in "$@"; do for r in baseos appstream; do i=$((i+1))
    printf '[t%s-%s]\nname=t\nbaseurl=%s/%s/%s/\nenabled=1\ngpgcheck=1\ngpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-redhat-release\n\n' $i $r $YUM "$p" $r >> $D/repos/t.repo; done; done
  [ "$rel" = - ] && rm -f $V || echo "$rel" > $V
  dnf --setopt=reposdir=$D/repos --setopt=cachedir=$D/cache --refresh -q check-update > $D/out 2>&1; local rc=$?
  grep -E '^\S+\.(x86_64|noarch) ' $D/out | awk '{print $1,$2}' | sort -u > "$D/$name"
  echo "== $name | releasever=$rel | $* | rc=$rc | 候補 $(wc -l < "$D/$name") 件（el10_2: $(grep -c el10_2 "$D/$name")、el10_3: $(grep -c el10_3 "$D/$name")）"
  grep -E '^(redhat-release|kernel-core|openssl-libs)\.' "$D/$name"; [ $rc = 1 ] && tail -2 $D/out
}
cat /etc/redhat-release; uname -r; rpm -q openssl-libs
t M1-固定-EUS           10.2 'eus/$releasever'
t M2-固定-標準          10.2 'dist/$releasever'
t M3-固定-標準10直書き  10.2 'dist/10'
t M4-固定なし-標準      -    'dist/$releasever'
t M5-固定なし-EUS       -    'eus/$releasever'
t M6-10.3固定-標準      10.3 'dist/$releasever'
t M7-固定-EUSと標準     10.2 'eus/$releasever' 'dist/$releasever'
t M8-固定-EUSと標準10   10.2 'eus/$releasever' 'dist/10'
echo "== EUS で受け取れるパッチ"; cat $D/M1*
echo "== そのうち標準 10.2 でも受け取れるもの: $(comm -12 $D/M1* $D/M2* | wc -l) 件"
K=$(awk '/^kernel-core/{print $2}' $D/M1*)
rm -rf $D/repos; mkdir $D/repos; printf '[t]\nname=t\nbaseurl=%s/dist/10.2/baseos/\n' $YUM > $D/repos/t.repo
echo "== 標準 10.2 から EUS の kernel $K を名指しで入れる"; dnf -q --setopt=reposdir=$D/repos --setopt=cachedir=$D/cache --assumeno install "kernel-core-$K" 2>&1 | tail -2
echo "== RHUI への直接アクセス（閉域）"; curl -s -m 8 -o /dev/null -w '%{http_code}\n' https://rhui.googlecloud.com/ ; echo "curl rc=$?"
