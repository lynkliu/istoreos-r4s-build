#!/bin/sh
# obv6-fix — 放行 LAN 终端经软路由直连 IPv6
# 背景：open-box 内核只代理 IPv4，会在 fw4 注入 v6 reject、并在 sing-box 链内拒绝 v6，
# 以防代理网站看到真实 v6 地址。本机需要 v6 直连，故幂等清除这些封锁并补回 v6 放行。
# 重复执行不会产生重复规则。

fix_fw4_v6block() {
	# 删除 fw4 forward_lan 中 open-box 的两条 v6 reject（tcp/udp v6 -> reject_to_wan）
	nft -a list chain inet fw4 forward_lan 2>/dev/null | \
	grep 'Open-Box Block IPv6 Leak' | \
	while IFS= read -r line; do
		h=$(printf '%s' "$line" | sed -n 's/.*# handle \([0-9][0-9]*\).*/\1/p')
		[ -n "$h" ] && nft delete rule inet fw4 forward_lan handle "$h" 2>/dev/null
	done
}

fix_singbox_v6_return() {
	for chain in output output_udp_icmp prerouting prerouting_udp_icmp; do
		nft list chain inet sing-box "$chain" >/dev/null 2>&1 || continue
		if ! nft list chain inet sing-box "$chain" | grep -q 'meta nfproto ipv6 return'; then
			nft insert rule inet sing-box "$chain" meta nfproto ipv6 return 2>/dev/null
		fi
	done
}

fix_all() {
	fix_fw4_v6block
	fix_singbox_v6_return
}

case "$1" in
	once) fix_all ;;
	*)    while :; do fix_all; sleep 10; done ;;
esac
