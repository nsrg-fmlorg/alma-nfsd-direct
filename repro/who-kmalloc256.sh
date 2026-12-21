#!/bin/sh
# Who allocates kmalloc-256 on this host?  Read-only: traces 60 seconds of
# kmalloc calls served from kmalloc-256 and prints the commonest call
# stacks.
# Needs: perf (dnf install perf).  Run as root on a 10G host and a 25G host
# and compare.  Output: ./kmalloc256-<host>.txt
set -eu
SEC=${SEC:-60}
OUT=kmalloc256-$(hostname -s).txt
D=$(mktemp -d /var/tmp/k256.XXXXXX)
perf record -q -o "$D/perf.data" -a -g \
	-e kmem:kmalloc --filter 'bytes_alloc == 256' -- sleep "$SEC"
{
	echo "# $(hostname -s) $(uname -r) $(date -Is) ${SEC}s"
	grep -E '^(kmalloc-256|dentry) ' /proc/slabinfo
	perf report -q -i "$D/perf.data" --stdio --no-children \
		--sort sym -g caller,0.5,callee --percent-limit 2 | head -200
} > "$OUT"
rm -rf "${D:?}"
echo "wrote $OUT"
