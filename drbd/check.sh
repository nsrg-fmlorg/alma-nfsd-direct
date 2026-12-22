# One DRBD node without its peer, LVM and XFS on top, exported over NFS.
uname -r
cat /sys/kernel/debug/nfsd/io_cache_read /sys/kernel/debug/nfsd/io_cache_write
modinfo drbd | grep -E '^(filename|version|vermagic)'
timeout 300 dnf -y -q install lvm2 nfs-utils gcc-c++ flex make
cd /root
curl -fsSLO --retry 3 -m 120 https://pkg.linbit.com/downloads/drbd/utils/drbd-utils-9.31.0.tar.gz
tar xzf drbd-utils-9.31.0.tar.gz
(cd drbd-utils-9.31.0 && ./configure --prefix=/usr --localstatedir=/var --sysconfdir=/etc \
	--without-manual --without-83support --without-84support --without-drbdmon \
	--without-pacemaker --without-heartbeat --without-windrbd &&
	make -j4 tools && make install) > utils.log 2>&1 || { tail -40 utils.log; exit 1; }
mkdir -p /etc/drbd.d /var/lib/drbd
echo 'include "drbd.d/*.res";' > /etc/drbd.conf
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
# The runner's CPU earns a mitigation notice at boot that says WARNING.
dmesg | grep -vE 'hw-vuln|RETBleed' | grep -iE 'BUG:|WARNING:|Oops|Call Trace' && exit 1
echo OK
