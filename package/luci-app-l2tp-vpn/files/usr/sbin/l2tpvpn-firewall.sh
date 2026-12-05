#!/bin/sh
# 原生 L2TP/IPsec VPN 防火墙规则配置（幂等）
# 用法: l2tpvpn-firewall.sh apply | remove | mark
#   apply  : 写入 UCI 放行/转发/SNAT 规则并 reload，再补代理兼容裸 nft 规则
#   remove : 清理 UCI 规则与裸 nft 规则并 reload
#   mark   : 仅幂等补清标记 / MSS 钳制裸 nft 规则（供守护周期重放，不 reload）
# 池网段取自 /etc/config/l2tpvpn 的 pool_subnet，默认 192.168.42.0/24

ACTION=${1:-apply}

POOL_SUBNET=$(uci -q get l2tpvpn.vpn.pool_subnet 2>/dev/null || true)
[ -z "$POOL_SUBNET" ] && POOL_SUBNET=192.168.42.0/24

RULES="vpn_ipsec_esp vpn_isakmp_500 vpn_natt_4500 vpn_l2tp_1701 vpn_lan_forward"
NATS="vpn_snat"
MARK_MASK="0xfdffffff"
# 隧道 MTU 1280，TCP MSS = 1280 - 20(IP) - 20(TCP) = 1240，避免跨网丢包时大包分片
MSS_VALUE="1240"

apply_rule() {
	case "$1" in
		vpn_ipsec_esp)
			uci set firewall.$1=rule
			uci set firewall.$1.name='Allow-IPSec-ESP'
			uci set firewall.$1.src='wan'
			uci set firewall.$1.dest='lan'
			uci set firewall.$1.proto='esp'
			uci set firewall.$1.target='ACCEPT'
			;;
		vpn_isakmp_500)
			uci set firewall.$1=rule
			uci set firewall.$1.name='Allow-ISAKMP'
			uci set firewall.$1.src='wan'
			uci set firewall.$1.dest='lan'
			uci set firewall.$1.proto='udp'
			uci set firewall.$1.dest_port='500'
			uci set firewall.$1.target='ACCEPT'
			;;
		vpn_natt_4500)
			uci set firewall.$1=rule
			uci set firewall.$1.name='IPsec-UDP4500'
			uci set firewall.$1.src='wan'
			uci set firewall.$1.proto='udp'
			uci set firewall.$1.dest_port='4500'
			uci set firewall.$1.target='ACCEPT'
			;;
		vpn_l2tp_1701)
			uci set firewall.$1=rule
			uci set firewall.$1.name='L2TP-UDP1701'
			uci set firewall.$1.src='wan'
			uci set firewall.$1.proto='udp'
			uci set firewall.$1.dest_port='1701'
			uci set firewall.$1.target='ACCEPT'
			;;
		vpn_lan_forward)
			uci set firewall.$1=rule
			uci set firewall.$1.name='VPN-LAN-Forward'
			uci set firewall.$1.src='*'
			uci set firewall.$1.dest='lan'
			uci set firewall.$1.src_ip="$POOL_SUBNET"
			uci set firewall.$1.target='ACCEPT'
			;;
	esac
}

apply_nat() {
	uci set firewall.$1=nat
	uci set firewall.$1.name='VPN-SNAT'
	uci set firewall.$1.type='masq'
	uci set firewall.$1.src='lan'
	uci set firewall.$1.src_ip="$POOL_SUBNET"
}

# 兼容 open-box(sing-box)：清除 VPN 段被误置的 bypass 放行位 0x02000000，
# 使其与 LAN 设备一样进入代理重定向路径。幂等。
mark_rules_present() {
	nft list chain inet fw4 mangle_prerouting 2>/dev/null \
		| grep -q "meta mark & $MARK_MASK"
}

mark_only() {
	nft list chain inet fw4 mangle_prerouting >/dev/null 2>&1 || return
	if ! mark_rules_present; then
		nft insert rule inet fw4 mangle_prerouting \
			ip saddr "$POOL_SUBNET" meta mark set meta mark '&' "$MARK_MASK"
		nft insert rule inet fw4 mangle_prerouting \
			ip saddr "$POOL_SUBNET" ct mark set ct mark '&' "$MARK_MASK"
	fi
}

# 隧道双向 TCP MSS 钳制：防止 iPhone 按物理链路通告过大 MSS，封装后大包分片。幂等。
mss_rules_present() {
	nft list chain inet fw4 forward 2>/dev/null \
		| grep -q "tcp option maxseg size set $MSS_VALUE"
}

mss_only() {
	nft list chain inet fw4 forward >/dev/null 2>&1 || return
	if ! mss_rules_present; then
		nft insert rule inet fw4 forward \
			ip saddr "$POOL_SUBNET" \
			tcp flags '&' '(fin | syn | rst)' '==' syn \
			tcp option maxseg size set "$MSS_VALUE"
		nft insert rule inet fw4 forward \
			ip daddr "$POOL_SUBNET" \
			tcp flags '&' '(fin | syn | rst)' '==' syn \
			tcp option maxseg size set "$MSS_VALUE"
	fi
}

remove_mss_rules() {
	nft -a list chain inet fw4 forward 2>/dev/null \
		| grep "maxseg size set $MSS_VALUE" \
		| while IFS= read -r line; do
			h=$(printf '%s' "$line" | sed -n 's/.*# handle \([0-9][0-9]*\).*/\1/p')
			[ -n "$h" ] && nft delete rule inet fw4 forward handle "$h" 2>/dev/null
		done
}

remove_mark_rules() {
	nft -a list chain inet fw4 mangle_prerouting 2>/dev/null \
		| grep "ip saddr $POOL_SUBNET" \
		| while IFS= read -r line; do
			h=$(printf '%s' "$line" | sed -n 's/.*# handle \([0-9][0-9]*\).*/\1/p')
			[ -n "$h" ] && nft delete rule inet fw4 mangle_prerouting handle "$h" 2>/dev/null
		done
}

# 守护周期调用：仅补裸规则，不触碰 UCI 与 firewall reload
if [ "$ACTION" = "mark" ]; then
	mark_only
	mss_only
	exit 0
fi

if [ "$ACTION" = "remove" ]; then
	for r in $RULES $NATS; do
		uci -q delete firewall.$r
	done
	remove_mark_rules
	remove_mss_rules
	uci commit firewall
	/etc/init.d/firewall reload 2>/dev/null || true
	exit 0
fi

# apply：先写 UCI 规则并 reload，reload 完成后再补裸 nft 规则（避免被重载清掉）
for r in $RULES; do
	uci -q delete firewall.$r
	apply_rule "$r"
done
uci -q delete firewall.$NATS
apply_nat "$NATS"
remove_mark_rules
remove_mss_rules

uci commit firewall
/etc/init.d/firewall reload 2>/dev/null || true
mark_only
mss_only
