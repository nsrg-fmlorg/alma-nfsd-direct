# In an almalinux:9 container: /w is the checkout, /w/rpms the kernel RPMs.
set -eux
K=5.14.0-570.23.1.nfsddirect1.el9.x86_64
dnf -y -q install rpm-build gcc make patch systemd-rpm-macros diffutils perl-interpreter
# kernel-devel is all the build needs of the kernel.
dnf -y -q install /w/rpms/kernel-devel-$K.rpm
mkdir -p /root/rpmbuild/SOURCES /lib/modules/$K
[ -e /lib/modules/$K/build ] || ln -s /usr/src/kernels/$K /lib/modules/$K/build
cd /root/rpmbuild/SOURCES
curl -fsSLO --retry 3 https://pkg.linbit.com/downloads/drbd/9/drbd-9.2.14.tar.gz
cp /w/drbd/nfsd-direct.service .
rpmbuild -ba /w/drbd/nfsd-direct-drbd.spec > /root/log 2>&1 || { tail -60 /root/log; exit 1; }
mkdir -p /w/out
cp /root/rpmbuild/RPMS/x86_64/*.rpm /root/rpmbuild/SRPMS/*.rpm /w/out/
rpm -qpl /w/out/*.x86_64.rpm
