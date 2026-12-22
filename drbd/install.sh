# Install the kernel beside the running one and build DRBD for it, without
# touching the DRBD package of the running kernel.
K=5.14.0-570.23.1.nfsddirect1.el9.x86_64
cd /root/rpms
dnf -y -q install ./kernel-$K.rpm ./kernel-core-$K.rpm ./kernel-modules-core-$K.rpm \
	./kernel-modules-$K.rpm ./kernel-devel-$K.rpm
dnf -y -q install gcc make tar gzip patch
curl -fsSLO https://pkg.linbit.com/downloads/drbd/9/drbd-9.2.14.tar.gz
tar xzf drbd-9.2.14.tar.gz
cd drbd-9.2.14
make -j4 KDIR=/lib/modules/$K/build > /root/drbd.log 2>&1 || { tail -40 /root/drbd.log; exit 1; }
make install KDIR=/lib/modules/$K/build
depmod -a $K
find /lib/modules/$K -name 'drbd*'
modinfo -k $K drbd | grep -E '^(filename|version|vermagic)'
cp /root/rpms/nfsd-direct.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable nfsd-direct.service
grubby --set-default /boot/vmlinuz-$K
grubby --default-kernel
