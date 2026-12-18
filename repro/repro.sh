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
#   DATA_GB=n  data written and read back (default: twice the RAM)
#   SMALL=n    small files made on the server next to each 1 GiB file
#              (default 200000).  An archive holds many files, and the XFS
#              inodes and dentries they leave in slab are what cannot be
#              moved when the kernel tries to make room for a large block.
set -eu

DEV=${1:?usage: sh repro.sh DEV [MODE]}
MODE=${2:-stock}
HERE=$(cd "$(dirname "$0")" && pwd)
EXP=/srv/repro-export
MNT=/mnt/repro-nfs
RAM_GB=$(awk '/^MemTotal/ { printf "%d", $2 / 1048576 + 1 }' /proc/meminfo)
DATA_GB=${DATA_GB:-$((RAM_GB * 2))}
FILE_GB=1
SMALL=${SMALL:-200000}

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

[ -f "$HERE/order7.ko" ] || make -s -C "$HERE"

log "kernel $(uname -r), RAM ${RAM_GB} GiB, data ${DATA_GB} GiB, mode $MODE"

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

# Archive traffic: write the files, then read them all back.
i=0
while [ $i -lt "$DATA_GB" ]; do
	dd if=/dev/urandom of="$MNT/f$i" bs=1M count=$((FILE_GB * 1024)) oflag=direct status=none
	mkdir "$EXP/d$i"
	(cd "$EXP/d$i" && seq "$SMALL" | xargs touch)
	i=$((i + 1))
done
snapshot "after writing"
log "slab: $(awk '/^(SReclaimable|SUnreclaim):/ { printf "%s %d MiB  ", $1, $2 / 1024 }' /proc/meminfo)"
i=0
while [ $i -lt "$DATA_GB" ]; do
	dd if="$MNT/f$i" of=/dev/null bs=1M iflag=direct status=none
	i=$((i + 1))
done
snapshot "after reading"

[ "$MODE" = drop ] && { sync; echo 1 > /proc/sys/vm/drop_caches; snapshot "after drop_caches"; }
try_alloc

# Put things back.
umount "$MNT"
exportfs -u 127.0.0.1:"$EXP"
systemctl stop nfs-server
umount "$EXP"
sysctl -q vm.min_free_kbytes="$MINFREE0" vm.compaction_proactiveness="$PROACT0"
[ "$MODE" = direct ] && { echo 0 > /sys/kernel/debug/nfsd/io_cache_read; echo 0 > /sys/kernel/debug/nfsd/io_cache_write; }
log done
