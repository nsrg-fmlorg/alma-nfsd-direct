# node.sh a|b: name, address and disk, after every boot.
N=$1
hostnamectl set-hostname $N
D=$(basename $(dirname $(grep -il 52:54:00:09:00 /sys/class/net/*/address)))
nmcli dev set $D managed no || true
ip addr flush dev $D
[ $N = a ] && ip addr add 10.9.0.1/24 dev $D || ip addr add 10.9.0.2/24 dev $D
ip link set $D up
losetup --direct-io=on /dev/loop7 /var/tmp/d
modprobe nfsd
uname -r
cat /sys/kernel/debug/nfsd/io_cache_read /sys/kernel/debug/nfsd/io_cache_write 2>/dev/null || echo "stock nfsd"
modprobe drbd
modprobe drbd_transport_tcp
modinfo -n drbd
