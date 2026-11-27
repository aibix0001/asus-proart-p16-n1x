#!/usr/bin/env python3
"""Make PCI capability searches skip devices that are marked disconnected.

pciehp marks the devices below a slot as disconnected on a surprise removal, so that config
reads return at once: pci_read_config_*() check pci_dev_is_disconnected(). The capability
searches read through pci_bus_read_config_*() (PCI_FIND_NEXT_CAP / PCI_FIND_NEXT_EXT_CAP) and
so miss that check. When a Thunderbolt enclosure is pulled, pci_restore_state() during driver
unbind searches the capability lists of the vanished devices; every read goes to hardware that
is gone, takes very long and runs with interrupts off under pci_lock. Measured on the P16:
the removal takes 23-39 s and every CPU stalls for seconds.

Exact text edits to drivers/pci/pci.c; each anchor must occur exactly once.
Usage: pci-disconnected-edit.py <kernel tree>
"""
import sys
from pathlib import Path

p = Path(sys.argv[1]) / "drivers/pci/pci.c"
s = p.read_text()
CHECK = "\tif (pci_dev_is_disconnected(dev))\n\t\treturn 0;\n\n"


def edit(old, new):
    global s
    assert s.count(old) == 1, (old[:50], s.count(old))
    s = s.replace(old, new)


edit("""u8 pci_find_next_capability(struct pci_dev *dev, u8 pos, int cap)
{
""", """u8 pci_find_next_capability(struct pci_dev *dev, u8 pos, int cap)
{
""" + CHECK)
edit("""u8 pci_find_capability(struct pci_dev *dev, int cap)
{
	u8 pos;

""", """u8 pci_find_capability(struct pci_dev *dev, int cap)
{
	u8 pos;

""" + CHECK)
edit("""	if (dev->cfg_size <= PCI_CFG_SPACE_SIZE)
		return 0;

	return PCI_FIND_NEXT_EXT_CAP(pci_bus_read_config, start, cap,
				     NULL, dev->bus, dev->devfn);
""", """	if (dev->cfg_size <= PCI_CFG_SPACE_SIZE)
		return 0;

	/*
	 * The reads below bypass the check in pci_read_config_*(). A device
	 * that pciehp marked disconnected must not be read: the access goes
	 * to hardware that is gone and blocks with interrupts off.
	 */
	if (pci_dev_is_disconnected(dev))
		return 0;

	return PCI_FIND_NEXT_EXT_CAP(pci_bus_read_config, start, cap,
				     NULL, dev->bus, dev->devfn);
""")
p.write_text(s)
print("ok")
