# Become the active node, in the order Pacemaker would do it.
drbdadm primary r0
vgchange -q -ay t
mount /dev/t/a /srv/a
systemctl start nfs-server
exportfs -o rw,sync,no_root_squash,fsid=9 '*':/srv/a
