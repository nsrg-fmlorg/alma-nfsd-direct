# On the stock kernel: DRBD works there; then add the new kernel and nothing else.
N=5.14.0-570.23.1.nfsddirect1.el9.x86_64
uname -r | grep -x 5.14.0-570.23.1.el9_6.x86_64
modprobe drbd
cat /proc/drbd
dnf -y install /root/rpms/kernel*.rpm
find /lib/modules -path '*drbd*' -name '*.ko*' -exec ls -l {} +
modinfo -k $N drbd | grep -E '^(filename|version|vermagic)' || echo "NEW KERNEL HAS NO DRBD 9"
grubby --default-kernel
grubby --set-default /boot/vmlinuz-$N
