#!/bin/sh
# Who keeps kmalloc-256 objects?  Read-only.  who-kmalloc256.sh counted
# who allocates; on the hosts compared the allocators were the same, so
# this one looks at what survives: it traces kmalloc (256-byte bucket)
# and kfree for SEC seconds and prints the call stacks of objects that
# were allocated and never freed within the window.
# Needs: perf.  Output: ./keep256-<host>.txt
set -eu
SEC=${SEC:-300}
OUT=keep256-$(hostname -s).txt
D=$(mktemp -d /var/tmp/k256.XXXXXX)
perf record -q -o "$D/perf.data" -a \
	-e kmem:kmalloc --filter 'bytes_alloc == 256' -g \
	-e kmem:kfree -- sleep "$SEC"
{
	echo "# $(hostname -s) $(uname -r) $(date -Is) ${SEC}s"
	grep -E '^(kmalloc-256|dentry) ' /proc/slabinfo
	perf script -i "$D/perf.data" -F event,trace,ip,sym 2>/dev/null | awk '
	function flush() { if (cur != "") stk[cur] = st; cur = ""; st = "" }
	/kmem:kmalloc:/ { flush(); match($0, /ptr=0x[0-9a-f]+/);
		cur = substr($0, RSTART+4, RLENGTH-4); n = 0; next }
	/kmem:kfree:/ { flush(); match($0, /ptr=0x[0-9a-f]+/);
		delete stk[substr($0, RSTART+4, RLENGTH-4)]; next }
	cur != "" && NF { if (n < 6 && $2 !~ /^(kmalloc|__kmalloc)/) { st = st " < " $2; n++ } next }
	!NF { flush() }
	END { flush(); for (p in stk) c[stk[p]]++;
		for (s in c) printf "%8d%s\n", c[s], s }' | sort -rn | head -40
} > "$OUT"
rm -rf "${D:?}"
echo "wrote $OUT"
