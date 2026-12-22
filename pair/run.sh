#!/bin/bash
# On the runner, in $W, after prep.sh has run in the single VM.
set -eux
cd $W
O="-q -i key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o ServerAliveInterval=30"
A="ssh $O -p 2301 root@127.0.0.1"; B="ssh $O -p 2302 root@127.0.0.1"
OLD=5.14.0-570.23.1.el9_6.x86_64; NEW=5.14.0-570.23.1.nfsddirect1.el9.x86_64
$S poweroff || true
for i in $(seq 60); do pgrep -x qemu-system-x86 || break; sleep 1; done
for n in 1 2; do
	qemu-img create -q -f qcow2 -b disk.qcow2 -F qcow2 n$n.qcow2
	qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -m 5120 -daemonize -display none \
		-serial file:n$n.log -drive file=n$n.qcow2,if=virtio \
		-drive file=seed.iso,if=virtio,format=raw,readonly=on \
		-nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:230$n-:22 \
		-nic socket,mcast=230.0.0.1:12399,model=virtio-net-pci,mac=52:54:00:09:00:0$n
done
wait_for() { # wait_for "$A" kernel
	for i in $(seq 60); do $1 "uname -r | grep -qx $2" && return 0; sleep 5; done
	return 1
}
boot() { # boot "$A" a kernel
	$1 "grubby --set-default /boot/vmlinuz-$3 && sync"
	$1 'systemctl reboot' || true
	sleep 15
	wait_for "$1" $3
	$1 "sh -eux /root/rpms/node.sh $2"
}
synced() {
	for i in $(seq 90); do
		$A 'drbdadm status r0' | tee st
		grep -q 'peer-disk:UpToDate' st && ! grep -q 'replication:Sync' st && return 0
		sleep 2
	done
	return 1
}
same() { [ -n "$1" ] && [ "$1" = "$2" ]; }
for i in $(seq 60); do $A true && $B true && break; sleep 5; done

echo "== both nodes on the stock kernel"
boot "$A" a $OLD; boot "$B" b $OLD
for h in "$A" "$B"; do $h 'drbdadm create-md --force r0 && drbdadm up r0'; done
sleep 3
$A 'drbdadm primary --force r0; pvcreate -q /dev/drbd0; vgcreate -q t /dev/drbd0; lvcreate -q -y -n a -l 100%FREE t; mkfs.xfs -q /dev/t/a; vgchange -an t; drbdadm secondary r0'
$A 'sh -eux /root/rpms/up.sh'
synced
s1=$($B 'sh /root/rpms/client.sh 10.9.0.1 write f1')

echo "== standby b goes to the new kernel while a keeps writing"
$B 'drbdadm down r0'
$A 'dd if=/dev/urandom of=/srv/a/f2 bs=1M count=512 conv=fsync status=none'
s2=$($A 'sha256sum /srv/a/f2 | cut -d" " -f1')
boot "$B" b $NEW
$B 'drbdadm up r0'
synced
s3=$($B 'sh /root/rpms/client.sh 10.9.0.1 write f3')

echo "== fail over to b, new kernel, direct I/O; a is the client on the stock kernel"
$A 'sh -eux /root/rpms/down.sh'
$B 'sh -eux /root/rpms/up.sh; cat /sys/kernel/debug/nfsd/io_cache_read /sys/kernel/debug/nfsd/io_cache_write'
same "$s1" "$($A 'sh /root/rpms/client.sh 10.9.0.2 read f1')"
same "$s2" "$($A 'sh /root/rpms/client.sh 10.9.0.2 read f2')"
same "$s3" "$($A 'sh /root/rpms/client.sh 10.9.0.2 read f3')"
s4=$($A 'sh /root/rpms/client.sh 10.9.0.2 write f4')
synced

echo "== back to a, still on the stock kernel"
$B 'sh -eux /root/rpms/down.sh'
$A 'sh -eux /root/rpms/up.sh'
same "$s4" "$($B 'sh /root/rpms/client.sh 10.9.0.1 read f4')"

echo "== both on the new kernel; the active node b dies and a takes over"
$A 'sh -eux /root/rpms/down.sh'
$B 'sh -eux /root/rpms/up.sh'
boot "$A" a $NEW
$A 'drbdadm up r0'
synced
s5=$($A 'sh /root/rpms/client.sh 10.9.0.2 write f5')
$B 'echo b > /proc/sysrq-trigger' || true
sleep 5
$A 'drbdadm status r0; sh -eux /root/rpms/up.sh'
same "$s5" "$($A 'sh /root/rpms/client.sh 10.9.0.1 read f5')"
wait_for "$B" $NEW
$B 'sh -eux /root/rpms/node.sh b; drbdadm up r0'
synced

echo "== compare the two disks block by block"
$A 'drbdadm verify r0'
sleep 5
for i in $(seq 90); do $A 'drbdadm status r0' | grep -q VerifyS || break; sleep 2; done
$A 'drbdsetup status r0 --verbose --statistics' | tee st
grep -o 'out-of-sync:[0-9]*' st | sort -u
! grep -E 'out-of-sync:[1-9]' st
$A 'dmesg | grep -iE "Online verify"'
for h in "$A" "$B"; do
	! $h 'dmesg | grep -vE "hw-vuln|RETBleed" | grep -E "BUG:|WARNING:|Oops|Call Trace"'
done
echo PAIR OK
