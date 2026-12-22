#!/bin/sh
# Server side of el96.yml, run as root in the guest booted on the rebuilt
# kernel.  The client is the runner, which mounts over a forwarded port.
#   setup          XFS on a direct-I/O loop device, exported, with a 12 GiB
#                  file written out and a 12 GiB sparse one
#   start MODE     drop caches, set io_cache_read, sample every second
#   stop TAG       stop sampling, print the samples and a summary, then
#                  try an order-7 dma_alloc_coherent 20 times
#   frag           pin scattered unmovable pages (frag.ko pct=85)
#   unfrag         rmmod frag
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
EXP=/srv/x
D=/sys/kernel/debug/nfsd
GB=${GB:-12}

normal_ge7() {
	awk '$4 == "Normal" { n = 0; for (i = 12; i <= NF; i++) n += $i; print n }' /proc/buddyinfo
}

case $1 in
setup)
	uname -r
	mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug
	modprobe nfsd
	ls $D
	(cd "$HERE" && make -s)
	truncate -s $((GB * 2 + 6))G /var/tmp/disk
	losetup --direct-io=on -f --show /var/tmp/disk > /var/tmp/loopdev
	mkfs.xfs -f -q $(cat /var/tmp/loopdev)
	mkdir -p $EXP
	mount $(cat /var/tmp/loopdev) $EXP
	chmod 1777 $EXP
	dd if=/dev/zero of=$EXP/full bs=1M count=$((GB * 1024)) oflag=direct status=none
	truncate -s ${GB}G $EXP/sparse
	xfs_bmap $EXP/sparse | head -3
	systemctl start nfs-server
	# insecure: the forwarded connections arrive from an unprivileged port.
	exportfs -o rw,sync,no_root_squash,no_subtree_check,insecure,fsid=7 '*':$EXP
	cat $D/io_cache_read $D/io_cache_write
	;;
start)
	echo "$2" > $D/io_cache_read
	sync; echo 3 > /proc/sys/vm/drop_caches
	rm -f /var/tmp/samples
	(
		while [ ! -f /var/tmp/stop ]; do
			echo "$(date +%s) $(awk '/^Cached:/ { printf "%d", $2 / 1024 }' /proc/meminfo) $(normal_ge7)"
			sleep 1
		done > /var/tmp/samples
	) </dev/null >/dev/null 2>&1 &
	echo $! > /var/tmp/sampler.pid
	rm -f /var/tmp/stop
	echo "io_cache_read=$(cat $D/io_cache_read) Cached $(awk '/^Cached:/ { printf "%d", $2 / 1024 }' /proc/meminfo) MiB order>=7 $(normal_ge7)"
	;;
stop)
	touch /var/tmp/stop
	while kill -0 $(cat /var/tmp/sampler.pid) 2>/dev/null; do sleep 1; done
	rm -f /var/tmp/stop
	cp /var/tmp/samples /var/tmp/samples.$2
	awk -v tag="$2" '
		NR == 1 { t0 = $1; minb = $3 }
		{ if ($2 > maxc) maxc = $2; if ($3 < minb) minb = $3; last = $0 }
		END { printf "SUMMARY %s: %d s, Cached max %d MiB, order>=7 free blocks min %d, last [%s]\n", tag, $1 - t0, maxc, minb, last }
	' /var/tmp/samples
	# Every 10th sample, to show the course.
	awk 'NR % 10 == 1 { printf "  t+%ds Cached %d MiB order>=7 %d\n", NR - 1, $2, $3 }' /var/tmp/samples
	dmesg -C
	insmod "$HERE/order7.ko" order=7 tries=20 dma=1 2>/dev/null || true
	dmesg | grep -E 'order7:|page allocation failure' | sed "s/^/  $2 /" | head -4
	;;
frag)
	dmesg -C
	insmod "$HERE/frag.ko" pct=85
	dmesg | grep frag:
	;;
unfrag)
	rmmod frag
	;;
esac
