# The production state: stock kernel plus the kmod-drbd built for it.
K=5.14.0-570.23.1.el9_6.x86_64
P=https://vault.almalinux.org/9.6/BaseOS/x86_64/os/Packages
dnf -y -q install $P/kernel-core-$K.rpm $P/kernel-modules-core-$K.rpm $P/kernel-modules-$K.rpm
dnf -y -q install /root/rpms/kmod-drbd*.rpm
cat /etc/depmod.d/drbd.conf
modinfo -k $K drbd | grep -E '^(filename|version|vermagic)'
grubby --set-default /boot/vmlinuz-$K
