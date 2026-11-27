# Wi-Fi: MT7925 uplink stalls

## Symptom

The link stays associated with a good signal and the driver counts no failed transmissions, but traffic stops for seconds to a minute. Over two hours that was 10–30 % ping loss to the router, and downloads that received 0 bytes. It happened on Omarchy 7.3 and Ubuntu 7.0.14 alike, with firmware 20260605 and 20260813, against a MikroTik hAP ax2 (5 GHz, HE80).

## Cause

- Only the **uplink** on **TID 0** was lost. Pings from another host arrived and were answered, but the replies never arrived. Parallel pings on TID 1, 5 and 7 lost nothing in the same seconds.
- The AP deleted the laptop's TX block-ack session with **DELBA reason 38** about 0.1 s after every ADDBA handshake, and the driver set it up again at once: 483 sessions in 145 s.
- The hardware numbers the data frames itself. Its per-TID counter is visible in the TX status reports. The loop ran exactly while that counter was **2048 or higher**. A flood ping that moves the counter reproduces it on demand: 43–47 % loss above 2048, 0 % below.
- The ADDBA request's starting sequence number was wrong. mac80211 fills it from its own counter, which stands still under hardware numbering. The driver also marks the request `MT_TX_ADDBA`, and the firmware then rewrites the number with a wrong one.

## Fix

`ubuntu/kernel/patches/9002-…` (7.0) and `ubuntu/kernel-matrix/wifi-fix-edit.py` (7.3+) stop marking ADDBA requests. They put the hardware's last reported sequence number + 1 into the request's starting sequence number. With the fix, the counter walked 923 → 3927 → wrap → 1327 with forced session restarts at 0 % loss. A 12-minute soak with default settings (PMF, power save and runtime PM on) lost 1 of 711 pings, with no gap over 2.5 s. It has been in daily use since 15 Nov 2026.

Ruled out on the way: 802.11 power save, mt76 runtime PM and deep sleep, PMF.

## Do you have it?

```bash
sudo cat /sys/kernel/debug/ieee80211/phy*/netdev:wl*/stations/*/agg_status
```

Run it twice a few seconds apart. If the TX dialog token (`DTKN`) for TID 0 keeps counting up, sessions are being re-created. `ubuntu/kernel-matrix/wifi-test.sh` runs the counter walk as a test.

Mainline (7.4-rc) still has the same code. The fix is written up as a patch for the mt76 maintainers, see [upstream](upstream.md).
