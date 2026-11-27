#!/usr/bin/env python3
"""Apply the mt7925 ADDBA fix to a 7.3+ mt76 tree by exact text edits.

The 7.0 patch does not apply to 7.3 and later (IEEE80211_MIN_ACTION_SIZE() takes an argument,
mt7925_mcu_uni_tx_ba() takes a vif). Every edit asserts that its anchor occurs exactly once.
Usage: wifi-fix-edit.py <kernel tree>
"""
import sys
from pathlib import Path

root = Path(sys.argv[1]) / "drivers/net/wireless/mediatek/mt76"


def edit(rel, old, new, within=None):
    p = root / rel
    s = p.read_text()
    scope = s
    start = 0
    if within:
        start = s.index(within)
        scope = s[start:]
        end = scope.index("\n}\n") + 3
        scope = scope[:end]
    assert scope.count(old) == 1, (rel, old[:40], scope.count(old))
    i = start + scope.index(old)
    p.write_text(s[:i] + new + s[i + len(old):])


edit("mt7925/mac.c",
     """	if (ieee80211_is_action(fc) &&
	    skb->len >= IEEE80211_MIN_ACTION_SIZE(action_code) &&
	    mgmt->u.action.category == WLAN_CATEGORY_BACK &&
	    mgmt->u.action.action_code == WLAN_ACTION_ADDBA_REQ)
		tid = MT_TX_ADDBA;
	else if (ieee80211_is_mgmt(hdr->frame_control))
""",
     """	/* ADDBA requests are not marked MT_TX_ADDBA: the firmware then rewrites
	 * their starting sequence number, and what it puts on air is wrong
	 * once the hardware's counter for the TID is 2048 or higher. The AP
	 * drops the session's frames as out of window and deletes the session
	 * (DELBA, reason 38), over and over, until the counter wraps.
	 * mt7925_ampdu_action() supplies the hardware's number instead.
	 */
	if (ieee80211_is_mgmt(hdr->frame_control))
""")
edit("mt7925/mac.c",
     "	struct ieee80211_mgmt *mgmt = (struct ieee80211_mgmt *)skb->data;\n", "",
     within="mt7925_mac_write_txwi_80211(")
edit("mt7925/mac.c",
     """	mlink = container_of(wcid, struct mt792x_link_sta, wcid);

	mt7925_mac_add_txs_skb(dev, wcid, pid, txs_data);
""",
     """	mlink = container_of(wcid, struct mt792x_link_sta, wcid);

	/* The hardware assigns the sequence numbers of QoS data frames, so
	 * mac80211's per-TID counter says nothing about them. Remember the last
	 * one reported per TID for the next ADDBA request, see
	 * mt7925_ampdu_action().
	 */
	if (!le32_get_bits(txs_data[0], MT_TXS0_TXS_FORMAT) &&
	    (txs_data[5] & cpu_to_le32(MT_TXS5_F0_QOS)) && mlink->sta) {
		struct mt792x_link_sta *deflink = &mlink->sta->deflink;
		u8 tid = le32_get_bits(txs_data[0], MT_TXS0_TID);

		WRITE_ONCE(deflink->tx_hw_sn[tid],
			   le32_get_bits(txs_data[1], MT_TXS1_SEQNO));
		set_bit(tid, &deflink->tx_hw_sn_valid);
	}

	mt7925_mac_add_txs_skb(dev, wcid, pid, txs_data);
""")
edit("mt7925/main.c",
     "	mlink->last_txs = jiffies;\n",
     "	mlink->last_txs = jiffies;\n	mlink->tx_hw_sn_valid = 0;\n")
edit("mt7925/main.c",
     """	case IEEE80211_AMPDU_TX_START:
		set_bit(tid, &msta->deflink.wcid.ampdu_state);
""",
     """	case IEEE80211_AMPDU_TX_START:
		/* mac80211 puts params->ssn into the ADDBA request as the start
		 * of the recipient's window, from its own sequence counter. That
		 * counter stands still while the hardware numbers the frames,
		 * so use the last number the hardware reported.
		 */
		if (tid < IEEE80211_NUM_UPS &&
		    test_bit(tid, &msta->deflink.tx_hw_sn_valid))
			params->ssn = (READ_ONCE(msta->deflink.tx_hw_sn[tid]) + 1) &
				      IEEE80211_MAX_SN;
		set_bit(tid, &msta->deflink.wcid.ampdu_state);
""")
edit("mt792x.h",
     "	unsigned long last_txs;\n",
     "	unsigned long last_txs;\n\n	/* last sequence number the hardware reported per TID (TXS) */\n	u16 tx_hw_sn[IEEE80211_NUM_UPS];\n	unsigned long tx_hw_sn_valid;\n")
print("ok")
