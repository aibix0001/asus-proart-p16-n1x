all: p16-touchpad-click

vmlinux.h:
	bpftool btf dump file /sys/kernel/btf/vmlinux format c > $@

p16_touchpad_click.bpf.o: p16_touchpad_click.bpf.c vmlinux.h
	clang -O2 -g -Wno-missing-declarations -target bpf -c $< -o $@

p16_touchpad_click.skel.h: p16_touchpad_click.bpf.o
	bpftool gen skeleton $< > $@

p16-touchpad-click: p16-touchpad-click.c p16_touchpad_click.skel.h
	cc -O2 -Wall -o $@ $< -lbpf

clean:
	rm -f vmlinux.h *.o *.skel.h p16-touchpad-click

.PHONY: all clean
