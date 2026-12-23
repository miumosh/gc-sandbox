exec 2>&1
c=$1; httpd 2>/dev/null; sleep 1
[ $c = A ] && us=A || us="$c/appstream $c/baseos"
i=0; for u in $us; do i=$((i+1)); printf '[local-repo%s]\nname=l%s\nbaseurl=http://127.0.0.1/%s\ngpgcheck=1\nenabled=1\n\n' $i $i $u; done > /etc/yum.repos.d/g.repo
t(){ echo "### $*"; "$@" 2>&1 | grep -v '^$' | tail -6; echo "rc=${PIPESTATUS[0]}"; }
echo "===== $c"; grep -o 'data type="[a-z]*"' /repo/${us%% *}/repodata/repomd.xml | tr '\n' ' '; echo
t dnf -y install tree
t dnf -y install redis; rpm -q redis
dnf -y -q remove redis >/dev/null 2>&1; dnf -y -q module reset redis >/dev/null 2>&1
t dnf -y module install redis:6; rpm -q redis; dnf -q module list --enabled 2>&1 | tail -3
