# In an almalinux:9 container: LINBIT's own kmod package, for the stock kernel.
set -eux
K=5.14.0-570.23.1.el9_6.x86_64
V=https://vault.almalinux.org/9.6
dnf -y -q install rpm-build gcc make patch diffutils perl-interpreter kernel-rpm-macros kernel-abi-stablelists cpio kmod elfutils-libelf-devel
dnf -y -q install $V/AppStream/x86_64/os/Packages/kernel-devel-$K.rpm
mkdir -p /lib/modules/$K /w/out
[ -e /lib/modules/$K/build ] || ln -s /usr/src/kernels/$K /lib/modules/$K/build
cd /root
curl -fsSLO --retry 3 https://pkg.linbit.com/downloads/drbd/9/drbd-9.2.14.tar.gz
tar xzf drbd-9.2.14.tar.gz
cd drbd-9.2.14
make kmp-rpm KVER=$K KDIR=/usr/src/kernels/$K > /root/log 2>&1 || { tail -60 /root/log; exit 1; }
find $(rpm -E %_rpmdir) -name 'kmod-drbd*.rpm' ! -name '*debug*' -exec cp {} /w/out/ \;
rpm -qpl /w/out/*.rpm
# Every symbol version the module was built against, looked up in the new kernel.
dnf -y -q install /w/rpms/kernel-devel-5.14.0-570.23.1.nfsddirect1.el9.x86_64.rpm
N=/usr/src/kernels/5.14.0-570.23.1.nfsddirect1.el9.x86_64/Module.symvers
mkdir /root/x && cd /root/x && rpm2cpio /w/out/kmod-drbd*.rpm | cpio -idm --quiet
set +x
awk '{print $1, $2}' $N | sort > new
find . -name '*.ko' | while read -r m; do modprobe --dump-modversions $m; done | awk '{print $1, $2}' | sort -u > want
find . -name '*.ko' | while read -r m; do nm $m; done | awk '$2=="r"||$2=="R"||$2=="T"{print $3}' | sort -u > own
echo "symbols wanted: $(wc -l < want)"
echo "not matching in the new kernel (DRBD's own exports listed too):"
comm -23 want new
