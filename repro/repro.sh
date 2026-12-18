#!/bin/sh
# Reproduce, on one RHEL 9 / AlmaLinux 9 machine, what an NFS archive server
# does to its own memory: nfsd reads and writes large files through the page
# cache, the cache fills memory, free memory ends up in small pieces, and a
# driver's order-7 GFP_KERNEL allocation (megaraid_sas for storcli) fails.
#
# The client side runs on the same machine over loopback with O_DIRECT, so
# only the server's page cache grows, as it does with remote clients.
#
# Usage (as root, in this directory):
#   sh repro.sh DEV [MODE]
#     DEV   an empty block device to put XFS on (it is overwritten)
#     MODE  stock      nothing changed (default)
#           minfree    vm.min_free_kbytes raised to 1 GiB
#           proactive  vm.compaction_proactiveness=100
#           drop       echo 1 > drop_caches just before the allocation
#           direct     nfsd io_cache_read/io_cache_write = 2 (direct), on a
#                      kernel that has them
#   DATA_GB=n  data written first, to fill memory (default: the size of RAM)
#   WRITERS=n  parallel writers kept running afterwards (default 4)
#   LOAD_MIN=n minutes of that load, with an allocation tried every 30 s
#              (default 10)
#   SMALL=n    small files made on the server next to each 1 GiB file
#              (default 10000, which leaves slab near the 4% of memory
#              seen on the archive server).  An archive holds many files, and the XFS
#              inodes and dentries they leave in slab are what cannot be
#              moved when the kernel tries to make room for a large block.
#   FRAG=n     before filling, pin one unmovable page in every 64 across n%
#              of free memory (frag.ko), standing in for the scatter months
#              of uptime leave behind (default 0, off)
set -eu

DEV=${1:?usage: sh repro.sh DEV [MODE]}
MODE=${2:-stock}
HERE=$(cd "$(dirname "$0")" && pwd)
EXP=/srv/repro-export
MNT=/mnt/repro-nfs
RAM_GB=$(awk '/^MemTotal/ { printf "%d", $2 / 1048576 + 1 }' /proc/meminfo)
DATA_GB=${DATA_GB:-$RAM_GB}
FILE_GB=1
SMALL=${SMALL:-10000}
FRAG=${FRAG:-0}
# The archive server writes all day (about 200 MB/s) and reads almost
# nothing, so the allocation has to be tried while writes go on.
WRITERS=${WRITERS:-4}
LOAD_MIN=${LOAD_MIN:-10}

log() { echo "== $*"; }
high_order_free() {
	# Free blocks of order 7 and above in the Normal zone.
	awk '$4 == "Normal" { n = 0; for (i = 12; i <= NF; i++) n += $i; print n }' /proc/buddyinfo
}
snapshot() {
	log "$1: $(awk '/^(MemFree|Cached|Inactive\(file\)):/ { printf "%s %d MiB  ", $1, $2 / 1024 }' /proc/meminfo)order>=7 free blocks $(high_order_free)"
}
try_alloc() {
	dmesg -C
	insmod "$HERE/order7.ko" order=7 tries=20 2>/dev/null || true
	dmesg | grep -E 'order7:|page allocation failure' | head -3
}

[ -f "$HERE/frag.ko" ] || make -s -C "$HERE"

log "kernel $(uname -r), RAM ${RAM_GB} GiB, data ${DATA_GB} GiB, mode $MODE, frag $FRAG%"

# Server: XFS on DEV, exported; client: NFSv4.2 over loopback.
umount "$MNT" 2>/dev/null || true
umount "$EXP" 2>/dev/null || true
mkfs.xfs -f -q "$DEV"
mkdir -p "$EXP" "$MNT"
mount "$DEV" "$EXP"
chmod 1777 "$EXP"
systemctl start nfs-server
exportfs -o rw,sync,no_root_squash,no_subtree_check,fsid=99 127.0.0.1:"$EXP"
mount -t nfs -o vers=4.2 127.0.0.1:"$EXP" "$MNT"

MINFREE0=$(cat /proc/sys/vm/min_free_kbytes)
PROACT0=$(cat /proc/sys/vm/compaction_proactiveness)

case $MODE in
stock|drop) ;;
minfree) sysctl -q vm.min_free_kbytes=1048576 ;;
proactive) sysctl -q vm.compaction_proactiveness=100 ;;
direct)
	D=/sys/kernel/debug/nfsd
	mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug
	[ -w $D/io_cache_read ] || { echo "this kernel has no nfsd direct I/O"; exit 2; }
	echo 2 > $D/io_cache_read
	echo 2 > $D/io_cache_write
	;;
*) echo "unknown mode $MODE"; exit 2 ;;
esac

sync; echo 3 > /proc/sys/vm/drop_caches
snapshot "before"
try_alloc
if [ "$FRAG" -gt 0 ]; then
	dmesg -C
	insmod "$HERE/frag.ko" pct="$FRAG"
	dmesg | grep 'frag:'
	snapshot "after frag"
	try_alloc
fi

# Fill memory with written data, leaving small files beside it.
i=0
while [ $i -lt "$DATA_GB" ]; do
	dd if=/dev/urandom of="$MNT/f$i" bs=1M count=$((FILE_GB * 1024)) oflag=direct status=none
	mkdir "$EXP/d$i"
	(cd "$EXP/d$i" && seq "$SMALL" | xargs touch)
	i=$((i + 1))
done
snapshot "after filling"
log "slab: $(awk '/^(SReclaimable|SUnreclaim):/ { printf "%s %d MiB  ", $1, $2 / 1024 }' /proc/meminfo)"

# Keep writing new files in the background, as the clients do.
touch /run/repro-load
w=0
while [ $w -lt "$WRITERS" ]; do
	(
		n=0
		while [ -f /run/repro-load ]; do
			dd if=/dev/zero of="$MNT/w$w.$n" bs=1M count=1024 oflag=direct status=none
			rm -f "$MNT/w$w.$((n - 1))"
			n=$((n + 1))
		done
	) &
	w=$((w + 1))
done
ok=0
total=0
end=$(($(date +%s) + LOAD_MIN * 60))
while [ "$(date +%s)" -lt "$end" ]; do
	sleep 30
	[ "$MODE" = drop ] && { sync; echo 1 > /proc/sys/vm/drop_caches; }
	dmesg -C
	insmod "$HERE/order7.ko" order=7 tries=1 2>/dev/null || true
	total=$((total + 1))
	dmesg | grep -q '1 of 1 allocations succeeded' && ok=$((ok + 1))
	dmesg | grep -m1 'page allocation failure' || true
done
snapshot "under load"
rm -f /run/repro-load
wait
log "allocations during the load: $ok of $total succeeded"


# Put things back.
umount "$MNT"
exportfs -u 127.0.0.1:"$EXP"
systemctl stop nfs-server
umount "$EXP"
[ "$FRAG" -gt 0 ] && rmmod frag
sysctl -q vm.min_free_kbytes="$MINFREE0" vm.compaction_proactiveness="$PROACT0"
[ "$MODE" = direct ] && { echo 0 > /sys/kernel/debug/nfsd/io_cache_read; echo 0 > /sys/kernel/debug/nfsd/io_cache_write; }
log done
