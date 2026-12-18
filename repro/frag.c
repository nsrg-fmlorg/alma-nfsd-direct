// SPDX-License-Identifier: GPL-2.0
/*
 * Stand in for months of uptime.  On a server that has run for a long
 * time, unmovable kernel pages (slab, page tables, network buffers) end up
 * scattered across memory, and compaction cannot build a large block
 * around them.  A freshly booted machine has no such scatter, so a
 * high-order allocation there succeeds however full the page cache is.
 *
 * On load, take "pct" percent of free memory as single unmovable pages,
 * keep one page in every "stride" by physical address, and give the rest
 * back.  The kept pages stay pinned until the module is removed.
 */
#include <linux/module.h>
#include <linux/gfp.h>
#include <linux/mm.h>
#include <linux/list.h>

static unsigned int pct = 85;
module_param(pct, uint, 0444);
static unsigned int stride = 64;
module_param(stride, uint, 0444);

static LIST_HEAD(kept);
static unsigned long nkept;

static int __init frag_init(void)
{
	unsigned long want = si_mem_available() * pct / 100, got = 0;
	LIST_HEAD(all);
	struct page *p, *n;

	while (got < want) {
		p = alloc_page(GFP_KERNEL | __GFP_NOWARN | __GFP_NORETRY);
		if (!p)
			break;
		list_add(&p->lru, &all);
		got++;
		cond_resched();
	}
	list_for_each_entry_safe(p, n, &all, lru) {
		list_del(&p->lru);
		if (page_to_pfn(p) % stride == 0) {
			list_add(&p->lru, &kept);
			nkept++;
		} else {
			__free_page(p);
		}
	}
	pr_info("frag: took %lu pages, kept %lu (one in %u)\n",
		got, nkept, stride);
	return 0;
}

static void __exit frag_exit(void)
{
	struct page *p, *n;

	list_for_each_entry_safe(p, n, &kept, lru) {
		list_del(&p->lru);
		__free_page(p);
	}
}
module_init(frag_init);
module_exit(frag_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Pin scattered unmovable pages to mimic long uptime");
