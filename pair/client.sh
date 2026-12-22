# client.sh server write|read name: 512MB over the wire, from the other node.
mount -t nfs -o vers=4.2 $1:/srv/a /mnt/a
if [ $2 = write ]; then
	dd if=/dev/urandom of=/mnt/a/$3 bs=1M count=512 conv=fsync status=none
	umount /mnt/a; echo 3 > /proc/sys/vm/drop_caches
	mount -t nfs -o vers=4.2 $1:/srv/a /mnt/a
fi
sha256sum /mnt/a/$3 | cut -d' ' -f1
umount /mnt/a
