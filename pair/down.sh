exportfs -u '*':/srv/a
systemctl stop nfs-server
umount /srv/a
vgchange -q -an t
drbdadm secondary r0
