#!/bin/sh
# obv6-dns-once — 开机一次性：等待 open-box 内核就绪后校正 DNS 策略为 prefer_ipv4
# 由 /etc/init.d/obv6-dns 以 procd 一次性实例拉起，跑完即退出，不常驻。

LOG=/var/log/obv6-dns.log

# 等待 open-box 内核就绪，最多约 60 秒
i=0
while [ "$i" -lt 30 ]; do
	sleep 2
	i=$((i+1))
	running=$(ubus call service list 2>/dev/null | jq -r '.openbox.instances.openbox.running // false' 2>/dev/null)
	[ "$running" = "true" ] && break
done

/usr/sbin/obv6-dns-fix.sh >> "$LOG" 2>&1
