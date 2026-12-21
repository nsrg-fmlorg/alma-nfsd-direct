// SPDX-License-Identifier: GPL-2.0
/*
 * Try the allocation megaraid_sas makes for a storcli ioctl: physically
 * contiguous memory of a given order with GFP_KERNEL.  Each load makes
 * "tries" attempts, frees what it got, reports, and refuses to stay loaded,
 * so "insmod order7.ko" can simply be run again.
 */
#include <linux/module.h>
#include <linux/gfp.h>
#include <linux/dma-mapping.h>
#include <linux/platform_device.h>

static unsigned int order = 7;
module_param(order, uint, 0444);
static unsigned int tries = 20;
module_param(tries, uint, 0444);
/*
 * dma=1: allocate the way megaraid_sas does, with dma_alloc_coherent() on
 * a device with a 64-bit coherent mask, so a cma= reservation is used.
 */
static bool dma;
module_param(dma, bool, 0444);

static int __init order7_init(void)
{
	unsigned int i, ok = 0;
	struct platform_device *pd = NULL;

	if (dma) {
		pd = platform_device_register_simple("order7", -1, NULL, 0);
		if (IS_ERR(pd))
			return PTR_ERR(pd);
		if (dma_coerce_mask_and_coherent(&pd->dev, DMA_BIT_MASK(64))) {
			platform_device_unregister(pd);
			return -EIO;
		}
	}

	for (i = 0; i < tries; i++) {
		/* Warn on the first failure only, as the driver would once. */
		gfp_t gfp = GFP_KERNEL | (i ? __GFP_NOWARN : 0);

		if (pd) {
			size_t sz = PAGE_SIZE << order;
			dma_addr_t h;
			void *v = dma_alloc_coherent(&pd->dev, sz, &h, gfp);

			if (v) {
				if (!ok)
					pr_info("order7: first dma buffer at %pad\n", &h);
				ok++;
				dma_free_coherent(&pd->dev, sz, v, h);
			}
		} else {
			struct page *p = alloc_pages(gfp, order);

			if (p) {
				ok++;
				__free_pages(p, order);
			}
		}
	}
	if (pd)
		platform_device_unregister(pd);
	pr_info("order7: order %u%s: %u of %u allocations succeeded\n",
		order, pd ? " dma" : "", ok, tries);
	return -EAGAIN;
}
module_init(order7_init);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Try high-order GFP_KERNEL allocations");
