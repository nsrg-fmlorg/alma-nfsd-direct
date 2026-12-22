# Then the package built for the new kernel, on top of the old kmod-drbd.
O=5.14.0-570.23.1.el9_6.x86_64
N=5.14.0-570.23.1.nfsddirect1.el9.x86_64
dnf -y install /root/rpms/nfsd-direct-drbd*.rpm
head -50 /etc/depmod.d/*drbd*.conf
for k in $O $N; do for m in drbd drbd_transport_tcp; do modinfo -k $k -n $m; done; done
modinfo -k $O -n drbd | grep "/$O/extra/drbd/"
modinfo -k $N -n drbd | grep "/$N/extra/drbd/"
