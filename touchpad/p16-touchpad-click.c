// SPDX-License-Identifier: GPL-2.0
/*
 * Loader for the P16 touchpad click filter.
 *
 *   p16-touchpad-click load [HID_ID|auto [PRESS_G [MOVE_MAX [HAPTIC [WF_PRESS [WF_RELEASE [WF_PRESS2]]]]]]]
 *                                                    attach and pin the filter (replaces a running one)
 *   p16-touchpad-click unload [HID_ID|auto]          remove it, restore firmware haptics
 *
 * HID_ID is the hex number after the last dot in /sys/bus/hid/devices/0018:093A:4F01.XXXX;
 * "auto" or omitted looks it up (it can change between boots). The pinned link keeps the
 * filter attached after this process exits.
 *
 * Both commands also set the pad's feature reports (they can't be read back on
 * this pad, and are lost on power cycle): click force 3 (firmest), and the
 * firmware's own haptic intensity 0 while the filter plays the pulses, 100 without it.
 */
#include <errno.h>
#include <fcntl.h>
#include <glob.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <linux/hidraw.h>
#include <bpf/libbpf.h>
#include "p16_touchpad_click.skel.h"

#define PIN "/sys/fs/bpf/p16-touchpad-click"
/* bpf_wq_init refuses (-EPERM) unless user space holds the map; a bpffs pin does. */
#define PIN_WQ "/sys/fs/bpf/p16-touchpad-click-wq"
#define FEAT_CLICK_FORCE 0x0e /* Digitizer 0xB0 Button Press Threshold, 1..3 */
#define FEAT_HAPTIC_INTENSITY 0x09 /* Haptics 0x23 Intensity, 0..100 */

/* Write the pad's click force and firmware haptic intensity through its hidraw node. */
static int set_features(unsigned int hid_id, unsigned char intensity)
{
	char pattern[96];
	glob_t g;
	int fd, ret = -1;

	snprintf(pattern, sizeof(pattern), "/sys/bus/hid/devices/*.%04X/hidraw/hidraw*", hid_id);
	if (glob(pattern, 0, NULL, &g) || g.gl_pathc != 1) {
		fprintf(stderr, "no single hidraw node for hid %04X\n", hid_id);
		return -1;
	}
	char node[64];
	snprintf(node, sizeof(node), "/dev/%s", strrchr(g.gl_pathv[0], '/') + 1);
	globfree(&g);

	fd = open(node, O_RDWR);
	if (fd < 0) {
		perror(node);
		return -1;
	}
	unsigned char force[2] = { FEAT_CLICK_FORCE, 3 }, haptic[2] = { FEAT_HAPTIC_INTENSITY, intensity };
	if (ioctl(fd, HIDIOCSFEATURE(2), force) < 0 || ioctl(fd, HIDIOCSFEATURE(2), haptic) < 0)
		perror("set feature");
	else
		ret = 0;
	close(fd);
	return ret;
}

/* HID id of the touchpad, from the sysfs name 0018:093A:4F01.XXXX; 0 if absent. */
static unsigned int find_hid_id(const char *arg)
{
	glob_t g;
	unsigned int id = 0;

	if (arg && strcmp(arg, "auto"))
		return strtoul(arg, NULL, 16);
	if (!glob("/sys/bus/hid/devices/*:093A:4F01.*", 0, NULL, &g) && g.gl_pathc == 1)
		id = strtoul(strrchr(g.gl_pathv[0], '.') + 1, NULL, 16);
	globfree(&g);
	if (!id)
		fprintf(stderr, "touchpad 093A:4F01 not found\n");
	return id;
}

int main(int argc, char **argv)
{
	if (argc >= 2 && argc <= 3 && !strcmp(argv[1], "unload")) {
		unsigned int hid_id = find_hid_id(argc == 3 ? argv[2] : NULL);

		if (unlink(PIN) && errno != ENOENT) {
			perror(PIN);
			return 1;
		}
		unlink(PIN_WQ);
		return hid_id && !set_features(hid_id, 100) ? 0 : 1;
	}
	if (argc < 2 || argc > 9 || strcmp(argv[1], "load")) {
		fprintf(stderr, "usage: %s load [HID_ID|auto [PRESS_G [MOVE_MAX [HAPTIC [WF_PRESS [WF_RELEASE [WF_PRESS2]]]]]]]\n"
			"       %s unload [HID_ID|auto]\n", argv[0], argv[0]);
		return 2;
	}
	unsigned int hid_id = find_hid_id(argc > 2 ? argv[2] : NULL);
	if (!hid_id)
		return 1;

	struct p16_touchpad_click_bpf *skel = p16_touchpad_click_bpf__open();
	if (!skel) {
		perror("open");
		return 1;
	}
	skel->struct_ops.p16_touchpad_click->hid_id = hid_id;
	if (argc > 3)
		skel->rodata->press_g = atoi(argv[3]);
	if (argc > 4)
		skel->rodata->move_max = atoi(argv[4]);
	if (argc > 5)
		skel->rodata->haptic_level = atoi(argv[5]);
	if (argc > 6)
		skel->rodata->wf_press = atoi(argv[6]);
	if (argc > 7)
		skel->rodata->wf_release = atoi(argv[7]);
	if (argc > 8)
		skel->rodata->wf_press2 = atoi(argv[8]);

	int err = p16_touchpad_click_bpf__load(skel);
	if (err) {
		fprintf(stderr, "load failed: %d\n", err);
		return 1;
	}
	struct bpf_link *link = bpf_map__attach_struct_ops(skel->maps.p16_touchpad_click);
	if (!link) {
		perror("attach");
		return 1;
	}
	unlink(PIN); /* replace an older instance */
	unlink(PIN_WQ);
	if (bpf_map__pin(skel->maps.haptic_map, PIN_WQ)) {
		perror("pin wq map");
		return 1;
	}
	if (bpf_link__pin(link, PIN)) {
		perror("pin");
		return 1;
	}
	/* Firmware pulse off only when the filter plays its own. */
	if (set_features(hid_id, skel->rodata->haptic_level ? 0 : 100))
		return 1;
	printf("attached to hid %04X: press %u g, move max %u, haptic %u, waveforms press %u+%u release %u\n",
	       hid_id, skel->rodata->press_g, skel->rodata->move_max, skel->rodata->haptic_level,
	       skel->rodata->wf_press, skel->rodata->wf_press2, skel->rodata->wf_release);
	return 0;
}
