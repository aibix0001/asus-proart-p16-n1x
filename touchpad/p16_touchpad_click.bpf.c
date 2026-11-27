// SPDX-License-Identifier: GPL-2.0
/*
 * HID-BPF click filter for the ASUS ProArt P16 PixArt 093A:4F01 haptic touchpad.
 *
 * The pad's firmware clicks at ~150 g even at its firmest setting, and a fast
 * slide can spike past that, which turns the slide into a drag (text selection).
 * This filter passes the firmware's button bit through only once the pad's
 * force reading reaches press_g, and only if the finger isn't moving fast at
 * that moment. Once pressed, the click holds until the firmware releases it,
 * so click-and-drag keeps working.
 *
 * Haptics: the loader mutes the pad's own pulse (it would fire at ~150 g), and
 * this filter plays the pad's "press" waveform when its click starts and
 * "release" when it ends, through output report 0x45 from a bpf_wq worker
 * (output reports are sleepable and can't be sent from the event hook).
 *
 * Report layout (0x54 touchpad, 0x55 vendor twin), from the descriptor:
 *   [1] bit 0 button, bits 4-7 contact count   [4..5] force, grams (0..1000)
 *   [6] contact 0 flags   [7..8] X   [9..10] Y   [11..12] contact 0 pressure
 */
#include "vmlinux.h"
#include <bpf/bpf_helpers.h>
#include <bpf/bpf_tracing.h>

#define REPORT_LEN 13
#define HAPTIC_REPORT 0x45

#define PEND_PRESS 1
#define PEND_RELEASE 2

const volatile __u16 press_g = 260;  /* force needed to start a click */
const volatile __u16 move_max = 15;  /* max X/Y change per report at click start (~0.5 mm) */
const volatile __u8 haptic_level = 4;  /* manual trigger intensity 0..4, 0 = no pulses */
const volatile __u8 wf_press = 5;      /* manual-trigger slots 3..7 (report 0x35); 5 felt strongest */
const volatile __u8 wf_release = 5;
const volatile __u8 wf_press2 = 0;     /* optional second waveform right after wf_press, 0 = none */

struct haptic_work {
	struct bpf_wq wq;
};

struct {
	__uint(type, BPF_MAP_TYPE_ARRAY);
	__uint(max_entries, 1);
	__type(key, int);
	__type(value, struct haptic_work);
} haptic_map SEC(".maps");

/* One device per loaded instance, so plain globals hold the state. */
__u8 pressed;
__u16 last_x, last_y;
__u8 have_last;
__u32 dev_id;
__u32 pending;
__u8 wq_ready;
__u32 clicks;    /* diagnostics: click starts seen */
int wq_err;      /* diagnostics: last bpf_wq_init/set_callback error */
int out_err;     /* diagnostics: last output report result */

static __u16 le16(const __u8 *p) { return p[0] | (p[1] << 8); }
static __u16 absdiff(__u16 a, __u16 b) { return a > b ? a - b : b - a; }

static void play(struct hid_bpf_ctx *ctx, __u8 waveform)
{
	__u8 buf[3] = { HAPTIC_REPORT, waveform, haptic_level };

	out_err = hid_bpf_hw_output_report(ctx, buf, sizeof(buf));
}

static int haptic_cb(void *map, int *key, void *value)
{
	__u32 todo = __sync_fetch_and_and(&pending, 0);
	struct hid_bpf_ctx *ctx = hid_bpf_allocate_context(dev_id);

	if (!ctx)
		return 0;
	if (todo & PEND_PRESS) {
		play(ctx, wf_press);
		if (wf_press2)
			play(ctx, wf_press2);
	}
	if (todo & PEND_RELEASE)
		play(ctx, wf_release);
	hid_bpf_release_context(ctx);
	return 0;
}

static void queue_pulse(__u32 what)
{
	int key = 0;
	struct haptic_work *w;

	if (!haptic_level)
		return;
	w = bpf_map_lookup_elem(&haptic_map, &key);
	if (!w)
		return;
	if (!wq_ready) {
		wq_err = bpf_wq_init(&w->wq, &haptic_map, 0);
		if (!wq_err)
			wq_err = bpf_wq_set_callback(&w->wq, haptic_cb, 0);
		if (wq_err)
			return;
		wq_ready = 1;
	}
	__sync_fetch_and_or(&pending, what);
	bpf_wq_start(&w->wq, 0);
}

SEC("struct_ops/hid_device_event")
int BPF_PROG(p16_click_event, struct hid_bpf_ctx *hctx, enum hid_report_type type, __u64 source)
{
	__u8 *d = hid_bpf_get_data(hctx, 0, REPORT_LEN);

	if (!d || (d[0] != 0x54 && d[0] != 0x55))
		return 0;

	__u8 fw_btn = d[1] & 1;
	__u16 force = le16(&d[4]);
	__u8 touching = d[6] & 1;
	__u16 x = le16(&d[7]), y = le16(&d[9]);
	__u8 moving = have_last && (absdiff(x, last_x) > move_max || absdiff(y, last_y) > move_max);

	dev_id = hctx->hid->id;

	if (pressed && !fw_btn) {
		pressed = 0;
		queue_pulse(PEND_RELEASE);
	} else if (!pressed && fw_btn && force >= press_g && !moving) {
		pressed = 1;
		clicks++;
		queue_pulse(PEND_PRESS);
	}

	have_last = touching;
	last_x = x;
	last_y = y;

	d[1] = (d[1] & ~1) | pressed;
	return 0;
}

SEC(".struct_ops.link")
struct hid_bpf_ops p16_touchpad_click = {
	.hid_device_event = (void *)p16_click_event,
};

char _license[] SEC("license") = "GPL";
