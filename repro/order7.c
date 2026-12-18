// SPDX-License-Identifier: GPL-2.0
/*
 * Try the allocation megaraid_sas makes for a storcli ioctl: physically
 * contiguous memory of a given order with GFP_KERNEL.  Each load makes
 * "tries" attempts, frees what it got, reports, and refuses to stay loaded,
 * so "insmod order7.ko" can simply be run again.
 */
#include <linux/module.h>
#include <linux/gfp.h>

static unsigned int order = 7;
module_param(order, uint, 0444);
static unsigned int tries = 20;
module_param(tries, uint, 0444);

static int __init order7_init(void)
{
	unsigned int i, ok = 0;

	for (i = 0; i < tries; i++) {
		/* Warn on the first failure only, as the driver would once. */
		gfp_t gfp = GFP_KERNEL | (i ? __GFP_NOWARN : 0);
		struct page *p = alloc_pages(gfp, order);

		if (p) {
			ok++;
			__free_pages(p, order);
		}
	}
	pr_info("order7: order %u: %u of %u allocations succeeded\n",
		order, ok, tries);
	return -EAGAIN;
}
module_init(order7_init);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Try high-order GFP_KERNEL allocations");
