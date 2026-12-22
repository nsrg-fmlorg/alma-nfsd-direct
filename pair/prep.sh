# Once, before the disk is copied: both kernels, both DRBD packages, the tools.
O=5.14.0-570.23.1.el9_6.x86_64
P=https://vault.almalinux.org/9.6/BaseOS/x86_64/os/Packages
dnf -y -q install $P/kernel-core-$O.rpm $P/kernel-modules-core-$O.rpm $P/kernel-modules-$O.rpm
dnf -y -q install /root/rpms/kmod-drbd*.rpm
dnf -y -q install /root/rpms/kernel*.rpm /root/rpms/nfsd-direct-drbd*.rpm
dnf -y -q install lvm2 nfs-utils gcc-c++ flex make
cd /root
curl -fsSLO --retry 3 -m 120 https://pkg.linbit.com/downloads/drbd/utils/drbd-utils-9.31.0.tar.gz
tar xzf drbd-utils-9.31.0.tar.gz
(cd drbd-utils-9.31.0 && ./configure --prefix=/usr --localstatedir=/var --sysconfdir=/etc \
	--without-manual --without-83support --without-84support --without-drbdmon \
	--without-pacemaker --without-heartbeat --without-windrbd &&
	make -j4 tools && make install) > utils.log 2>&1 || { tail -40 utils.log; exit 1; }
mkdir -p /etc/drbd.d /var/lib/drbd /srv/a /mnt/a
echo 'include "drbd.d/*.res";' > /etc/drbd.conf
cat > /etc/drbd.d/r0.res <<'R'
resource r0 {
	device /dev/drbd0; disk /dev/loop7; meta-disk internal;
	net { protocol C; verify-alg crc32c; }
	on a { address 10.9.0.1:7789; node-id 0; }
	on b { address 10.9.0.2:7789; node-id 1; }
}
R
cat > /etc/lvm/lvmlocal.conf <<'R'
devices {
	use_devicesfile = 0
	global_filter = [ "a|^/dev/drbd.*|", "r|.*|" ]
}
R
truncate -s 4G /var/tmp/d
systemctl disable --now firewalld || true
sync
