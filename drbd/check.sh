# One DRBD node without its peer, LVM and XFS on top, exported over NFS.
uname -r
cat /sys/kernel/debug/nfsd/io_cache_read /sys/kernel/debug/nfsd/io_cache_write
dnf -y -q install elrepo-release || dnf -y -q install https://www.elrepo.org/elrepo-release-9.el9.elrepo.noarch.rpm
dnf -y -q install drbd9x-utils lvm2 nfs-utils
truncate -s 8G /var/tmp/d
L=$(losetup --direct-io=on -f --show /var/tmp/d)
cat > /etc/drbd.d/r0.res <<R
resource r0 {
	device /dev/drbd0; disk $L; meta-disk internal;
	on $(uname -n) { address 127.0.0.1:7789; node-id 0; }
	on peer { address 127.0.0.2:7789; node-id 1; }
}
R
modprobe drbd
modprobe drbd_transport_tcp
cat /proc/drbd
drbdadm create-md --force r0
drbdadm up r0
drbdadm primary --force r0
drbdadm status
pvcreate -q /dev/drbd0; vgcreate -q t /dev/drbd0; lvcreate -q -y -n a -l 100%FREE t
mkfs.xfs -q /dev/t/a
mkdir -p /srv/a /mnt/a
mount /dev/t/a /srv/a
systemctl start nfs-server
cat /sys/kernel/debug/nfsd/io_cache_read /sys/kernel/debug/nfsd/io_cache_write
exportfs -o rw,sync,no_root_squash,fsid=9 '*':/srv/a
dd if=/dev/urandom of=/var/tmp/src bs=1M count=1025 status=none
mount -t nfs -o vers=4.2 127.0.0.1:/srv/a /mnt/a
cp /var/tmp/src /mnt/a/f
umount /mnt/a
echo 3 > /proc/sys/vm/drop_caches
mount -t nfs -o vers=4.2 127.0.0.1:/srv/a /mnt/a
cmp /var/tmp/src /mnt/a/f
echo "read back over NFS: same"
dmesg | grep -iE 'BUG:|WARNING:|Oops|Call Trace' && exit 1
echo OK
