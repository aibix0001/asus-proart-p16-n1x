/*
 * touchpad-scroll-factor -- scale touchpad (two-finger) scroll in gnome-shell
 * without touching pointer speed.
 *
 * GNOME has one touchpad speed knob and it only drives pointer acceleration;
 * neither mutter nor libinput has a scroll-speed setting, and Ubuntu builds
 * libinput without the Lua plugin system that could otherwise do this.
 *
 * mutter reads finger-scroll deltas from the dynamic symbol
 * libinput_event_pointer_get_scroll_value(). Preloaded into gnome-shell, this
 * library interposes that symbol and multiplies the result for
 * LIBINPUT_EVENT_POINTER_SCROLL_FINGER events only -- mouse wheels
 * (SCROLL_WHEEL) and TrackPoint button scrolling (SCROLL_CONTINUOUS) pass
 * through unchanged.
 *
 * Factor: a single number in ~/.config/touchpad-scroll-factor
 * (0 < f <= 10; '.' or ',' as decimal separator; missing or invalid
 * file = 1.0, no change). The file is
 * re-checked at most once per second while scrolling, so edits apply live --
 * no re-login. LD_PRELOAD is removed from the environment at load, so apps
 * that gnome-shell launches don't inherit the preload.
 *
 * Only mutter's input thread calls the wrapper, so the static state below
 * needs no locking.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <limits.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <time.h>

struct libinput_event;
struct libinput_event_pointer;

/* enum libinput_event_type value from libinput.h -- part of the stable ABI. */
#define LIBINPUT_EVENT_POINTER_SCROLL_FINGER 405

static double factor = 1.0;
static char path[PATH_MAX];
static locale_t c_locale;
static time_t last_check;
static struct timespec last_mtime;

static double (*real_get_scroll_value)(struct libinput_event_pointer *, int);
static struct libinput_event *(*get_base_event)(struct libinput_event_pointer *);
static int (*get_type)(struct libinput_event *);

static void reload_factor(void)
{
	struct timespec now;
	struct stat st;
	FILE *f;
	char buf[32], *end;
	double v;

	clock_gettime(CLOCK_MONOTONIC_COARSE, &now);
	if (now.tv_sec == last_check)
		return;
	last_check = now.tv_sec;

	if (stat(path, &st) != 0) {
		factor = 1.0;
		last_mtime = (struct timespec){0};
		return;
	}
	if (st.st_mtim.tv_sec == last_mtime.tv_sec &&
	    st.st_mtim.tv_nsec == last_mtime.tv_nsec)
		return;
	last_mtime = st.st_mtim;

	f = fopen(path, "r");
	if (!f)
		return;
	/*
	 * gnome-shell runs under the user's locale (de_DE: decimal comma), so
	 * plain strtod/fscanf would read "0.15" as 0 and fall back to 1.0 --
	 * the bug behind the first live-tuning attempt. Accept '.' and ',' and
	 * parse in the C locale.
	 */
	v = 0.0;
	if (fgets(buf, sizeof(buf), f)) {
		for (char *c = buf; *c; c++)
			if (*c == ',')
				*c = '.';
		v = strtod_l(buf, &end, c_locale);
		if (end == buf)
			v = 0.0;
	}
	factor = (v > 0.0 && v <= 10.0) ? v : 1.0;
	fclose(f);
}

__attribute__((constructor)) static void init(void)
{
	const char *home = getenv("HOME");

	unsetenv("LD_PRELOAD");
	c_locale = newlocale(LC_NUMERIC_MASK, "C", (locale_t)0);
	if (home && c_locale)
		snprintf(path, sizeof(path), "%s/.config/touchpad-scroll-factor", home);

	real_get_scroll_value = dlsym(RTLD_NEXT, "libinput_event_pointer_get_scroll_value");
	get_base_event = dlsym(RTLD_NEXT, "libinput_event_pointer_get_base_event");
	get_type = dlsym(RTLD_NEXT, "libinput_event_get_type");
}

double libinput_event_pointer_get_scroll_value(struct libinput_event_pointer *event, int axis)
{
	double v = real_get_scroll_value(event, axis);

	if (path[0] && get_base_event && get_type &&
	    get_type(get_base_event(event)) == LIBINPUT_EVENT_POINTER_SCROLL_FINGER) {
		reload_factor();
		v *= factor;
	}
	return v;
}
