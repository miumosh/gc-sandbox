dnf -y -q install createrepo_c dnf-plugins-core httpd >/dev/null 2>&1
INC='redis*,tree,logrotate'
for r in baseos appstream; do dnf -q reposync --repoid=$r --setopt=$r.includepkgs="$INC" --arch=x86_64,noarch --download-path=/repo/B --download-metadata & done; wait
for r in baseos appstream; do mkdir -p /repo/A/$r; cp -r /repo/B/$r/Packages /repo/A/$r/; done
createrepo_c -q /repo/A
cp -r /repo/B /repo/C; createrepo_c -q /repo/C/baseos; createrepo_c -q /repo/C/appstream
sed -i 's#^DocumentRoot.*#DocumentRoot "/repo"#; s#<Directory "/var/www/html">#<Directory "/repo">#' /etc/httpd/conf/httpd.conf
rm -rf /etc/yum.repos.d/*; rpm --import /etc/pki/rpm-gpg/RPM-GPG-KEY-AlmaLinux*
ls /repo/B/*/Packages
